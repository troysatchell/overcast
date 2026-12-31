(() => {
  const api = typeof browser !== "undefined" ? browser : chrome;

  const PRESETS = {
    cartaDay: { whiteCap: 0.84, blackFloor: 0.04, saturation: 0.0, sepia: 0.06, grain: 0.045, redMode: false },
    warmPaperback: { whiteCap: 0.80, blackFloor: 0.05, saturation: 0.15, sepia: 0.22, grain: 0.055, redMode: false },
    colorsoft: { whiteCap: 0.85, blackFloor: 0.03, saturation: 0.35, sepia: 0.10, grain: 0.04, redMode: false },
    sunset: { whiteCap: 0.78, blackFloor: 0.045, saturation: 0.12, sepia: 0.34, grain: 0.05, redMode: false },
    amber: { whiteCap: 0.72, blackFloor: 0.05, saturation: 0.0, sepia: 0.56, grain: 0.055, redMode: false },
    ember: { whiteCap: 0.58, blackFloor: 0.055, saturation: 0.0, sepia: 0.72, grain: 0.05, redMode: false },
    deepRed: { whiteCap: 0.56, blackFloor: 0.03, saturation: 0.0, sepia: 0.9, grain: 0.045, redMode: true }
  };

  const DEFAULTS = {
    enabled: true,
    preset: "cartaDay",
    whiteCap: 0.84,
    saturation: 0.0,
    grain: 0.045,
    readingWidth: false,
    calmMotion: true,
    disabledDomains: []
  };

  const currentHost = (location.hostname || "").replace(/^www\./, "").toLowerCase();

  function ensureOverlays(active) {
    let grainEl = document.getElementById("flatpage-paper-overlay");
    let floorEl = document.getElementById("flatpage-floor-overlay");
    if (!active) {
      if (grainEl) grainEl.remove();
      if (floorEl) floorEl.remove();
      return;
    }
    const parent = document.documentElement || document.body;
    if (!parent) return;
    if (!floorEl) {
      floorEl = document.createElement("div");
      floorEl.id = "flatpage-floor-overlay";
      parent.appendChild(floorEl);
    }
    if (!grainEl) {
      grainEl = document.createElement("div");
      grainEl.id = "flatpage-paper-overlay";
      parent.appendChild(grainEl);
    }
  }

  function applyState(state) {
    const cfg = Object.assign({}, DEFAULTS, state || {});
    const disabledList = Array.isArray(cfg.disabledDomains) ? cfg.disabledDomains : [];
    const domainPaused = disabledList.includes(currentHost);
    const active = Boolean(cfg.enabled) && !domainPaused;

    const root = document.documentElement;
    if (!root) return;

    root.classList.toggle("flatpage-active", active);
    const preset = PRESETS[cfg.preset] || PRESETS.cartaDay;
    root.classList.toggle("flatpage-red-mode", active && preset.redMode);
    root.classList.toggle("flatpage-calm-motion", active && Boolean(cfg.calmMotion));
    root.classList.toggle("flatpage-reading-width", active && Boolean(cfg.readingWidth));

    if (active) {
      root.style.setProperty("--fp-white-cap", String(cfg.whiteCap));
      root.style.setProperty("--fp-contrast", String(Math.max(0.84, 1.0 - preset.blackFloor * 1.4)));
      root.style.setProperty("--fp-sat", String(cfg.saturation));
      root.style.setProperty("--fp-sepia", String(preset.sepia));
      root.style.setProperty("--fp-grain-opacity", String(cfg.grain));
      root.style.setProperty("--fp-black-floor-alpha", String(preset.blackFloor));
    }

    ensureOverlays(active);
  }

  function loadAndApply() {
    if (!api || !api.storage || !api.storage.local) {
      applyState(DEFAULTS);
      return;
    }
    api.storage.local.get(DEFAULTS, (stored) => applyState(stored));
  }

  loadAndApply();
  document.addEventListener("DOMContentLoaded", loadAndApply);

  if (api && api.storage && api.storage.onChanged) {
    api.storage.onChanged.addListener(() => loadAndApply());
  }
})();
