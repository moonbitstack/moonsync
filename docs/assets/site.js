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

  /* One visit in twenty swaps the bold exchange mark (B) for the block
     mark (C); the roll is kept in sessionStorage so pages agree. */
  const LOGO_EGG_RATE = 0.05;
  const LOGO_EGG_KEY = "moonsync.logo.egg";
  const LOGO_C_VIEWBOX = "0 0 64 64";
  const LOGO_C_MARK =
    '<path fill="currentColor" stroke="currentColor" d="M4 18L14.5 10.5H20V25.5H14.5Z" stroke-width="2.2" stroke-linejoin="round"/><path fill="none" stroke="var(--add)" d="M28.5 14V22M35.5 14V22" stroke-width="3.4" stroke-linecap="round"/><path fill="currentColor" fill-rule="evenodd" d="M46.5 10.5 H53.5 A4 4 0 0 1 57.5 14.5 V21.5 A4 4 0 0 1 53.5 25.5 H46.5 A4 4 0 0 1 42.5 21.5 V14.5 A4 4 0 0 1 46.5 10.5 Z M48.6 15 H51.4 A1.6 1.6 0 0 1 53 16.6 V19.4 A1.6 1.6 0 0 1 51.4 21 H48.6 A1.6 1.6 0 0 1 47 19.4 V16.6 A1.6 1.6 0 0 1 48.6 15 Z"/><path fill="currentColor" d="M10.5 38.5 H17.5 A4 4 0 0 1 21.5 42.5 V49.5 A4 4 0 0 1 17.5 53.5 H10.5 A4 4 0 0 1 6.5 49.5 V42.5 A4 4 0 0 1 10.5 38.5 Z M12.6 43 H15.4 A1.6 1.6 0 0 1 17 44.6 V47.4 A1.6 1.6 0 0 1 15.4 49 H12.6 A1.6 1.6 0 0 1 11 47.4 V44.6 A1.6 1.6 0 0 1 12.6 43 Z"/><path fill="none" stroke="var(--add)" d="M28.5 42V50M35.5 42V50" stroke-width="3.4" stroke-linecap="round"/><path fill="currentColor" stroke="currentColor" d="M60 46L49.5 38.5H44V53.5H49.5Z" stroke-width="2.2" stroke-linejoin="round"/>';
  const LOGO_C_FAVICON =
    "data:image/svg+xml,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20viewBox='0%200%2064%2064'%3E%3Cpath%20d='M4%2018L14.5%2010.5H20V25.5H14.5Z'%20fill='%23111315'%20stroke='%23111315'%20stroke-width='2.2'%20stroke-linejoin='round'/%3E%3Cpath%20d='M28.5%2014V22M35.5%2014V22'%20stroke='%231a7f37'%20stroke-width='3.4'%20stroke-linecap='round'%20fill='none'/%3E%3Cpath%20d='M46.5%2010.5%20H53.5%20A4%204%200%200%201%2057.5%2014.5%20V21.5%20A4%204%200%200%201%2053.5%2025.5%20H46.5%20A4%204%200%200%201%2042.5%2021.5%20V14.5%20A4%204%200%200%201%2046.5%2010.5%20Z%20M48.6%2015%20H51.4%20A1.6%201.6%200%200%201%2053%2016.6%20V19.4%20A1.6%201.6%200%200%201%2051.4%2021%20H48.6%20A1.6%201.6%200%200%201%2047%2019.4%20V16.6%20A1.6%201.6%200%200%201%2048.6%2015%20Z'%20fill='%23111315'%20fill-rule='evenodd'/%3E%3Cpath%20d='M10.5%2038.5%20H17.5%20A4%204%200%200%201%2021.5%2042.5%20V49.5%20A4%204%200%200%201%2017.5%2053.5%20H10.5%20A4%204%200%200%201%206.5%2049.5%20V42.5%20A4%204%200%200%201%2010.5%2038.5%20Z%20M12.6%2043%20H15.4%20A1.6%201.6%200%200%201%2017%2044.6%20V47.4%20A1.6%201.6%200%200%201%2015.4%2049%20H12.6%20A1.6%201.6%200%200%201%2011%2047.4%20V44.6%20A1.6%201.6%200%200%201%2012.6%2043%20Z'%20fill='%23111315'%20fill-rule='evenodd'/%3E%3Cpath%20d='M28.5%2042V50M35.5%2042V50'%20stroke='%231a7f37'%20stroke-width='3.4'%20stroke-linecap='round'%20fill='none'/%3E%3Cpath%20d='M60%2046L49.5%2038.5H44V53.5H49.5Z'%20fill='%23111315'%20stroke='%23111315'%20stroke-width='2.2'%20stroke-linejoin='round'/%3E%3C/svg%3E";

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

  function applyLogoEgg() {
    let choice = "";
    try {
      choice = sessionStorage.getItem(LOGO_EGG_KEY) || "";
    } catch (_error) {}
    if (choice !== "b" && choice !== "c") {
      choice = Math.random() < LOGO_EGG_RATE ? "c" : "b";
      try {
        sessionStorage.setItem(LOGO_EGG_KEY, choice);
      } catch (_error) {}
    }
    if (choice !== "c") return;
    root.setAttribute("data-logo-egg", "c");
    document.querySelectorAll("svg[data-logo]").forEach(function (mark) {
      mark.setAttribute("viewBox", LOGO_C_VIEWBOX);
      mark.innerHTML = LOGO_C_MARK;
    });
    const icon = document.querySelector('link[rel="icon"]');
    if (icon) icon.setAttribute("href", LOGO_C_FAVICON);
  }

  function init() {
    applyLogoEgg();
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
