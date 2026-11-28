# Cute Browser — Self-Hosted Update Server

A tiny, **zero-dependency** Node app that is *your* server for Cute Browser:

- **Admin** publishes a new app version (`POST /admin/publish`) and uploads the
  **Android APK** + **iOS IPA** (`PUT /admin/upload/android.apk|ios.ipa`).
- **Phone users auto-update**: the app checks `GET /api/updates/latest` **first**,
  then falls back to GitHub Releases. Only `version` + `notes` + a download URL
  are needed; no App Store/Play Store required for sideloaded builds.
- **Serves the Cute Browser website** on `/` ("join website in phone").
- There's also a minimal **admin web page** at `GET /admin`.

## Run

```sh
# from repo root
ADMIN_KEY=change-me PORT=8080 node server/server.js
# or
cd server && npm start            # defaults ADMIN_KEY=admin PORT=8080  (CHANGE ADMIN_KEY!)
```

No `npm install` needed. Node 18+.

- Website on phone: `http://<your-host>:8080/`
- App update feed: `http://<your-host>:8080/api/updates/latest`
- Admin page: `http://<your-host>:8080/admin`
- Downloads: `/downloads/android.apk`, `/downloads/ios.ipa`

## Point the app at your server

In the Cute Browser app → **Settings → Update server**, enter
`http://<your-host>:8080`. (Persisted; `UpdateService` uses it first.)
You can also leave it empty to update from GitHub only.

## Admin API (auth: `Authorization: Bearer $ADMIN_KEY` or `?key=`)

```sh
# 1) upload builds (raw bytes)
curl -X PUT --data-binary @app-release.apk \
  -H "Authorization: Bearer $ADMIN_KEY" \
  http://<your-host>:8080/admin/upload/android.apk

curl -X PUT --data-binary @CuteBrowser.ipa \
  -H "Authorization: Bearer $ADMIN_KEY" \
  http://<your-host>:8080/admin/upload/ios.ipa

# 2) publish version + notes
curl -X POST -H "Content-Type: application/json" -H "Authorization: Bearer $ADMIN_KEY" \
  -d '{"version":"2.3.0","notes":"Bug fixes","mandatory":false}' \
  http://<your-host>:8080/admin/publish
```

## Release format (`GET /api/updates/latest`)

```json
{
  "version": "2.3.0",
  "notes": "Bug fixes",
  "mandatory": false,
  "publishedAt": "2026-11-28T00:00:00.000Z",
  "androidUrl": "http://host/downloads/android.apk",
  "iosUrl": "http://host/downloads/ios.ipa",
  "tag_name": "v2.3.0",
  "body": "Bug fixes",
  "assets": [
    { "name": "app-release.apk", "browser_download_url": "..." },
    { "name": "CuteBrowser.ipa", "browser_download_url": "..." }
  ]
}
```

The app reads `version`/`androidUrl`/`iosUrl` **and** GitHub-style
`tag_name`/`assets[].name|browser_download_url`, so it works against either.
`GET /api/updates/check?current=2.2.0` returns `{ updateAvailable, ... }`.

## Notes

- **iOS installs** still require code-signing; an unsigned IPA can't be
  sideloaded to a physical iPhone. Serve a *signed* IPA from your server for
  real iPhone auto-update. Android APK works as-is.
- Keep `ADMIN_KEY` secret. Use HTTPS in production.
