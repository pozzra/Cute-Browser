#!/usr/bin/env node
/*
 * Cute Browser — Self-Hosted Update Server
 * ----------------------------------------
 * "My server app": admin publishes a new app version (APK for Android, IPA
 * for iOS, version + notes); phone users auto-update from it. The app checks
 * THIS server first, then falls back to GitHub Releases.
 *
 * No external dependencies. Node 18+.
 *
 * Run:
 *   ADMIN_KEY=secret PORT=8080 node server/server.js
 *
 * Endpoints:
 *   GET  /                         -> serves ../website (the Cute Browser site, "join website in phone")
 *   GET  /api/updates/latest       -> latest release JSON (app auto-update)
 *   GET  /downloads/android.apk    -> current Android APK
 *   GET  /downloads/ios.ipa        -> current iOS IPA
 *   GET  /admin                    -> tiny admin page
 *
 *   --- Admin (require Authorization: Bearer $ADMIN_KEY or ?key=) ---
 *   POST /admin/publish            -> set version + notes (+ urls); body JSON
 *   PUT  /admin/upload/android.apk -> raw body = APK bytes (also updates release)
 *   PUT  /admin/upload/ios.ipa     -> raw body = IPA bytes (also updates release)
 *
 * Release state is persisted in server/release.json + server/releases/.
 */

'use strict';

const http = require('http');
const fs = require('fs');
const path = require('path');
const url = require('url');

const PORT = parseInt(process.env.PORT || '8080', 10);
const HOST = process.env.HOST || '0.0.0.0';
const ADMIN_KEY = process.env.ADMIN_KEY || 'admin'; // change in production!
const ROOT = __dirname;
const RELEASES_DIR = path.join(ROOT, 'releases');
const WEBSITE_DIR = path.resolve(ROOT, '..', 'website');
const RELEASE_FILE = path.join(ROOT, 'release.json');

fs.mkdirSync(RELEASES_DIR, { recursive: true });

const ANDROID_FILE = path.join(RELEASES_DIR, 'android.apk');
const IOS_FILE = path.join(RELEASES_DIR, 'ios.ipa');

const MIME = {
  '.html': 'text/html; charset=utf-8',
  '.css': 'text/css; charset=utf-8',
  '.js': 'text/javascript; charset=utf-8',
  '.json': 'application/json; charset=utf-8',
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.svg': 'image/svg+xml',
  '.ico': 'image/x-icon',
  '.apk': 'application/vnd.android.package-archive',
  '.ipa': 'application/octet-stream',
  '.webmanifest': 'application/manifest+json',
};

function defaultRelease() {
  return {
    version: '0.0.0',
    notes: 'No update published yet.',
    mandatory: false,
    androidUrl: null, // filled with /downloads/android.apk when a file exists
    iosUrl: null,
    publishedAt: null,
  };
}

function readRelease() {
  try {
    const r = JSON.parse(fs.readFileSync(RELEASE_FILE, 'utf8'));
    return Object.assign(defaultRelease(), r);
  } catch {
    return defaultRelease();
  }
}

function writeRelease(r) {
  fs.writeFileSync(RELEASE_FILE, JSON.stringify(r, null, 2));
}

function publicRelease(req) {
  const r = readRelease();
  const base = baseUrl(req);
  return {
    version: r.version,
    notes: r.notes,
    mandatory: !!r.mandatory,
    publishedAt: r.publishedAt,
    // Prefer explicit URLs; otherwise self-hosted download endpoints if a file exists.
    androidUrl:
      r.androidUrl || (fs.existsSync(ANDROID_FILE) ? base + '/downloads/android.apk' : null),
    iosUrl:
      r.iosUrl || (fs.existsSync(IOS_FILE) ? base + '/downloads/ios.ipa' : null),
    // GitHub-style aliases so existing app code keeps working:
    tag_name: 'v' + r.version,
    body: r.notes,
    assets: assetsFor(req, r),
  };
}

function assetsFor(req, r) {
  const base = baseUrl(req);
  const assets = [];
  if (r.androidUrl || fs.existsSync(ANDROID_FILE)) {
    assets.push({
      name: 'app-release.apk',
      browser_download_url: r.androidUrl || base + '/downloads/android.apk',
    });
  }
  if (r.iosUrl || fs.existsSync(IOS_FILE)) {
    assets.push({
      name: 'CuteBrowser.ipa',
      browser_download_url: r.iosUrl || base + '/downloads/ios.ipa',
    });
  }
  return assets;
}

