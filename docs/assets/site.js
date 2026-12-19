/* Interaction shell for the moonsync site: theme + timezone, copy buttons,
   selection guards and the API filter. Live demos live in demo.js. */

(function () {
  "use strict";

  const root = document.documentElement;
  const THEME_KEY = "moonsync.theme";
  const TZ_KEY = "moonsync.tz";
  const MODES = ["system", "light", "dark", "scheduled"];
  const LABELS = {
    system: "System",
    light: "Light",
    dark: "Dark",
    scheduled: "Scheduled",
  };

  function store(key, value) {
    try {
      sessionStorage.setItem(key, value);
    } catch (_error) {
      /* storage can be unavailable in private contexts */
    }
  }

  function read(key) {
    try {
      return sessionStorage.getItem(key);
    } catch (_error) {
      return null;
    }
  }

  function browserZone() {
    try {
      return Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
    } catch (_error) {
      return "UTC";
    }
  }

  function validZone(zone) {
    if (!zone) return false;
    try {
      new Intl.DateTimeFormat("en-US", { timeZone: zone });
      return true;
    } catch (_error) {
      return false;
    }
  }

  function zoneHour(zone) {
    try {
      return parseInt(
        new Intl.DateTimeFormat("en-GB", {
          timeZone: zone,
          hour: "2-digit",
          hourCycle: "h23",
        }).format(new Date()),
        10,
      );
    } catch (_error) {
      return new Date().getHours();
    }
  }

  function currentMode() {
    const saved = read(THEME_KEY);
    return MODES.indexOf(saved) >= 0 ? saved : "system";
  }

  function currentZone() {
    const saved = read(TZ_KEY);
    return validZone(saved) ? saved : browserZone();
  }

  function effectiveTheme(mode, zone) {
    if (mode === "light" || mode === "dark") return mode;
    if (mode === "scheduled") {
      const hour = zoneHour(zone);
      return hour >= 7 && hour < 19 ? "light" : "dark";
    }
    return matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
  }

  function paintTheme() {
    const mode = currentMode();
    const zone = currentZone();
    const theme = effectiveTheme(mode, zone);
    root.setAttribute("data-theme", theme);
    root.setAttribute("data-mode", mode);
    root.style.colorScheme = theme;

    document.querySelectorAll("[data-theme-option]").forEach(function (button) {
      const active = button.getAttribute("data-theme-option") === mode;
      button.setAttribute("aria-pressed", active ? "true" : "false");
    });

    const label = document.querySelector("[data-theme-label]");
    if (label) label.textContent = LABELS[mode];

    const clock = document.querySelector("[data-theme-clock]");
    if (clock) {
      try {
        const text = new Intl.DateTimeFormat("en-GB", {
          timeZone: zone,
          hour: "2-digit",
          minute: "2-digit",
          hourCycle: "h23",
          weekday: "short",
        }).format(new Date());
        clock.textContent = zone + " · " + text + " · " + theme;
      } catch (_error) {
        clock.textContent = zone + " · " + theme;
      }
    }

    const tzInput = document.querySelector("[data-tz-input]");
    if (tzInput && document.activeElement !== tzInput) tzInput.value = zone;

    const meta = document.querySelector('meta[name="theme-color"]');
    if (meta) meta.setAttribute("content", theme === "dark" ? "#0c0d0e" : "#fcfcfb");
  }

  function bindTheme() {
    paintTheme();

    const trigger = document.querySelector("[data-theme-switch]");
    const panel = document.querySelector("[data-theme-panel]");
    if (trigger && panel) {
      trigger.addEventListener("click", function (event) {
        event.stopPropagation();
        const open = panel.hidden;
        panel.hidden = !open;
        trigger.setAttribute("aria-expanded", open ? "true" : "false");
        if (open) paintTheme();
      });

      panel.addEventListener("click", function (event) {
        event.stopPropagation();
      });

      document.addEventListener("click", function () {
        if (!panel.hidden) {
          panel.hidden = true;
          trigger.setAttribute("aria-expanded", "false");
        }
      });

      document.addEventListener("keydown", function (event) {
        if (event.key === "Escape" && !panel.hidden) {
          panel.hidden = true;
          trigger.setAttribute("aria-expanded", "false");
          trigger.focus();
        }
      });
    }

    document.querySelectorAll("[data-theme-option]").forEach(function (button) {
      button.addEventListener("click", function () {
        const mode = button.getAttribute("data-theme-option");
        if (MODES.indexOf(mode) < 0) return;
        store(THEME_KEY, mode);
        paintTheme();
      });
    });

    const form = document.querySelector("[data-tz-form]");
    const input = document.querySelector("[data-tz-input]");
    const status = document.querySelector("[data-tz-status]");

    function commitZone(value) {
      const zone = String(value || "").trim();
      if (!validZone(zone)) {
        if (status) status.textContent = "Unknown IANA zone: " + zone;
        return;
      }
      store(TZ_KEY, zone);
      if (status) status.textContent = "Scheduled daylight uses " + zone;
      paintTheme();
    }

    if (form && input) {
      form.addEventListener("submit", function (event) {
        event.preventDefault();
        commitZone(input.value);
      });
    }

    document.querySelectorAll("[data-tz-preset]").forEach(function (button) {
      button.addEventListener("click", function () {
        const zone = button.getAttribute("data-tz-preset");
        if (input) input.value = zone;
        commitZone(zone);
      });
    });

    const media = matchMedia("(prefers-color-scheme: dark)");
    if (media.addEventListener) {
      media.addEventListener("change", paintTheme);
    }

    setInterval(paintTheme, 30000);
    paintTheme();
  }

  function bindCopy() {
    document.querySelectorAll("[data-copy]").forEach(function (button) {
      button.addEventListener("click", function () {
        const box = button.closest(".code");
        const pre = box ? box.querySelector("pre") : null;
        if (!pre) return;
        const text = pre.textContent || "";
        const done = function () {
          const old = button.textContent;
          button.textContent = "Copied";
          setTimeout(function () {
            button.textContent = old;
          }, 1400);
        };
        if (navigator.clipboard && navigator.clipboard.writeText) {
          navigator.clipboard.writeText(text).then(done, fallback);
        } else {
          fallback();
        }
        function fallback() {
          const area = document.createElement("textarea");
          area.value = text;
          area.setAttribute("readonly", "");
          area.style.position = "fixed";
          area.style.opacity = "0";
          document.body.appendChild(area);
          area.select();
          try {
            document.execCommand("copy");
            done();
          } catch (_error) {
            /* leave the label unchanged when copying is blocked */
          }
          document.body.removeChild(area);
        }
      });
    });
  }

  function bindSelectionGuard() {
    document.addEventListener("dragstart", function (event) {
      event.preventDefault();
    });

    document.addEventListener("keydown", function (event) {
      const isAll =
        (event.ctrlKey || event.metaKey) &&
        !event.altKey &&
        String(event.key).toLowerCase() === "a";
      if (!isAll) return;
      const target = event.target;
      if (
        target &&
        (target.tagName === "INPUT" ||
          target.tagName === "TEXTAREA" ||
          target.isContentEditable)
      ) {
        return;
      }
      event.preventDefault();
      const selection = window.getSelection();
      if (!selection) return;
      const node = selection.anchorNode;
      const element = node
        ? node.nodeType === 1
          ? node
          : node.parentElement
        : target;
      const pre = element && element.closest ? element.closest("pre") : null;
      selection.removeAllRanges();
      if (pre) {
        const range = document.createRange();
        range.selectNodeContents(pre);
        selection.addRange(range);
      }
    });
  }

  function bindApiFilter() {
    const input = document.querySelector("[data-api-filter]");
    if (!input) return;
    const entries = Array.prototype.slice.call(
      document.querySelectorAll(".api-entry"),
    );
    const count = document.querySelector("[data-api-count]");
    const empty = document.querySelector("[data-api-empty]");
    const total = entries.length;

    function apply() {
      const query = input.value.trim().toLowerCase();
      let shown = 0;
      entries.forEach(function (entry) {
        const matches =
          !query || entry.textContent.toLowerCase().indexOf(query) >= 0;
        entry.hidden = !matches;
        if (matches) shown += 1;
      });
      document.querySelectorAll(".api-package").forEach(function (section) {
        const visible = section.querySelector(".api-entry:not([hidden])");
        section.hidden = !visible;
      });
      if (count) count.textContent = shown + " of " + total + " entries";
      if (empty) empty.hidden = shown !== 0;
    }

    input.addEventListener("input", apply);
    apply();
  }

  function init() {
    bindTheme();
    bindCopy();
    bindSelectionGuard();
    bindApiFilter();
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();
