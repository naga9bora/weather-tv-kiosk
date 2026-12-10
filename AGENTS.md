<div align="center">

# 🤖 AGENTS.md

**Working notes for coding agents.** The product is a *single always-on lobby
display*. If it shows a hole, a clipped card, a raw error page or a frozen
frame, it has failed — even if the code "works".

Read this before touching the page.

</div>

---

> **The one rule behind all the others:** the panel must never look broken.
> Every constraint below exists to keep that true.

## 🧭 Contents

- [🗺️ What this is](#what-this-is)
- [🚧 Hard constraints](#hard-constraints)
- [🚀 Build, deploy, verify](#build-deploy-verify)
- [📐 Layout invariants](#layout-invariants)
- [🌦️ Data and resilience rules](#data-and-resilience-rules)
- [🔑 Secrets and personal data](#secrets-and-personal-data)
- [🧰 Device and tooling gotchas](#device-tooling-gotchas)
- [✅ When you change behaviour](#when-you-change-behaviour)

## <a id="what-this-is"></a>🗺️ What this is

A 1280x720 WebView kiosk on an Android TV box, plus the shell that hosts it.

| Path | What it is |
|---|---|
| `static/index.html` | The whole page: CONFIG, data fetching, rendering, housekeeping. |
| `static/style.css` | All styles. Inlined into `dist/index.html` at build time. |
| `static/vendor/leaflet.*` | Vendored Leaflet 1.9.4, inlined too. |
| `android/` | The shipping app: `MainActivity`, manifest, icons. Built without Gradle. |
| `tools/build_html.py` | `static/` + `data/locations.json` + `kiosk.local.json` -> `dist/index.html`. |
| `tools/build_demo.py` | The same page + `tools/demo_shim.js` -> `docs/index.html` for GitHub Pages. |
| `tools/build_apk.py` | `dist/index.html` + `android/` + local keys -> signed APK. |
| `tools/new-avd.ps1` | Second AVD on a modern system image (default API 36, WebView 133) for compatibility checks. |
| `scripts/update-page.ps1` | Push a new page, keep `.bak`, restart. No APK rebuild. |
| `scripts/install.ps1` | Install the APK and grant the autostart app-op. |
| `app.py` | Local preview server with the same `/api/*` routes as the shell. |
| `data/locations.json` | 440 MET districts, 277 with coordinates. Public data. |
| `docs/index.html` | Generated Pages demo. Never hand-edit; `tools/build_demo.py` owns it. |
| `docs/kiosk.png` | README screenshot, captured from the real device. |
| `native/` | A separate, older Gradle app. **Not** what ships. Do not wire it into the build. |

> **Never commit:** `dist/`, `build/`, `android/assets/`, `.sdk/`, `cache/`,
> `keys.local.json` and `kiosk.local.json`. They are git-ignored for a reason.

## <a id="hard-constraints"></a>🚧 Hard constraints

If a change needs one of these to bend, stop and rethink the change.

1. **The device WebView is Chrome 74.** No `clamp()`, `min()`, `max()`, `dvh`,
   `svh`, flex `gap`, `inset`, `??`, optional chaining, or top-level `await` in
   the page. Do not add a framework, a bundler, or an npm dependency. That is
   the floor: a current WebView must pass too ([🧪 A second WebView](#build-deploy-verify)).
2. **Vertical sizing is `calc(var(--vh) * N)`** where `--vh` is set from
   `window.innerHeight` (720px on the panel). Do not hard-code pixel heights for
   layout sections.
3. **Edit `static/style.css`, never `dist/`.** CSS is concatenated into a
   `<style>` block by `build_html.py`; edits to `dist/` are overwritten.
4. **Keep the panel complete.** No placeholder boxes, no "no data" holes, no
   scrollbars. A dead source must degrade to the last good value or hide one
   element, not empty a region.
5. **Do not call `radarMap.remove()` at runtime.** It has rebooted/hung the box.
   Update layers in place; hide the card only if no frame ever loaded.
6. **Never `stop adbd; start adbd`** on the device. It drops the wireless link
   and needs physical access to recover.
7. **The page is plain text on `/sdcard`.** No secret may appear in it. Keys are
   read by the shell from `keys.properties` and by `app.py` from
   `keys.local.json` / environment. Proxies exist for this reason: `/api/nowcast`,
   `/api/metar`, `/api/owm/*`, `/api/basemap/*`, `/api/rainviewer/*`,
   `/api/radar/*`, `/api/haze`.
   The external page must be **signed**: `scripts/update-page.ps1` pushes an
   `index.html.hmac` sidecar (HMAC-SHA256 keyed by `keys.local.json` → `page`),
   and `MainActivity` refuses a page whose sidecar does not match. Never push a
   page with `adb push` alone — use the script.
8. **HTTPS only.** The document origin is the fake `http://weather.local`, which
   `shouldInterceptRequest` answers locally. Every outbound call (APIs, tiles,
   ISP geolocation) must be HTTPS; `android/res/xml/network_security_config.xml`
   permits cleartext for `weather.local` only, so a stray `http://` URL fails
   instead of silently downgrading. Do not re-add `usesCleartextTraffic`.
9. **User-facing text is Bahasa Malaysia.** Keep existing labels and status
   words (`ok`, `ok · cache`, `ralat`, `basi N min`) consistent.

## <a id="build-deploy-verify"></a>🚀 Build, deploy, verify

The device address is never stored; use `-Device <ip:5555>` or `KIOSK_DEVICE`.

```powershell
# page-only change (normal case, ~2 s push + app restart)
python tools\build_html.py
powershell -ExecutionPolicy Bypass -File .\scripts\update-page.ps1 -Device $env:KIOSK_DEVICE

# shell/Java change
python tools\build_apk.py
python tools\build_apk.py --release   # private signing key (uninstall first)
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -Device $env:KIOSK_DEVICE

# local preview with the same proxies
python app.py                      # http://127.0.0.1:8080

# rebuild the committed GitHub Pages demo
python tools\build_demo.py         # -> docs/index.html

# one-command health check (8 assertions)
python tools\smoke.py --device $env:KIOSK_DEVICE

# evaluate JS in the running page
adb -s <device> forward tcp:9222 localabstract:webview_devtools_remote_<pid>
python tools\cdp.py eval "document.getElementById('status').textContent"
```

### 🧪 A second WebView

Chrome 74 is the floor, not the only engine. A current WebView honours two
system settings the box ignores, and each one has already broken the panel:
the font scale (at 1.3 the air-quality card overflowed its container by 21 px
and clipped) and the system dark theme. `MainActivity` pins both —
`setTextZoom(100)` and algorithmic darkening off — so one page renders the same
on 74 and on 133+. Keep those calls.

`tools/new-avd.ps1` builds a matching test box (1280x720 at 160 dpi, so the same
CSS-pixel panel) on a modern image:

```powershell
powershell -ExecutionPolicy Bypass -File tools\new-avd.ps1 -Install   # once, ~1.5 GB
python tools\smoke.py --device emulator-5556                          # default port
```

Then vary what the old WebView ignores: `settings put system font_scale 2.0`,
`cmd uimode night yes`, `wm size 1920x1080`. All must still pass with 16px type.
Run it after layout or type changes, not only after page-logic changes.

### 🔏 How the push works

`update-page.ps1` signs the page with the `page` key from `keys.local.json`
(generated by the first `build_apk.py` run), copies the running page and its
sidecar to `index.html.bak`, and checks the pushed byte counts. The shell loads
`index.html` -> `index.html.bak` -> packaged asset, and marks a copy that never
sends a heartbeat within 90 s as unbootable (keyed by length+mtime), so a broken
push costs ~90 s once. A page with a missing or wrong `.hmac` is skipped.

After a restart the app needs ~45 s before the DevTools page target exists; a
first probe may print "no page target". That is normal.

### 🛠️ DevTools

DevTools is off by default in a shipped APK. `build_apk.py --debug` keeps it on
for development; otherwise open a 10-minute window with MENU x3 or
`adb shell am start -n tv.weather.kiosk/.MainActivity --ez debug true`.
`tools/smoke.py` opens that window itself when the page is unreachable. On a
`userdebug` firmware the platform forces WebView DevTools on regardless (this TV
box does), so keep wireless adb off outside maintenance; the app-level gate is
still correct on user builds.

## <a id="layout-invariants"></a>📐 Layout invariants

Measured on the panel (1280x720, warning banner hidden):

| Section | Height |
|---|---|
| Radar | 317 px |
| Now | 352 px |
| Forecast | 253 px |
| Overflow | 0 px |

When an active warning is shown, `main` loses ~40 px and the air-quality card
must still fit; `renderHaze()` hides its guidance line rather than clipping it.
`tools/smoke.py` asserts no container overflow and nothing outside the viewport;
run it after any layout change. When the air-quality card hides itself
(`body.no-haze`), the now card absorbs the freed column space and centres its
content — never leave a half-empty column behind.

## <a id="data-and-resilience-rules"></a>🌦️ Data and resilience rules

- Refresh every 10 min. Forecast comes from MET Malaysia
  (`api.data.gov.my`, keyless); current conditions prefer a fresh NOAA METAR
  (< 110 min), then Open-Meteo, then OpenWeatherMap.
- `safeRefresh()` is the only entry point: one cycle at a time, a 2-minute
  freshness guard on non-forced calls, and a 60 s → 5 min backoff retry when a
  cycle rendered nothing. A forced call made mid-cycle runs right after it.
- 60-minute rain outlook is Tomorrow.io only, via `/api/nowcast`; free tier is
  25 calls/h (the kiosk uses ~6). A failure keeps the previous line.
- Radar tiles are counted (`radarTilesOk`). A new frame sits over the old one
  and only replaces it once a `tileload` fires; if every rain tile fails (or
  none arrive in 10 s), the old frame stays, or the card hides when there was
  none. Never show a basemap-only radar: it reads as "no rain".
- If the first cycle renders nothing and `bootFromCache()` painted nothing, the
  boot overlay swaps `Mengenal pasti lokasi…` for `Tiada sambungan internet`
  and keeps retrying. Never leave a first visit on an endless spinner.
- Last-good cache (`CACHE_TTL_MS`, 12 h) covers current, METAR, forecast rows
  and air quality (IPU) in memory + `localStorage`. Cached data keeps its
  original timestamps.
- `bootFromCache()` paints that copy before the network: `wk:loc` (the resolved
  place) plus the source caches, then `safeRefresh()` corrects it. It sets
  `lastGood` to the *cache* time so the footer says `ok · cache` and ages into
  `basi N min`; it must never look fresh. The boot overlay stays up when there
  is nothing to paint.
- Warnings are awaited with the rest of the cycle (a race used to hide the
  banner) and their "berakhir dalam" countdown is repainted by the 30 s
  housekeeping tick; an expired warning hides itself.
- Footer status is three-state: `ok`, `ok · cache`, and `ralat` only when
  nothing rendered at all. Do not reintroduce per-source error strings.
- Staleness: amber `basi N min` after 20 min, red after 45.
- The IPU card carries no timestamp of its own; the reading time is parsed from
  the APIMS `DATETIME` and painted on the card (`cerapan HH:MM`, amber
  `basi N · HH:MM` past 3 h), because a cached reading with no age looks live.
- Night dimming, burn-in drift, hourly header blanking and the 04:00 reload live
  in the "Kiosk housekeeping" block of `static/index.html`.
- Keep housekeeping best-effort (`try/catch`), never allowed to break rendering.

## <a id="secrets-and-personal-data"></a>🔑 Secrets and personal data

The repository is **public**. Treat every diff as published.

| Never commit | What it holds |
|---|---|
| `keys.local.json` | provider keys and the page-signing key |
| `kiosk.local.json` | home district, METAR station, air-quality station |
| `dist/`, `android/assets/` | built page and APK containing both |

- `keys.local.json` = `{"tomorrow": "...", "owm": "...", "carto": "...", "page": "..."}`,
  git-ignored. Environment variables `TOMORROW_KEY`, `OWM_KEY`, `CARTO_KEY`
  override the provider keys. A missing provider key fails `build_apk.py` on
  purpose; a running APK answers `503 Not Configured` for that proxy. `page` is
  not a provider key: it signs pushed pages (HMAC-SHA256) and is generated on
  the first build if absent. Treat it as a local secret too.
- `kiosk.local.json` = `{"manual": {...}, "metar": "...", "hazeStation": "..."}`,
  git-ignored. `build_html.py` injects all three; the repo ships `manual: null`,
  `metarStation: null`, `hazeStation: ""`. Without them the page resolves from
  GPS/ISP, skips the METAR fallback and picks the nearest air-quality station.
  Never commit home coordinates, a station id, a building name or a device
  address. The page shows "stesen METAR", never the configured station name.
- Read local JSON with `utf-8-sig`: Notepad and PowerShell add a BOM, and plain
  `utf-8` silently returns nothing.
- Before committing, scan the staged tree (review anything it prints):

  ```powershell
  # keys, tokens, emails and IPv4 literals
  git grep --cached -n -i -E "api[_-]?key|token|secret|passw|@[a-z0-9.-]+\.[a-z]{2,}|[0-9]{1,3}(\.[0-9]{1,3}){3}"
  ```

  Then review `git diff --cached` by eye and open any staged screenshot: high
  precision coordinates and a home label survive every automated scan.

- `docs/kiosk.png` must be captured with a generic on-screen location label
  (temporarily set the note to `manual - lokasi tetap`), then restore
  `kiosk.local.json`. A screenshot can leak what the code does not.
- **The repository is public.** Treat every diff as published: no keys, no home
  coordinates, no device address, no identifying screenshot. The keys were
  scrubbed from all commits, but GitHub may still serve unreachable objects by
  SHA until it garbage-collects — rotate the keys if you want certainty.
- `app.py` listens on `127.0.0.1` by default and proxies the keys; only bind
  `0.0.0.0` on a network you trust.
- The Pages demo (`tools/build_demo.py`) deliberately ignores `kiosk.local.json`:
  it pins public Kuala Lumpur and maps `/api/*` to keyless endpoints in
  `tools/demo_shim.js`. Keep it keyless and public-location only; it is not
  shipped to the TV.
- `build_apk.py --allow-keyless` builds without keys; the default still fails on
  a missing key.

## <a id="device-tooling-gotchas"></a>🧰 Device and tooling gotchas

- **The CA store is frozen.** The box is Android 10 and its CA store has 138
  roots. It does **not** carry `GlobalSign Root E46`; when `eqms.doe.gov.my`
  renewed onto that root, `/api/haze` started failing with
  `Trust anchor not found` and the IPU card sat on a cached reading with no age,
  so the panel still looked healthy. The fix is a per-host `<trust-anchors>`
  entry in `network_security_config.xml` plus the public root in
  `android/res/raw/globalsign_root_e46.pem` — never a global "trust everything"
  override. If another upstream renews onto a newer root, pin it the same way;
  check with `emulator -accel-check` + a real APK install rather than trusting
  the desktop browser, which fetches intermediates.
- **Every upstream host is pinned.** All hosts the kiosk fetches carry a
  `<pin-set>` (leaf plus an intermediate/backup pin) in
  `network_security_config.xml`, not just the CA store. That is what turns "the
  CA store might miss a future root" into "the panel cannot be fed through a
  rogue CA at all". The pin-set applies to WebView traffic too, not just
  `HttpsURLConnection`.
- **The bridge thread is not the UI thread.** The WebView `JavaBridge` thread
  invokes `@JavascriptInterface` methods on the host; every WebView method and
  Activity method they touch must run on the main looper. Callbacks doing
  `web.getUrl()` / `moveTaskToBack()` directly from the bridge thread throw
  "A WebView method was called on thread 'JavaBridge'", which killed the
  liveness beat and put the watchdog into a fallback-reload loop. Marshal via
  the main-thread `Handler` before touching the WebView.
- **An even emulator console port.** `emulator -port N` opens the console on `N`
  and adb on `N+1`, and adb only accepts an odd port, so an odd `N` (e.g. 5555)
  leaves the device `offline` for good. Use an even console port: 5554, 5556,
  5558. `tools/new-avd.ps1` refuses odd ones.
- **Spaces break adb.** `adb push`/`install` fail on paths containing spaces;
  stage files in `%TEMP%` first. Example device id: `192.0.2.10:5555`
  (documentation range).
- **Autostart needs an app-op.** The box runs Android 10.
  `SYSTEM_ALERT_WINDOW` is required for autostart from `BOOT_COMPLETED`;
  `install.ps1` grants it.
- **No binary redirection.** PowerShell is CRLF/BOM-friendly only if you avoid
  binary redirection (`adb exec-out ... > file` corrupts PNG; use `adb pull`).
- **429 is not a bug.** Tomorrow.io returns 429 when the hourly quota is
  exhausted by repeated app restarts; it recovers within the hour and is not a
  code bug.
- **Two tools, two jobs.** `tools/audit.py` prints a layout snapshot;
  `tools/smoke.py` is the pass/fail gate.

## <a id="when-you-change-behaviour"></a>✅ When you change behaviour

Update `README.md` (tables for sources, kiosk behaviour, keys) and this file if
you add a constraint, a proxy, or a new local config file. Then:

1. `python tools\build_html.py`
2. `python tools\smoke.py --device ...` — all 8 checks must pass on the TV and,
   after a layout or type change, on a modern WebView (`emulator-5556`)
3. screenshot the panel once, before and after any visual change
4. commit only source: no `dist/`, no keys, no home location
