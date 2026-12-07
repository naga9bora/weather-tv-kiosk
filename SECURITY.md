<div align="center">

# 🛡️ Security

**Keyless by default. HTTPS only. No home coordinates in this repository.**

</div>

---

## 🧭 At a glance

| 🔎 Check | ✅ Status |
|---|---|
| 🔑 Provider keys in the repo | Never — `keys.local.json` or the environment |
| 🏠 Home coordinates in the repo | Never — `kiosk.local.json`, injected into *your* build |
| 📱 Device address in the repo | Never — passed per command |
| 🌐 Cleartext to a weather API | Blocked by the network security config |
| 🧩 Another app replacing the page | Blocked by the HMAC sidecar and scoped storage |
| 📦 Sharing the APK | **Don't** — it carries the keys you built with |

## 🔐 The short version

The dashboard has a **keyless core**: MET Malaysia forecasts and warnings,
Open-Meteo, NOAA METAR, JAS/APIMS air quality and RainViewer radar need no
account at all. Three optional free-tier keys (Tomorrow.io, OpenWeatherMap,
CARTO) are **never committed**. They live in `keys.local.json` (git-ignored) or
the environment, and are injected at build time into the APK only.

## 🗂️ What is in the repo, and what is not

Tracked: the page source, the MET district table, the Android app, the build
scripts and these docs. Never tracked:

| Path | Why |
|---|---|
| `keys.local.json` | provider keys and the page-signing key |
| `kiosk.local.json` | home location, METAR station, air-quality station |
| `.env` | environment overrides |
| `dist/`, `android/assets/` | built page and APK containing the above |
| `.sdk/`, `build/`, `cache/` | local toolchains and caches |

`keys.local.json` also holds a `page` value, generated on the first build. It is
not a provider key: it signs the page that `scripts/update-page.ps1` pushes to
the device, so `MainActivity` can reject a page written to shared storage by
another app.

> **History is forever.** Removing a key from a file does not remove it from git
> history. If a key ever reached a commit, rotate it with the provider — deleting
> the commit is not enough while the object is still reachable.

## 🧨 Threat model

This is a fixed display on a trusted LAN, not a multi-user server. The realistic
risks are:

1. **A leaked build.** Anyone who can read the APK can extract the provider
   keys, the page-signing key and the location baked into the page. Keep the
   APK private.
2. **A planted page.** Another app writing to shared storage could try to
   replace the kiosk page with its own JavaScript. The HMAC sidecar blocks it.
3. **A downgraded request.** A stray `http://` URL would expose API traffic to
   the network. The network security config refuses cleartext.
4. **Debug access.** WebView DevTools can read the page and its storage. It is
   off unless a maintenance window is open.
5. **A lost device.** The screen shows your district; the APK holds your keys.
   Treat physical access as access.

## 🛡️ Defences in depth

### 🔏 Page signing

A page pushed to external storage is loaded only when `index.html.hmac` matches
the HMAC-SHA256 of the file, keyed by the `page` value in the APK. This stops a
page planted by another app that does not know the key. It is **not** a
boundary against someone who can read the APK or the device's data.

### 📦 Scoped storage

The app targets SDK 29 on Android 10, so its external files directory is private
to the app; other apps cannot write there at all. `allowBackup` is off, so the
keys and location are not swept into a cloud backup.

### 🔒 HTTPS only

`android/res/xml/network_security_config.xml` permits cleartext for one host
only: the local fake origin `weather.local`, which `MainActivity` answers in
`shouldInterceptRequest()`. Every outbound request is HTTPS. The same file pins
`GlobalSign Root E46` for `eqmp.doe.gov.my` and `eqms.doe.gov.my` only, because
the box's Android 10 CA store predates that root; no other host gets the extra
anchor.

Every upstream host the kiosk talks to is additionally pinned with a
`<pin-set>` (leaf plus an intermediate/backup pin) in the same file, so a
CA-compromised or CA-rotating chain cannot MITM the weather feed even though the
CA store is frozen and the panel otherwise relies on it. The set is enforced by
the Android network security config, which covers `HttpsURLConnection` and
WebView traffic. Hosts that only needed a custom CA (JAS) keep it, and are pinned
as well.