function baseUrl(req) {
  const proto = req.headers['x-forwarded-proto'] || 'http';
  const host = req.headers['x-forwarded-host'] || req.headers.host || ('localhost:' + PORT);
  return proto + '://' + host;
}

function isAdmin(req, parsed) {
  const auth = req.headers['authorization'] || '';
  const bearer = auth.replace(/^Bearer\s+/i, '').trim();
  const key = bearer || (parsed.query && parsed.query.key) || '';
  return key === ADMIN_KEY;
}

function send(res, code, body, headers = {}) {
  const data = typeof body === 'string' || Buffer.isBuffer(body) ? body : JSON.stringify(body);
  res.writeHead(code, Object.assign({ 'Access-Control-Allow-Origin': '*' }, headers));
  res.end(data);
}

function readBody(req, limit = 200 * 1024 * 1024) {
  return new Promise((resolve, reject) => {
    const chunks = [];
    let size = 0;
    req.on('data', (c) => {
      size += c.length;
      if (size > limit) { reject(new Error('body too large')); req.destroy(); return; }
      chunks.push(c);
    });
    req.on('end', () => resolve(Buffer.concat(chunks)));
    req.on('error', reject);
  });
}

function serveStatic(res, filePath) {
  if (!fs.existsSync(filePath) || !fs.statSync(filePath).isFile()) {
    return send(res, 404, 'Not found');
  }
  const ext = path.extname(filePath).toLowerCase();
  const type = MIME[ext] || 'application/octet-stream';
  res.writeHead(200, { 'Content-Type': type, 'Access-Control-Allow-Origin': '*' });
  fs.createReadStream(filePath).pipe(res);
}

// Prevent path traversal outside a root dir.
function safeJoin(root, p) {
  const resolved = path.resolve(root, '.' + path.sep + (p || '').replace(/\\/g, '/'));
  if (!resolved.startsWith(path.resolve(root))) return null;
  return resolved;
}

function semverGt(a, b) {
  const pa = String(a).replace(/^v/, '').split('.').map((n) => parseInt(n, 10) || 0);
  const pb = String(b).replace(/^v/, '').split('.').map((n) => parseInt(n, 10) || 0);
  const len = Math.max(pa.length, pb.length);
  for (let i = 0; i < len; i++) {
    const x = pa[i] || 0, y = pb[i] || 0;
    if (x > y) return true;
    if (x < y) return false;
  }
  return false;
}

const ADMIN_PAGE = `<!doctype html><html><head><meta charset="utf-8">
<title>Cute Browser — Update Admin</title>
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>body{font-family:system-ui,sans-serif;max-width:640px;margin:2rem auto;padding:0 1rem}
label{display:block;margin:.6rem 0 .2rem}input,textarea{width:100%;padding:.5rem}
button{margin:.5rem 0;padding:.6rem 1rem;cursor:pointer}.row{display:flex;gap:1rem}</style></head>
<body><h1>Cute Browser Update Admin</h1>
<p>Publish a new version. Users' phones auto-update from <code>/api/updates/latest</code>.</p>
<label>Admin key</label><input id="key" type="password" placeholder="ADMIN_KEY">
<label>Version (e.g. 2.3.0)</label><input id="version" placeholder="2.3.0">
<label>Release notes</label><textarea id="notes" rows="3"></textarea>
<label><input id="mandatory" type="checkbox" style="width:auto"> Mandatory update</label>
<div class="row"><button onclick="publish()">Publish version</button></div>
<hr><label>Android APK</label><input id="apk" type="file" accept=".apk">
<button onclick="upload('apk','android.apk')">Upload APK</button>
<label>iOS IPA</label><input id="ipa" type="file" accept=".ipa">
<button onclick="upload('ipa','ios.ipa')">Upload IPA</button>
<pre id="out"></pre>
<script>
const $=id=>document.getElementById(id);
function hdr(){return{'Authorization':'Bearer '+$('key').value};}
async function publish(){
  const body={version:$('version').value.trim(),notes:$('notes').value,mandatory:$('mandatory').checked};
  const r=await fetch('/admin/publish',{method:'POST',headers:Object.assign({'Content-Type':'application/json'},hdr()),body:JSON.stringify(body)});
  $('out').textContent=JSON.stringify(await r.json(),null,2);
}
async function upload(inputId,name){
  const f=$(inputId).files[0];if(!f){alert('pick a file');return;}
  const r=await fetch('/admin/upload/'+name,{method:'PUT',headers:hdr(),body:f});
  $('out').textContent=JSON.stringify(await r.json(),null,2);
}
</script></body></html>`;

