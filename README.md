# TV Weather Dashboard

An always-on weather screen for an Android TV box. One fullscreen page, no
menus, no login: it boots straight into the panel, heals itself, and needs no PC
once installed.

![The kiosk running on a 1280x720 TV](docs/kiosk.png)

**Live demo:** <https://naga9bora.github.io/weather-tv-kiosk/> — static build for
Kuala Lumpur; the IPU is an Open-Meteo estimate.

## What it shows

- **Header** — place, date and a live clock.
- **Now** — temperature, feels-like, humidity, wind, rain, UV, sunrise/sunset.
- **Air quality** — the IPU number and its band, with the station's reading
  time (`cerapan HH:MM`, amber `basi N · HH:MM` once the reading is older than
  three hours). The IPU carries no timestamp of its own, so a stopped upstream
  used to leave a reading that looked live forever.
- **7-day forecast** — MET Malaysia's district forecast.
- **Radar** — the latest RainViewer frame over a dark basemap, with a one-line
  60-minute rain outlook underneath.
- **Warnings** — a banner when MET issues an advisory for your state.

Everything comes from free public sources. Three provider keys are optional; the
panel renders without them (see [Optional keys](#optional-keys)).

## Try it on your PC

```powershell
python app.py        # then open http://127.0.0.1:8080
```

Python 3 only. It serves the built page and the same `/api/*` proxies the app
uses, so what you see here is what the TV shows. Rebuild the page first with
`python tools\build_html.py` if you changed anything in `static/`.

The GitHub Pages copy is a separate, static build:

```powershell
python tools\build_demo.py
```

That writes `docs/index.html` (committed). Point GitHub Pages at **main /docs**;
rebuild and commit it whenever `static/` changes. It never reads
`kiosk.local.json`, so the demo cannot leak a home district.

## Put it on a TV box

You need Python and a JDK on the PC. No Android Studio, no Gradle.

```powershell
python tools\build_apk.py                    # dist\weather-kiosk.apk
powershell -ExecutionPolicy Bypass -File .\scripts\install.ps1 -Device 192.0.2.10:5555
```

Then set the address once so the helper scripts remember it:

```powershell
$env:KIOSK_DEVICE = "192.0.2.10:5555"
```

The app starts itself after a reboot, keeps the screen on and swallows the BACK
button. The device address is deliberately never stored in the repo.

## Update it later

The page lives on the TV as a normal file, so a content or style change does not
need a new APK — about two seconds:

```powershell
python tools\build_html.py
powershell -ExecutionPolicy Bypass -File .\scripts\update-page.ps1 -Device $env:KIOSK_DEVICE
```

Rebuild the APK only when something under `android/` changes.

## Where the weather comes from

| Piece | Source |
|---|---|
| 7-day forecast, warnings | **MET Malaysia** via `api.data.gov.my` — official data, no key |
| Current conditions | **NOAA METAR** → Open-Meteo → OpenWeatherMap |
| 60-minute rain outlook | **Tomorrow.io** (optional key) |
| Radar | **RainViewer**, over a CARTO / Esri / OSM basemap |
| Air quality | **JAS / APIMS** (`eqms.doe.my`) |
| Location | `ipinfo.io` → `ipwho.is` |

MET also offers its own token API (`api.met.gov.my`, 1,000 requests/day). Put the
token in `CONFIG.metToken` and the dashboard uses it directly instead of the
public mirror. It is optional: the mirror already carries MET's own forecast and
advisory text.

### Optional keys

Tomorrow.io, OpenWeatherMap and CARTO each need a free key. They are read at
build time from the environment (`TOMORROW_KEY`, `OWM_KEY`, `CARTO_KEY`) or from
a git-ignored `keys.local.json`:

```json
{ "tomorrow": "...", "owm": "...", "carto": "..." }
```

Keys are proxied by the app shell and never appear in the page or the
repository. Without them the dashboard still renders: the nowcast line, the OWM
fallback or the CARTO tiles are simply skipped. `app.py` binds to `127.0.0.1` by
default because it proxies those keys.

## How it picks your location

1. **Manual** (recommended for a fixed display) — put your district in
   `kiosk.local.json`; it is injected at build time and no permission is asked.
2. **GPS** — browser geolocation, then the nearest MET district. Android will
   ask for permission the first time.
3. **IP address** — the public IP is mapped to the nearest district, for boxes
   with no GPS or a denied permission.
4. **Fallback** — the first district in `data/locations.json`, so the panel
   still renders with no network at all.

```json
{ "manual": { "locationId": "Ds054", "lat": 3.0, "lon": 101.4,
              "region": "Selangor", "note": "manual" } }
```

Find an id with `python tools\find_location.py kuala`. The same file can carry
`metar` (an airport station for ground-truth observations) and `hazeStation`
(an air-quality station name); both are optional.

## How it stays up

This is a lobby panel, so the rules are simple: never a hole, never a raw error
page, never a frozen frame.

- **Live data, every 10 minutes.** One refresh at a time; if a cycle renders
  nothing at all it retries in 60 s instead of waiting for the next one.
- **Cache for the first paint only.** A reload (including the nightly one)
  paints the last good panel in about 100 ms, then the live fetch replaces it.
  The footer is honest about it: `ok`, `ok · cache`, `basi N min` after 20 min
  (amber) and 45 min (red), or `ralat` only when nothing rendered at all.
- **A dead source degrades, it does not blank.** The last good value stays for
  up to 12 h, and the radar keeps its previous frame.
- **An empty radar is not "no rain".** If a frame's rain tiles all fail (or none
  arrive in 10 s), the previous frame stays; with no previous frame the card
  hides itself, because a basemap with no rain layer reads as clear skies.
- **A first visit with no network says so.** With no cache to paint, the boot
  screen shows `Tiada sambungan internet` and keeps retrying, instead of
  spinning on "Mengenal pasti lokasi…" forever.
- **A hidden card leaves no hole.** If the air-quality source dies entirely the
  card hides itself and the now card absorbs the freed space (content centred)
  instead of leaving a half-empty column behind.
- **Self-healing.** The page sends a heartbeat every 30 s; after 4 minutes of
  silence the shell rebuilds the WebView. A pushed page that never boots falls
  back to the previous copy after 90 s.
- **Burn-in care.** The layout drifts 2 px every 30 min, the header blanks for
  30 s each hour, the screen dims 23:30–06:30 and the page reloads at 04:00.

## Settings

| What | Where |
|---|---|
| Location, METAR station, air-quality station | `kiosk.local.json` |
| Theme, radar region, refresh interval, observation preference | `CONFIG` at the top of `static/index.html` |
| Provider keys, release signing | `keys.local.json` or environment |

The theme can also be changed on the device: click the `tema:` badge in the
footer to cycle dark → light → auto. Set `radar: false` in `CONFIG` to hide the
radar and show the 12-hour strip instead.

![Light theme variant](docs/kiosk-light.png)

## Things to know

- The forecast is for your **district**, not your street. That is a MET limit.
- Warnings are matched by state, so a national advisory can appear even when
  your area is unaffected — the banner carries the full text.
- MET's forecast text is in Malay; the dashboard translates the standard
  phrases and keeps the original underneath.
- The device WebView is Chrome 74. If you edit the page, avoid `clamp()`,
  `dvh`, flex `gap` and `??`.

## Project layout

```
weather-tv/
  static/            the page: index.html (logic + CONFIG), style.css, vendor/
  data/              MET district ids and coordinates
  android/           the kiosk app (Java, manifest, icons)
  tools/             build, build_demo, find_location, smoke, cdp
  scripts/           install, update-page, uninstall
  app.py             local preview server with the same proxies
  docs/              README screenshots + the generated GitHub Pages demo
  dist/              built page and APK (git-ignored)
```

## Health check

```powershell
python tools\smoke.py                 # 8 assertions against the running app
python tools\smoke.py --json          # raw values
```

It connects over adb and checks that the page renders, the status is not an
error, the forecast has cards, the temperature is present, the Android bridge is
alive, the app fills the panel and nothing is clipped or overflowing. Exit code
1 means something needs attention.

## Repository and docs

<https://github.com/naga9bora/weather-tv-kiosk>

- `AGENTS.md` — working notes for contributors: hard constraints, build/deploy
  loop, layout invariants, secrets rules.
- `SECURITY.md` — what is git-ignored and how to report a vulnerability.
- `LICENSE` — MIT.

Not tracked (generated or private): `.sdk/`, `build/`, `dist/`,
`android/assets/`, `cache/`, `keys.local.json`, `kiosk.local.json`.

### Release builds

The default APK is signed with a shared debug key, which is fine for one device
you control. For distribution use `python tools\build_apk.py --release`: it
creates a private keystore in `.sdk/` on first run and stores its password in
`keys.local.json`. Switching to it needs an uninstall first
(`scripts\install.ps1 -Reinstall`), which wipes app data.
