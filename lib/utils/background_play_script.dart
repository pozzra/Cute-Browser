/// Background-play script injected into every page when background play is on.
///
/// Works IDENTICALLY on Android (APK) and iOS (IPA):
///  * keeps page "visible" + focused (defeats web pausing on app background)
///  * resumes playback after pause events not initiated by the user
///  * keeps the audio pipeline alive (silent WebAudio loop + hidden silent
///    `<audio>` keep-alive) so mobile OSes don't suspend sound
///  * publishes MediaSession metadata + actions (system media controls,
///    lock-screen controls on both platforms)
///  * never un-mutes an ad that the ad blocker muted (no fighting YouTube ads)
///  * posts `status` + `metadata` messages on `PlaybackChannel`
const String backgroundPlayScript = r"""
(function() {
  if (window.__cuteBackgroundPlayInstalled) {
    if (typeof window.syncAllVideos === 'function') { try { window.syncAllVideos(); } catch (e) {} }
    return;
  }
  window.__cuteBackgroundPlayInstalled = true;

  const KEEPALIVE_ID = 'cute-silent-keepalive';

  const mockFalse = { get: function() { return false; }, configurable: true };
  const mockVisible = { get: function() { return 'visible'; }, configurable: true };

  const applyMocks = () => {
    try { Object.defineProperty(document, 'hidden', mockFalse); } catch (e) {}
    try { Object.defineProperty(document, 'visibilityState', mockVisible); } catch (e) {}
    try { Object.defineProperty(document, 'webkitVisibilityState', mockVisible); } catch (e) {}
    try {
      if (typeof document.hasFocus === 'function') {
        document.hasFocus = () => true;
      } else {
        Object.defineProperty(document, 'hasFocus', { value: () => true, configurable: true });
      }
    } catch (e) {}
    try { Object.defineProperty(document, 'webkitHidden', mockFalse); } catch (e) {}
  };

  // -------------------------------------------------------------------------
  // 1. Silent keep-alive (prevents OS 5-minute throttle + iOS suspension)
  // -------------------------------------------------------------------------
  let audioCtx = null;

  const startWebAudioKeepAlive = () => {
    if (audioCtx) {
      // iOS requires resume() after backgrounding / user gesture.
      if (audioCtx.state === 'suspended' && audioCtx.resume) {
        audioCtx.resume().catch(() => {});
      }
      return;
    }
    try {
      const AC = window.AudioContext || window.webkitAudioContext;
      if (AC) {
        audioCtx = new AC();
        const osc = audioCtx.createOscillator();
        const gain = audioCtx.createGain();
        gain.gain.value = 0.0001; // effectively silent, keeps pipeline active
        osc.connect(gain);
        gain.connect(audioCtx.destination);
        osc.start(0);
        if (audioCtx.state === 'suspended' && audioCtx.resume) {
          audioCtx.resume().catch(() => {});
        }
        console.log('CuteBrowser: Silent Web Audio loop active.');
      }
    } catch (e) {
      console.warn('CuteBrowser: Failed to init Web Audio loop', e);
    }
  };

  // Tiny generated silent WAV (1s, mono, 8kHz 16-bit) looped in a hidden <audio>.
  const createSilentWavDataUri = () => {
    const sampleRate = 8000;
    const numSamples = sampleRate; // 1 second
    const dataSize = numSamples * 2;
    const buffer = new ArrayBuffer(44 + dataSize);
    const view = new DataView(buffer);
    const writeString = (offset, str) => {
      for (let i = 0; i < str.length; i++) view.setUint8(offset + i, str.charCodeAt(i));
    };
    writeString(0, 'RIFF');
    view.setUint32(4, 36 + dataSize, true);
    writeString(8, 'WAVE');
    writeString(12, 'fmt ');
    view.setUint32(16, 16, true);
    view.setUint16(20, 1, true);          // PCM
    view.setUint16(22, 1, true);          // mono
    view.setUint32(24, sampleRate, true);
    view.setUint32(28, sampleRate * 2, true);
    view.setUint16(32, 2, true);
    view.setUint16(34, 16, true);         // 16-bit
    writeString(36, 'data');
    view.setUint32(40, dataSize, true);   // samples remain zero -> silence
    const bytes = new Uint8Array(buffer);
    let binary = '';
    for (let i = 0; i < bytes.length; i++) binary += String.fromCharCode(bytes[i]);
    return 'data:audio/wav;base64,' + btoa(binary);
  };

  let silentAudio = null;
  const startSilentAudioKeepAlive = () => {
    try {
      if (silentAudio) {
        if (silentAudio.paused) { const p = silentAudio.play(); if (p && p.catch) p.catch(() => {}); }
        return;
      }
      silentAudio = document.createElement('audio');
      silentAudio.id = KEEPALIVE_ID;
      silentAudio.src = createSilentWavDataUri();
      silentAudio.loop = true;
      silentAudio.muted = true;            // muted element still holds audio session on iOS
      silentAudio.volume = 0;
      silentAudio.preload = 'auto';
      silentAudio.setAttribute('playsinline', '');
      silentAudio.setAttribute('aria-hidden', 'true');
      silentAudio.style.cssText =
        'position:fixed;width:0;height:0;opacity:0;pointer-events:none;left:-9999px;';
      (document.body || document.documentElement).appendChild(silentAudio);
      const p = silentAudio.play();
      if (p && p.catch) p.catch(() => {});
    } catch (e) {
      console.warn('CuteBrowser: silent keep-alive failed', e);
    }
  };

  const startKeepAlive = () => {
    startWebAudioKeepAlive();
    startSilentAudioKeepAlive();
  };

  // -------------------------------------------------------------------------
  // 2. Visibility defeat (must NOT stop other listeners' events... we only
  //    prevent OUR handling conflicts; we re-apply mocks + resume).
  // -------------------------------------------------------------------------
  if (typeof window.IntersectionObserver !== 'undefined') {
    window.IntersectionObserver = class {
      constructor(callback) { this.callback = callback; }
      observe(target) {
        if (typeof this.callback === 'function') {
          this.callback([{ target, isIntersecting: true, intersectionRatio: 1.0 }]);
        }
      }
      unobserve() {}
      disconnect() {}
    };
  }

  let userPaused = false;
  let lastUserAction = 0;

  ['click', 'touchstart', 'mousedown', 'keydown', 'touchend', 'scroll', 'touchmove',
   'pointerdown', 'pointerup', 'pointermove'].forEach(name => {
    window.addEventListener(name, () => {
      lastUserAction = Date.now();
      startKeepAlive();
    }, { capture: true, passive: true });
  });

  // -------------------------------------------------------------------------
  // 3. Play / pause management
  // -------------------------------------------------------------------------
  const isKeepAlive = (v) => v && v.id === KEEPALIVE_ID;
  const isAdMuted = (v) =>
    v && (v.dataset.cuteAdMuted === '1' || v.dataset.wasAutomuted === 'true');

  const getMediaElements = () => {
    const all = document.querySelectorAll('video, audio');
    return Array.prototype.filter.call(all, (v) => !isKeepAlive(v));
  };

  const forcePlay = (v) => {
    if (userPaused) return;
    if (isKeepAlive(v)) return;
    // Restore sound for content (background play needs audio), but NEVER
    // un-mute a video ad that the ad blocker muted (that would defeat ad skipping).
    if (v.muted && !isAdMuted(v)) {
      v.muted = false;
    }
    if (v.paused && !v.ended && v.readyState > 1) {
      const p = v.play();
      if (p && p.catch) p.catch(() => {});
    }
  };

  const sync = () => {
    const videos = getMediaElements();
    videos.forEach(v => {
      if (!v._notiAttached) {
        v.addEventListener('play', () => {
          if (Date.now() - lastUserAction < 5000) userPaused = false;
        });
        v.addEventListener('pause', () => {
          if (isKeepAlive(v)) return;
          if (Date.now() - lastUserAction < 5000) {
            userPaused = true;
          } else {
            // Pause not caused by user -> auto resume (background play).
            setTimeout(() => { if (!userPaused) forcePlay(v); }, 150);
          }
        });
        v.addEventListener('ratechange', () => forcePlay(v));
        v.addEventListener('ended', () => {
          if (!userPaused) {
            setTimeout(() => sync(), 1000);
          }
        });
        v._notiAttached = true;
      }
      if (!userPaused) forcePlay(v);
    });

    // ---- MediaSession (system media controls; identical on Android + iOS) ----
    if ('mediaSession' in navigator) {
      const isPlaying = videos.some(v => !v.paused && !v.ended);
      navigator.mediaSession.playbackState = isPlaying ? 'playing' : 'paused';
      if (window.PlaybackChannel) {
        try {
          window.PlaybackChannel.postMessage(JSON.stringify({
            type: 'status',
            playing: isPlaying,
            title: (document.title || '').replace(' - YouTube', '')
          }));
        } catch (e) {}
      }
    }
  };

  ['visibilitychange', 'webkitvisibilitychange', 'blur', 'focusout', 'pagehide', 'pageshow',
   'freeze', 'resume'].forEach(name => {
    window.addEventListener(name, (e) => {
      // We run first (capture on window). Stop the page (e.g. YouTube) from
      // reacting to backgrounding + pausing media. We re-apply + resume ourselves.
      if (e && typeof e.stopImmediatePropagation === 'function') e.stopImmediatePropagation();
      applyMocks();
      startKeepAlive();
      if (!userPaused) sync();
    }, true);
  });
  // Some engines fire visibilitychange on document, not window. Capture on
  // window still runs first; only re-apply mocks here (don't double sync).
  document.addEventListener('visibilitychange', () => { applyMocks(); startKeepAlive(); }, true);

  // -------------------------------------------------------------------------
  // 4. MediaSession wiring (same on APK + IPA)
  // -------------------------------------------------------------------------
  if ('mediaSession' in navigator) {
    const setHandler = (action, fn) => { try { navigator.mediaSession.setActionHandler(action, fn); } catch (e) {} };

    setHandler('play', () => { userPaused = false; startKeepAlive(); sync(); });
    setHandler('pause', () => {
      userPaused = true;
      getMediaElements().forEach(v => { try { v.pause(); } catch (e) {} });
    });
    setHandler('stop', () => {
      userPaused = true;
      getMediaElements().forEach(v => { try { v.pause(); } catch (e) {} });
    });
    setHandler('nexttrack', () => { window.cutePlayAction('next'); });
    setHandler('previoustrack', () => { window.cutePlayAction('prev'); });
    setHandler('seekto', (details) => {
      const v = getMediaElements()[0];
      if (v && details && details.seekTime != null) { try { v.currentTime = details.seekTime; } catch (e) {} }
    });
    setHandler('seekforward', (details) => {
      const v = getMediaElements()[0];
      if (v) { try { v.currentTime = Math.min(v.duration || 1e9, v.currentTime + ((details && details.seekOffset) || 10)); } catch (e) {} }
    });
    setHandler('seekbackward', (details) => {
      const v = getMediaElements()[0];
      if (v) { try { v.currentTime = Math.max(0, v.currentTime - ((details && details.seekOffset) || 10)); } catch (e) {} }
    });

    const updateMeta = () => {
      if (!('mediaSession' in navigator)) return;
      let title = (document.title || '').replace(' - YouTube', '');
      let artist = 'Cute Browser';
      const sel = {
        t: ['h1.title yt-formatted-string', '.slim-video-metadata-title',
            '.ytm-slim-video-metadata-title', '.video-title', 'h1.watch-title-container',
            'ytm-slim-video-metadata-header-renderer', '.ytm-slim-video-metadata-title'],
        c: ['#owner-sub-count', '.ytm-slim-owner-channel-name', '.item-channel-name',
            '.yt-user-info a', 'ytm-slim-owner-renderer']
      };
      for (let s of sel.t) { let el = document.querySelector(s); if (el && (el.innerText || el.textContent)) { title = (el.innerText || el.textContent).trim(); break; } }
      for (let s of sel.c) { let el = document.querySelector(s); if (el && (el.innerText || el.textContent)) { artist = (el.innerText || el.textContent).trim(); break; } }

      if (!navigator.mediaSession.metadata || navigator.mediaSession.metadata.title !== title || navigator.mediaSession.metadata.artist !== artist) {
        try {
          navigator.mediaSession.metadata = new MediaMetadata({
            title, artist, album: 'Cute Browser',
            artwork: [{ src: 'https://cdn-icons-png.flaticon.com/512/3670/3670163.png', sizes: '512x512', type: 'image/png' }]
          });
        } catch (e) {}
        if (window.PlaybackChannel) {
          try { window.PlaybackChannel.postMessage(JSON.stringify({ type: 'metadata', title, artist })); } catch (e) {}
        }
      }
    };
    setInterval(updateMeta, 5000);
    updateMeta();
  }

  // -------------------------------------------------------------------------
  // 5. Public controls (called from Flutter + lock-screen)
  // -------------------------------------------------------------------------
  window.cutePlayAction = (action) => {
    const media = getMediaElements();
    const v = media.find(m => m.tagName === 'VIDEO') || media[0];
    if (!v) return;
    if (action === 'play') {
      if (v.paused) { userPaused = false; const p = v.play(); if (p && p.catch) p.catch(() => {}); }
      else { userPaused = true; v.pause(); }
    } else if (action === 'next') {
      const btn = document.querySelector('.ytp-next-button') ||
                  document.querySelector('.next-button') ||
                  document.querySelector('a[title*="Next"]');
      if (btn) btn.click();
    } else if (action === 'prev') {
      const btn = document.querySelector('.ytp-prev-button') ||
                  document.querySelector('.prev-button') ||
                  document.querySelector('a[title*="Previous"]');
      if (btn) btn.click(); else window.history.back();
    } else if (action === 'pause') {
      userPaused = true; v.pause();
    } else if (action === 'resume') {
      userPaused = false; const p = v.play(); if (p && p.catch) p.catch(() => {});
    }
    sync();
  };

  window.syncAllVideos = sync;

  // Periodic re-sync (events are also hooked).
  setInterval(sync, 10000);
  // Keep keep-alive loops alive.
  setInterval(startKeepAlive, 15000);

  applyMocks();
  startKeepAlive();
  sync();
  console.log('CuteBrowser: Background Play (unified Android + iOS) Active');
})();
""";