const server = http.createServer(async (req, res) => {
  try {
    const parsed = url.parse(req.url, true);
    const pathname = decodeURIComponent(parsed.pathname || '/');
    const method = req.method || 'GET';

    // CORS preflight
    if (method === 'OPTIONS') {
      res.writeHead(204, {
        'Access-Control-Allow-Origin': '*',
        'Access-Control-Allow-Methods': 'GET,POST,PUT,OPTIONS',
        'Access-Control-Allow-Headers': 'Authorization,Content-Type',
      });
      return res.end();
    }

    // ---- App auto-update API ----
    if (method === 'GET' && (pathname === '/api/updates/latest' || pathname === '/updates/latest')) {
      return send(res, 200, publicRelease(req), { 'Content-Type': 'application/json; charset=utf-8' });
    }
    // Convenience: app can ask "is X newer?" -> {updateAvailable}
    if (method === 'GET' && pathname === '/api/updates/check') {
      const current = (parsed.query && parsed.query.current) || '0.0.0';
      const r = publicRelease(req);
      return send(res, 200, Object.assign({ updateAvailable: semverGt(r.version, current) }, r), {
        'Content-Type': 'application/json; charset=utf-8',
      });
    }

    // ---- Downloads ----
    if (method === 'GET' && pathname === '/downloads/android.apk') return serveStatic(res, ANDROID_FILE);
    if (method === 'GET' && pathname === '/downloads/ios.ipa') return serveStatic(res, IOS_FILE);

    // ---- Admin ----
    if (pathname === '/admin' && method === 'GET') {
      return send(res, 200, ADMIN_PAGE, { 'Content-Type': 'text/html; charset=utf-8' });
    }
    if (pathname === '/admin/publish' && method === 'POST') {
      if (!isAdmin(req, parsed)) return send(res, 401, { error: 'unauthorized' });
      const raw = await readBody(req, 1 * 1024 * 1024);
      let body = {};
      try { body = JSON.parse(raw.toString('utf8') || '{}'); } catch { return send(res, 400, { error: 'invalid JSON' }); }
      const r = readRelease();
      if (body.version != null) r.version = String(body.version).replace(/^v/, '').trim();
      if (body.notes != null) r.notes = String(body.notes);
      if (body.mandatory != null) r.mandatory = !!body.mandatory;
      if (body.androidUrl !== undefined) r.androidUrl = body.androidUrl || null;
      if (body.iosUrl !== undefined) r.iosUrl = body.iosUrl || null;
      r.publishedAt = new Date().toISOString();
      writeRelease(r);
      return send(res, 200, publicRelease(req));
    }
    if (method === 'PUT' && pathname.startsWith('/admin/upload/')) {
      if (!isAdmin(req, parsed)) return send(res, 401, { error: 'unauthorized' });
      const name = pathname.slice('/admin/upload/'.length);
      const target = name === 'android.apk' ? ANDROID_FILE : name === 'ios.ipa' ? IOS_FILE : null;
      if (!target) return send(res, 400, { error: 'name must be android.apk or ios.ipa' });
      const data = await readBody(req);
      fs.writeFileSync(target, data);
      // bump publishedAt; clear explicit url so self-hosted download is used
      const r = readRelease();
      if (name === 'android.apk') r.androidUrl = null;
      if (name === 'ios.ipa') r.iosUrl = null;
      r.publishedAt = new Date().toISOString();
      writeRelease(r);
      return send(res, 200, { ok: true, saved: name, bytes: data.length, release: publicRelease(req) });
    }

    // ---- Website ("join website in phone") ----
    if (method === 'GET') {
      let p = pathname === '/' ? '/index.html' : pathname;
      // don't let website static shadow admin/api (already handled above)
      const file = safeJoin(WEBSITE_DIR, p);
      if (file && fs.existsSync(file) && fs.statSync(file).isFile()) return serveStatic(res, file);
      // SPA-ish fallback to index
      return serveStatic(res, path.join(WEBSITE_DIR, 'index.html'));
    }

    return send(res, 404, 'Not found');
  } catch (e) {
    return send(res, 500, { error: String((e && e.message) || e) });
  }
});

server.listen(PORT, HOST, () => {
  console.log('Cute Browser update server listening on http://' + HOST + ':' + PORT);
  console.log('  app auto-update:  GET  /api/updates/latest');
  console.log('  admin page:       GET  /admin   (ADMIN_KEY=' + (ADMIN_KEY === 'admin' ? 'admin [CHANGE!]' : 'set') + ')');
  console.log('  website:          GET  /');
});
