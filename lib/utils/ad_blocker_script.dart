/// Ad-blocking + YouTube ad auto-skipping script injected into every page.
///
/// Goals:
///  * Remove generic ads (banner/overlay/network ads).
///  * On YouTube (desktop + mobile), automatically:
///      - hide ad overlays, banners, in-feed ads, promoted videos, masthead ads
///      - click any "Skip ad" button as soon as it appears
///      - fast-forward (muted) non-skippable video ads to their end
///      - restore audio state + player health after the ad finishes
///      - recover from transient "Video Error" states caused by ad skipping
///
/// Design notes (why it doesn't throw "Video Error" anymore):
///  * We never combine `playbackRate` boosting with `currentTime` seeking
///    (doing both at once makes YouTube's player throw a video error).
///  * We only seek once per ad, only when `readyState >= 1`, duration is
///    finite and > 0.5s, and `currentTime` is safely below `duration`.
///  * Ad-muted state is tracked on the element (`dataset.cuteAdMuted`) so the
///    background-play script never re-unmutes an ad.
///  * The whole script is idempotent; re-injecting on every navigation is safe.
const String adBlockerScript = r"""
(function() {
  if (window.__cuteAdBlockerInstalled) {
    if (typeof window.__cuteAdBlockerScan === 'function') {
      try { window.__cuteAdBlockerScan(); } catch (e) {}
    }
    return;
  }
  window.__cuteAdBlockerInstalled = true;

  // ---------------------------------------------------------------------------
  // 1. CSS-level hiding (covers ads that appear instantly, no flicker)
  // ---------------------------------------------------------------------------
  const adSelectors = [
    // Generic ads
    '.ad', '.ads', '.advert', '.advertisement', '.banner-ad',
    '#ad', '#ads', '#advert', '#advertisement',
    '[id^="google_ads"]', '[id^="div-gpt-ad"]', '[id*="google_ads"]',
    '.adsbygoogle', '.fb-ad', '.ad-container', '.ad-banner', '.ad-wrapper',
    '.sponsored', '.sponsored-post', '.promoted', '[data-ad]', '[data-ad-slot]',
    'iframe[src*="doubleclick.net"]', 'iframe[src*="googlesyndication.com"]',
    'iframe[src*="googleadservices.com"]', 'iframe[src*="adnxs.com"]',
    'iframe[src*="adsystem"]', 'iframe[id*="google_ads"]',
    // ---- YouTube: in-stream + overlay ads ----
    // NOTE: `.ytp-ad-module` is intentionally NOT hidden so YouTube's own
    //       "Skip ad" button stays rendered and clickable.
    '#player-ads', '.player-ads', '.video-ads', '#video-ads',
    '.ytp-ad-overlay-slot', '.ytp-ad-overlay-container',
    '.ytp-ad-text-overlay', '.ytp-ad-image-overlay', '.ytp-ad-overlay-image',
    '.ytp-ad-badge', '.ytp-ad-persistent-progress-bar', '.ytp-ad-progress-list',
    '.ytp-ad-player-overlay', '.ytp-ad-player-overlay-layout',
    '.ytp-ad-player-overlay-instream-info', '.ytp-ad-action-interstitial',
    '.ytp-ad-preview-container', '.ytp-ad-preview-slot',
    '.ytp-featured-product', '.ytp-suggested-action', '.ytp-suggested-action-badge',
    '.ytm-companion-slot', '.ytm-promoted-sparkles-web-renderer',
    // ---- YouTube: feed + masthead + search ads (desktop & mobile) ----
    '#masthead-ad', '.ytd-masthead-ad-v3-renderer', 'ytd-masthead-ad-v3-renderer',
    'ytd-display-ad-renderer', 'ytd-promoted-sparkles-web-renderer',
    'ytd-video-masthead-ad-v3-renderer', 'ytd-ad-slot-renderer',
    'ytd-in-feed-ad-layout-renderer', 'ytd-banner-promo-renderer',
    'ytd-statement-banner-renderer', 'ytd-promoted-video-renderer',
    'ytd-promoted-sparkles-text-search-renderer', 'ytd-search-pyv-renderer',
    'ytd-companion-slot', 'ytd-action-companion-ad-renderer',
    'ytd-primetime-promo-renderer', 'ytd-merch-shelf-renderer',
    'ytm-promoted-sparkles-text-search-renderer', 'ytm-promoted-sparkles-web-renderer',
    'ytm-ad-slot-renderer', 'ytm-in-feed-ad-layout-renderer',
    '.ytd-companion-slot-renderer', '#offer-module',
    'ytd-engagement-panel-section-list-renderer[target-id*="ad"]',
    'ytd-engagement-panel-section-list-renderer[target-id*="offer"]',
    '.ytp-ad-overlay-ad-info-bar', '.annotation-ad', '.iv-branding',
    // ---- YouTube Shorts ads ----
    'ytd-shorts ytd-ad-slot-renderer', '.shorts-ad-badge', '.shortsAds'
  ];

  const styleId = 'cute-adblock-style';
  function injectStyle() {
    if (document.getElementById(styleId)) return;
    const style = document.createElement('style');
    style.id = styleId;
    style.textContent =
      adSelectors.join(',\n') +
      ' { display: none !important; visibility: hidden !important; ' +
      ' height: 0 !important; min-height: 0 !important; ' +
      ' width: 0 !important; min-width: 0 !important; opacity: 0 !important; ' +
      ' pointer-events: none !important; margin: 0 !important; padding: 0 !important; }' +
      // Keep the actual player + video always visible.
      '#movie_player, #movie_player video, .html5-video-player, .html5-video-player video {' +
      ' display: block !important; visibility: visible !important; opacity: 1 !important; }' +
      // Hide YouTube ad overlays on the player but never the video itself.
      '.ad-showing .ytp-ad-overlay-slot, .ad-showing .ytp-ad-text-overlay,' +
      '.ad-interrupting .ytp-ad-overlay-slot {' +
      ' display: none !important; visibility: hidden !important; }';
    (document.head || document.documentElement).appendChild(style);
  }

  // ---------------------------------------------------------------------------
  // 2. DOM-level removal / hiding of generic ads
  // ---------------------------------------------------------------------------
  function hideGenericAds() {
    adSelectors.forEach(function(selector) {
      var els;
      try { els = document.querySelectorAll(selector); } catch (e) { return; }
      els.forEach(function(el) {
        // Never hide the actual video player or anything inside it.
        if (el.tagName === 'VIDEO' || el.tagName === 'AUDIO') return;
        if (el.id === 'movie_player' || el.classList.contains('html5-video-player')) return;
        if (el.closest && el.closest('#movie_player video, video, audio')) return;
        // Skip work if already hidden (avoids mutation churn / style recalcs).
        if (el.style.display === 'none' && el.style.visibility === 'hidden') return;
        el.style.setProperty('display', 'none', 'important');
        el.style.setProperty('visibility', 'hidden', 'important');
      });
    });
  }

  // ---------------------------------------------------------------------------
  // 3. YouTube ad detection + skipping
  // ---------------------------------------------------------------------------
  const skipSelectors = [
    '.ytp-ad-skip-button',
    '.ytp-ad-skip-button-modern',
    '.ytp-ad-skip-button-text',
    '.ytp-ad-skip-button-enabled',
    '.ytp-skip-ad-button',
    '.ytp-ad-skip-button-slot',
    '.ytp-ad-skip-button-container',
    '.ytm-skip-ad-button',
    '.videoAdUiSkipButton',
    '.skip-ad-button',
    '[id^="skip-button"]',
    '[id*="skip-button"]',
    'button[aria-label*="Skip"]',
    'button[aria-label*="skip"]',
    'button.ytp-ad-skip-button',
    '.ytp-ad-overlay-close-button'
  ];

  function isVisible(el) {
    if (!el) return false;
    if (el.disabled) return false;
    var rect = el.getBoundingClientRect();
    return !!(rect.width || rect.height || el.getClientRects().length);
  }

  function clickSkipButton() {
    var clicked = false;
    for (var i = 0; i < skipSelectors.length; i++) {
      var els;
      try { els = document.querySelectorAll(skipSelectors[i]); } catch (e) { continue; }
      for (var j = 0; j < els.length; j++) {
        var el = els[j];
        // Programmatic .click() works even if not currently visible; still
        // require the button to exist and not be disabled.
        if (el.disabled) continue;
        try { el.click(); clicked = true; } catch (e) {}
      }
    }
    // Fallback: any visible button inside an ad container whose label says "skip".
    var adContainers = document.querySelectorAll(
      '.ytp-ad-module, .ytp-ad-player-overlay, .ytp-ad-overlay-container, #player-ads, .video-ads'
    );
    adContainers.forEach(function(container) {
      var buttons = container.querySelectorAll('button, .ytp-ad-skip-button, tp-yt-paper-button, [role="button"]');
      buttons.forEach(function(btn) {
        var label = ((btn.innerText || btn.textContent || '') + ' ' +
                     (btn.getAttribute('aria-label') || '')).trim();
        if (/skip/i.test(label) && isVisible(btn)) {
          try { btn.click(); clicked = true; } catch (e) {}
        }
      });
    });
    return clicked;
  }

  function getVideo() {
    return document.querySelector('#movie_player video') ||
           document.querySelector('video') || null;
  }

  function isAdShowing(video) {
    if (!video) return false;
    var player = video.closest ? video.closest('#movie_player, .html5-video-player') : null;
    player = player || document.querySelector('#movie_player, .html5-video-player');
    if (player && (player.classList.contains('ad-showing') ||
                   player.classList.contains('ad-interrupting') ||
                   player.classList.contains('ad-created'))) return true;
    if (document.querySelector('.ad-showing, .ad-interrupting, .ytp-ad-player-overlay')) return true;
    return false;
  }

  // ---- ad audio save/restore -------------------------------------------------
  function muteForAd(video) {
    if (video.dataset.cuteAdMuted === '1') return;
    try {
      video.dataset.cuteAdOriginalMuted = video.muted ? '1' : '0';
      video.dataset.cuteAdOriginalRate = String(video.playbackRate || 1);
      video.dataset.cuteAdMuted = '1';
      video.muted = true;
    } catch (e) {}
  }

  function restoreFromAd(video) {
    if (video.dataset.cuteAdMuted !== '1') return;
    try {
      var wasMuted = video.dataset.cuteAdOriginalMuted === '1';
      var originalRate = parseFloat(video.dataset.cuteAdOriginalRate || '1') || 1;
      video.muted = wasMuted;
      delete video.dataset.cuteAdMuted;
      delete video.dataset.cuteAdOriginalMuted;
      delete video.dataset.cuteAdOriginalRate;
      // Make sure the restored content plays and isn't stuck at ad rate.
      if (!wasMuted) video.muted = false;
      try { video.playbackRate = originalRate; } catch (e) {}
      if (video.paused && !video.ended) { var p = video.play(); if (p && p.catch) p.catch(function(){}); }
    } catch (e) {}
    // reset per-ad flags for the next ad
    delete video.dataset.cuteAdSkipped;
    delete video.dataset.cuteAdErrorRecovered;
  }

  // ---- transient "Video Error" recovery -------------------------------------
  function recoverFromError(video) {
    if (!video) return;
    if (video.dataset.cuteAdErrorRecovered === '1') return;
    video.dataset.cuteAdErrorRecovered = '1';
    try {
      // Only attempt recovery for transient errors on same-origin-safe media.
      var src = video.currentSrc || video.src || '';
      if (src) {
        var t = video.currentTime;
        video.load();
        var p = video.play();
        if (p && p.catch) p.catch(function(){});
        // restore position for content videos
        if (!isAdShowing(video) && isFinite(t) && t > 0) {
          setTimeout(function() { try { video.currentTime = t; } catch (e) {} }, 250);
        }
      }
    } catch (e) {}
    setTimeout(function() { delete video.dataset.cuteAdErrorRecovered; }, 3000);
  }

  // ---- main per-video skip logic --------------------------------------------
  function processYouTubeVideo(video) {
    if (!video) return;

    if (!isAdShowing(video)) {
      // No ad right now -> make sure we aren't stuck ad-muted and flag is cleared.
      restoreFromAd(video);
      return;
    }

    // 1. Prefer YouTube's own skip button.
    var clicked = clickSkipButton();

    // 2. Mute the ad (never un-muted again until ad ends).
    muteForAd(video);

    // 3. Fast-forward a non-skippable ad to its end, exactly once per ad.
    //    We do NOT combine this with playbackRate boosting to avoid player errors.
    if (!clicked && video.dataset.cuteAdSkipped !== '1') {
      var duration = video.duration;
      var ready = video.readyState >= 1; // HAVE_METADATA
      var atEnd = isFinite(duration) && duration > 0.5 &&
                  video.currentTime >= duration - 0.2;
      if (ready && isFinite(duration) && duration > 0.5 && !atEnd) {
        try {
          video.dataset.cuteAdSkipped = '1';
          video.currentTime = Math.max(0, duration - 0.05);
        } catch (e) {
          delete video.dataset.cuteAdSkipped;
        }
      }
    }
  }

  function scanYouTubeAds() {
    // Sweep every video (desktop player + mobile YouTube render several).
    document.querySelectorAll('video').forEach(function(v) { processYouTubeVideo(v); });
  }

  // ---------------------------------------------------------------------------
  // 4. Wiring
  // ---------------------------------------------------------------------------
  // Throttled scan for high-frequency events (timeupdate can fire ~15x/sec).
  var scanScheduled = false;
  function scheduleScan() {
    if (scanScheduled) return;
    scanScheduled = true;
    var run = function() { scanScheduled = false; scanYouTubeAds(); };
    if (window.requestAnimationFrame) window.requestAnimationFrame(run);
    else setTimeout(run, 100);
  }

  function attachVideoListeners(video) {
    if (!video || video.__cuteAdListenerAttached) return;
    video.__cuteAdListenerAttached = true;
    // 'timeupdate' is hot; throttle it. Lifecycle events scan directly.
    video.addEventListener('timeupdate', scheduleScan);
    ['loadedmetadata', 'durationchange', 'playing', 'seeking', 'waiting']
      .forEach(function(ev) { video.addEventListener(ev, scanYouTubeAds); });
    video.addEventListener('ended', function() { restoreFromAd(video); });
    video.addEventListener('error', function() { recoverFromError(video); });
    // When YouTube clears its ad class, restore state + flags.
    var player = video.closest ? video.closest('#movie_player, .html5-video-player') : null;
    if (player && window.MutationObserver) {
      var classObs = new MutationObserver(function() {
        if (!isAdShowing(video)) restoreFromAd(video);
      });
      classObs.observe(player, { attributes: true, attributeFilter: ['class'] });
    }
  }

  function scanAll() {
    injectStyle();
    hideGenericAds();
    document.querySelectorAll('video').forEach(attachVideoListeners);
    scanYouTubeAds();
  }

  // Debounced + throttled full scan so a mutation storm can't starve clicks.
  var scanAllTimer = null;
  var scanAllLast = 0;
  function scheduleScanAll() {
    var now = Date.now();
    var wait = Math.max(0, 250 - (now - scanAllLast));
    if (scanAllTimer) clearTimeout(scanAllTimer);
    scanAllTimer = setTimeout(function() { scanAllLast = Date.now(); scanAll(); }, wait);
  }

  window.__cuteAdBlockerScan = scanAll;
  window.cuteSkipYouTubeAds = scanYouTubeAds;

  // Initial run.
  scanAll();

  // MutationObserver (debounced + throttled) for dynamic YouTube pages.
  if (window.MutationObserver && document.body) {
    var observer = new MutationObserver(scheduleScanAll);
    observer.observe(document.body, { childList: true, subtree: true, attributes: false });
  }

  // Safety interval (YouTube SPA navigation + ads re-rendering).
  setInterval(scanAll, 2500);

  // YouTube SPA navigation re-scan.
  window.addEventListener('yt-navigate-finish', scheduleScanAll, true);
  window.addEventListener('yt-page-data-updated', scheduleScanAll, true);
  window.addEventListener('popstate', scheduleScanAll, true);
})();
""";
