/* =====================================================================
   GitHub Pages demo shim — never shipped to the TV.

   The kiosk calls same-origin /api/* routes served by its Python/Java host:
   that keeps provider keys off the page and works around a frozen CA store.
   GitHub Pages is static, so this shim maps the same routes onto public,
   keyless endpoints that send CORS headers:

     /api/basemap/*        -> CARTO raster tiles (keyless)
     /api/rainviewer/maps  -> RainViewer public API
     /api/rainviewer/tile  -> RainViewer tile cache
     /api/haze             -> Open-Meteo air quality (US AQI, an estimate)
     /api/nowcast, /api/owm/*, /api/metar -> 503, and the page degrades

   This file is inlined after Leaflet and before the page's CONFIG script, so
   both the fetch wrapper and the L.tileLayer wrapper are in place before the
   first radar render. The demo location (Kuala Lumpur) comes from the build.
   Chrome 74 syntax: var/function only, no optional chaining or ??.
   ===================================================================== */
(function () {
  var nativeFetch = window.fetch ? window.fetch.bind(window) : null;
  if (!nativeFetch) return;

  var DEMO_LAT = 3.14367;
  var DEMO_LON = 101.69012;

  function jsonResponse(body, status) {
    return new Response(JSON.stringify(body), {
      status: status || 200,
      headers: { "Content-Type": "application/json; charset=utf-8" }
    });
  }

  function unavailable() {
    return jsonResponse({ error: "not available in the static demo" }, 503);
  }

  /* ---- tiles: Leaflet loads them with <img>, so a fetch shim cannot help.
     Rewrite the kiosk's proxy URLs at the factory, before any layer exists. */
  function demoTile(url) {
    if (typeof url !== "string") return url;
    var m = url.match(/^\/api\/basemap\/(dark|light)\/(labels\/)?\{z\}\/\{x\}\/\{y\}\.png$/);
    if (m) {
      /* CARTO's raster endpoint watermarks keyless tiles ("API KEY REQUIRED"),
         so the demo uses Esri's keyless Canvas basemap — the same dark/light
         pair the kiosk already falls back to when CARTO fails. */
      var light = m[1] === "light";
      var service = m[2]
        ? (light ? "World_Light_Gray_Reference" : "World_Dark_Gray_Reference")
        : (light ? "World_Light_Gray_Base" : "World_Dark_Gray_Base");
      return "https://server.arcgisonline.com/ArcGIS/rest/services/Canvas/"
        + service + "/MapServer/tile/{z}/{y}/{x}";
    }
    if (url.indexOf("/api/rainviewer/tile?") === 0) {
      var params = {}, q = url.split("?")[1] || "";
      q.split("&").forEach(function (part) {
        var i = part.indexOf("=");
        if (i > 0) {
          params[decodeURIComponent(part.slice(0, i))] = decodeURIComponent(part.slice(i + 1));
        }
      });
      var f = params.f || "", z = params.z || "", x = params.x || "", y = params.y || "";
      if (f.indexOf("/v2/radar/") !== 0 || f.indexOf("..") >= 0) return url;
      if (!z || !x || !y) return url;
      /* z/x/y are still Leaflet placeholders here; the layer substitutes them. */
      return "https://tilecache.rainviewer.com" + f + "/256/" + z + "/" + x + "/" + y + "/2/1_1.png";
    }
    return url;
  }

  if (window.L && typeof window.L.tileLayer === "function") {
    var originalTileLayer = window.L.tileLayer;
    var demoTileLayer = function (url, opts) {
      var rewritten = demoTile(url);
      if (typeof url === "string" && url.indexOf("/api/basemap/") === 0
          && url.indexOf("/labels/") < 0) {
        /* The kiosk config carries CARTO's attribution; the demo's tiles are
           Esri, so correct the Leaflet attribution too. */
        opts = opts || {};
        opts.attribution = '&copy; <a href="https://www.esri.com/">Esri</a> '
          + '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>';
      }
      return originalTileLayer.call(window.L, rewritten, opts);
    };
    for (var k in originalTileLayer) {
      if (Object.prototype.hasOwnProperty.call(originalTileLayer, k)) demoTileLayer[k] = originalTileLayer[k];
    }
    window.L.tileLayer = demoTileLayer;
  }

  /* JAS/APIMS sends CORS only for eqmp.doe.gov.my, so the official IPU cannot
     be read from a static page. Open-Meteo's US AQI uses the same 0/50/100/
     200/300 bands and keeps the card complete; the demo labels it ANGGARAN.
     `data` (not `features`) keeps the page's portal-mode parsing. */
  function haze() {
    var u = "https://air-quality-api.open-meteo.com/v1/air-quality"
      + "?latitude=" + DEMO_LAT + "&longitude=" + DEMO_LON
      + "&current=us_aqi,pm2_5&timezone=Asia%2FKuala_Lumpur";
    return nativeFetch(u, { cache: "no-store" }).then(function (r) {
      if (!r.ok) return jsonResponse({ data: [] });
      return r.json().then(function (d) {
        var c = d && d.current;
        if (!c || c.us_aqi == null) return jsonResponse({ data: [] });
        var stamp = String(c.time || "").replace("T", " ").slice(0, 16);
        return jsonResponse({
          data: [{
            STATION_LOCATION: "DEMO Kuala Lumpur",
            API: Math.round(c.us_aqi),
            DATETIME: stamp,
            LATITUDE: DEMO_LAT,
            LONGITUDE: DEMO_LON
          }]
        });
      });
    }).catch(function () {
      return jsonResponse({ data: [] });
    });
  }

  window.fetch = function (input, init) {
    var raw = typeof input === "string" ? input : (input && input.url) || "";

    /* The page beacons diagnostics to the local preview server. There is no
       server behind GitHub Pages; swallow it instead of a console error. */
    if (raw.indexOf("127.0.0.1:8080/beacon") >= 0) {
      return Promise.resolve(new Response(null, { status: 204 }));
    }

    var u;
    try {
      u = new URL(raw, window.location.href);
    } catch (e) {
      return nativeFetch(input, init);
    }
    if (u.origin !== window.location.origin || u.pathname.indexOf("/api/") !== 0) {
      return nativeFetch(input, init);
    }

    if (u.pathname === "/api/rainviewer/maps") {
      return nativeFetch("https://api.rainviewer.com/public/weather-maps.json", { cache: "no-store" });
    }
    if (u.pathname === "/api/haze") {
      return haze();
    }
    return unavailable();
  };

  /* The demo tiles come from Esri, so the kiosk's CARTO credit would be a lie.
     installRadarBase() rewrites this line on every theme change; the observer
     keeps the corrected text in place. */
  function tidyCredit() {
    var el = document.getElementById("radarProviders");
    if (!el || el.textContent.indexOf("Esri") >= 0) return;
    el.textContent = "\u00a9 Esri \u00b7 OpenStreetMap \u00b7 RainViewer";
  }

  tidyCredit();
  var credit = document.getElementById("radarProviders");
  if (window.MutationObserver && credit) {
    new MutationObserver(tidyCredit).observe(credit, { childList: true, subtree: true });
  }
})();