### 🚪 Boot receiver

`BootReceiver` is `exported="false"`. It still receives the system boot and
package-replaced broadcasts, but other apps cannot target it explicitly.

### 🛠️ DevTools gate

`WebView.setWebContentsDebuggingEnabled` is off in a shipped build. A 10-minute
window opens with MENU ×3 or `adb shell am start ... --ez debug true`, and closes
itself. On `userdebug` firmware the platform forces WebView DevTools on
regardless, so on this box **wireless adb is the real boundary** — keep it off
outside maintenance.

### 🖥️ Local preview proxy

`app.py` listens on `127.0.0.1` by default because it holds the API keys. It
answers only local `Host`/`Origin` values, so a DNS-rebinding page cannot reach
it through its own hostname, and it sends no CORS header, so a cross-site page
cannot read the response. Pass `--host 0.0.0.0` only on a network you trust.

### 🌐 The Pages demo

`docs/index.html` is a static build for a public Kuala Lumpur location. It never
reads `kiosk.local.json`, contains no keys, and maps `/api/*` to keyless public
endpoints. The IPU on the demo is an Open-Meteo estimate, not JAS data.

## 🚫 What this does not protect against

- Someone with the APK, root or adb access. They can read the keys and the page.
- A compromised upstream or CA. HTTPS is only as good as the trust store.
- A key that leaks outside the repo. Rotate it; the app needs a rebuild.
- Physical access to the box.
- Anyone who can see the screen. It shows your district by design.

## 🔁 If something leaks

- **A provider key** — rotate it at the provider first, then put the new one in
  `keys.local.json` and run `python tools\build_apk.py`. A pushed page never
  carries provider keys, so no page repush is needed.
- **The `page` key** — delete the `page` entry and run
  `python tools\build_apk.py`; it generates a new one. Reinstall the APK so it
  carries the same key, then run `update-page.ps1` to re-sign the page. Until
  then, a planted page could pass the check.
- **The home district** — assume it is known. Change `kiosk.local.json`,
  rebuild the page and the APK, and repush both. Rotating a key does not
  un-publish a location.
- **The device address** — turn wireless adb off. The address alone is not
  access while adb is off; re-enable it from the box when you need it.

> The order matters: **rotate, rebuild, reinstall, repush.** Deleting the commit
> or the file does nothing while the old value is still valid upstream.

## 🚨 Reporting a vulnerability

Open a **private security advisory** instead of a public issue:

<https://github.com/naga9bora/weather-tv-kiosk/security/advisories/new>

Please include:

- the commit you tested (`git rev-parse HEAD`),
- the Android version and whether the build is `userdebug`,
- steps to reproduce and the impact,
- whether any key or location data is exposed.

Please do **not** include:

- real API keys, the page-signing key or `.env` contents,
- home coordinates, the METAR station id or a device address,
- screenshots that identify your home or network.

There is no bug bounty. This is a personal project: reports are handled on a
best-effort basis, and fixes land on `main`.

## ✅ Hardening checklist

- Keep `keys.local.json`, `kiosk.local.json`, `dist/` and `android/assets/` out
  of every commit; check `git status` first.
- Run the staged-tree scan in [AGENTS.md](AGENTS.md#secrets-and-personal-data)
  and read the diff by eye before pushing.
- Keep the APK private. For distribution use `build_apk.py --release` and keep
  the keystore and its password offline.
- Keep wireless adb off outside maintenance; the box is `userdebug`.
- Rotate a provider key immediately if a build, log or screenshot leaks it.
- Back up the `page` key: without it you cannot push a signed page.
- Use `app.py --host 0.0.0.0` only on a trusted LAN.
- Remember the demo is public: never point `build_demo.py` at your home
  district.

## 📚 Related

- [README.md](README.md) — what the panel does and how to run it.
- [AGENTS.md](AGENTS.md) — contributor rules, including the secret scan.
- [LICENSE](LICENSE) — MIT.
