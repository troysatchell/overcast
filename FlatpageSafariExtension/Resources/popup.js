(() => {
  const api = typeof browser !== "undefined" ? browser : chrome;

  const PRESETS = [
    { id: "cartaDay", label: "Paper", whiteCap: 0.84, saturation: 0.0, grain: 0.045 },
    { id: "warmPaperback", label: "Warm", whiteCap: 0.80, saturation: 0.15, grain: 0.055 },
    { id: "colorsoft", label: "Colorsoft", whiteCap: 0.85, saturation: 0.35, grain: 0.04 },
    { id: "sunset", label: "Sunset", whiteCap: 0.78, saturation: 0.12, grain: 0.05 },
    { id: "amber", label: "Amber", whiteCap: 0.72, saturation: 0.0, grain: 0.055 },
    { id: "ember", label: "Ember", whiteCap: 0.58, saturation: 0.0, grain: 0.05 },
    { id: "deepRed", label: "Red", whiteCap: 0.56, saturation: 0.0, grain: 0.045 }
  ];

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

  let state = Object.assign({}, DEFAULTS);
  let activeHost = "";

  const $ = (id) => document.getElementById(id);

  function save(patch) {
    state = Object.assign({}, state, patch);
    api.storage.local.set(state);
    render();
  }

  function render() {
    $("enabledToggle").checked = state.enabled;
    $("statusText").textContent = state.enabled ? "On" : "Off";
    $("whiteCap").value = state.whiteCap;
    $("whiteCapVal").textContent = `${Math.round(state.whiteCap * 100)}%`;
    $("saturation").value = state.saturation;
    $("saturationVal").textContent = `${Math.round(state.saturation * 100)}%`;
    $("grain").value = state.grain;
    $("grainVal").textContent = `${(state.grain * 100).toFixed(1)}%`;
    $("readingWidth").checked = state.readingWidth;
    $("calmMotion").checked = state.calmMotion;

    const grid = $("presetsGrid");
    grid.innerHTML = "";
    PRESETS.forEach((p) => {
      const btn = document.createElement("button");
      btn.className = "preset-btn" + (state.preset === p.id ? " active" : "");
      btn.textContent = p.label;
      btn.onclick = () => save({ enabled: true, preset: p.id, whiteCap: p.whiteCap, saturation: p.saturation, grain: p.grain });
      grid.appendChild(btn);
    });

    const btn = $("domainToggleBtn");
    if (activeHost) {
      const isPaused = state.disabledDomains.includes(activeHost);
      btn.textContent = isPaused ? `Enable on ${activeHost}` : `Pause on ${activeHost}`;
      btn.disabled = false;
    } else {
      btn.textContent = "Per-site toggle unavailable";
      btn.disabled = true;
    }
  }

  $("enabledToggle").onchange = (e) => save({ enabled: e.target.checked });
  $("whiteCap").oninput = (e) => save({ whiteCap: parseFloat(e.target.value) });
  $("saturation").oninput = (e) => save({ saturation: parseFloat(e.target.value) });
  $("grain").oninput = (e) => save({ grain: parseFloat(e.target.value) });
  $("readingWidth").onchange = (e) => save({ readingWidth: e.target.checked });
  $("calmMotion").onchange = (e) => save({ calmMotion: e.target.checked });

  $("domainToggleBtn").onclick = () => {
    if (!activeHost) return;
    const set = new Set(state.disabledDomains);
    if (set.has(activeHost)) set.delete(activeHost);
    else set.add(activeHost);
    save({ disabledDomains: Array.from(set) });
  };

  api.storage.local.get(DEFAULTS, (stored) => {
    state = Object.assign({}, DEFAULTS, stored || {});
    if (api.tabs && api.tabs.query) {
      api.tabs.query({ active: true, currentWindow: true }, (tabs) => {
        try {
          if (tabs && tabs[0] && tabs[0].url) {
            activeHost = new URL(tabs[0].url).hostname.replace(/^www\./, "").toLowerCase();
          }
        } catch (_) {}
        render();
      });
    } else {
      render();
    }
  });
})();
