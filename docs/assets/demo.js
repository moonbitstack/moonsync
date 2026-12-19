/* Live demos for moonsync. Every number shown in the browser is computed by
   the MoonBit browser package compiled from src/examples/browser/ into
   docs/engine/moonsync.js at build time. This file only renders results. */

(function () {
  "use strict";

  const NS = "http://www.w3.org/2000/svg";
  let enginePromise = null;
  let engine = null;

  function loadEngine() {
    if (!enginePromise) {
      const url = new URL("../engine/moonsync.js", import.meta.url).href;
      enginePromise = import(url).then(function (mod) {
        engine = mod;
        return mod;
      });
    }
    return enginePromise;
  }

  function el(tag, className, text) {
    const node = document.createElement(tag);
    if (className) node.className = className;
    if (text !== undefined && text !== null) node.textContent = String(text);
    return node;
  }

  function clear(node) {
    while (node.firstChild) node.removeChild(node.firstChild);
  }

  function fmtNumber(value) {
    return Number(value).toLocaleString("en-US");
  }

  function fmtHours(ns) {
    const hours = Number(ns) / 3.6e12;
    if (Number.isInteger(hours)) return hours + " h";
    return hours.toFixed(2) + " h";
  }

  function fmtDurationFromNs(ns) {
    const totalMinutes = Math.round(Number(ns) / 6e10);
    const h = Math.floor(totalMinutes / 60);
    const m = totalMinutes % 60;
    return h > 0 ? h + "h " + String(m).padStart(2, "0") + "m" : m + "m";
  }

  function statusBadge(text, kind) {
    return el("span", "badge" + (kind ? " " + kind : ""), text);
  }

  function segValue(group) {
    if (!group) return null;
    const active = group.querySelector('button[aria-pressed="true"]');
    return active ? active.getAttribute("data-value") : null;
  }

  function bindSeg(group) {
    if (!group) return;
    group.querySelectorAll("button").forEach(function (button) {
      button.addEventListener("click", function () {
        group.querySelectorAll("button").forEach(function (other) {
          other.setAttribute("aria-pressed", other === button ? "true" : "false");
        });
        if (typeof group._onChange === "function") group._onChange();
      });
    });
  }

  /* ---------- Home ---------- */

  function renderOverview(engine) {
    const list = document.querySelector("[data-live-list]");
    if (!list) return;
    const state = document.querySelector("[data-live-state]");
    let data;
    try {
      data = JSON.parse(engine.demo_overview());
    } catch (error) {
      if (state) state.textContent = "overview failed";
      return;
    }
    clear(list);
    const rows = [
      ["SimDriver", fmtHours(data.sim_virtual_ns) + " virtual fire", data.sim_fired],
      ["Event", "priority try_wait -> " + data.event_pick, data.event_pick === 1],
      ["Stm", "atomically sum -> " + data.stm_sum, data.stm_sum === 30],
      ["par_reduce_det", "workers 1 = 8 bitwise", data.par_deterministic],
      ["Loom", "CAS litmus " + (data.loom_cas_passed ? "holds" : "breaks"), data.loom_cas_passed],
      ["ShmArena", "loan -> sample -> release " + (data.shm_roundtrip ? "ok" : "failed"), data.shm_roundtrip],
    ];
    rows.forEach(function (row) {
      const li = el("li");
      li.appendChild(el("span", "k", row[0]));
      li.appendChild(el("span", "v", row[1]));
      const mark = el("span", "s" + (row[2] ? "" : " fail"), row[2] ? "ok" : "fail");
      li.appendChild(mark);
      list.appendChild(li);
    });
    if (state) {
      state.textContent = "engine ready";
      state.setAttribute("data-ready", "true");
    }
  }

  /* ---------- Station 01: SimDriver ---------- */

  function initSim() {
    const station = document.querySelector('[data-station="sim"]');
    if (!station) return;
    const view = station.querySelector('[data-view="sim"]');
    const group = station.querySelector("[data-sim-hours]");
    const run = station.querySelector('[data-run="sim"]');
    let value = segValue(group) || "24";

    function render() {
      let data;
      try {
        data = JSON.parse(engine.demo_sim(parseInt(value, 10)));
      } catch (error) {
        clear(view);
        view.appendChild(el("div", "empty-state", "SimDriver demo failed."));
        return;
      }
      clear(view);
      const head = el("div", "view-status");
      head.appendChild(el("span", "", "virtual horizon " + data.hours + " h · compressed axis"));
      const right = el("span");
      const badge = statusBadge(
        data.timers.every(function (t) { return t.fired; }) ? "all timers fired" : "timer pending",
        data.timers.every(function (t) { return t.fired; }) ? "ok" : "bad",
      );
      right.appendChild(badge);
      head.appendChild(right);
      view.appendChild(head);

      const timeline = el("div", "timeline");
      const start = el("span", "tl-start", "t = 0");
      const end = el("span", "tl-end", "t = " + fmtHours(data.final_ns));
      timeline.appendChild(start);
      timeline.appendChild(end);
      data.timers.forEach(function (timer) {
        const raw = data.final_ns > 0 ? Number(timer.due_ns) / Number(data.final_ns) : 0;
        const ratio = Math.pow(Math.max(0, Math.min(1, raw)), 0.35);
        const mark = el("div", "tl-mark" + (ratio > 0.82 ? " end" : ratio < 0.12 ? " start" : ""));
        mark.style.left = (ratio * 100).toFixed(2) + "%";
        const due = el("span", "up", timer.label);
        mark.appendChild(due);
        mark.appendChild(el("span", "down", fmtDurationFromNs(timer.due_ns)));
        timeline.appendChild(mark);
      });
      view.appendChild(timeline);

      const rows = el("ul", "data-rows");
      data.timers.forEach(function (timer) {
        const li = el("li");
        li.appendChild(el("span", "rk", timer.label));
        li.appendChild(
          el("span", "rv", "due at " + fmtDurationFromNs(timer.due_ns) + " · " + fmtNumber(timer.due_ns) + " ns"),
        );
        li.appendChild(el("span", "rs", timer.fired ? "fired" : "pending"));
        rows.appendChild(li);
      });
      const meta = el("li");
      meta.appendChild(el("span", "rk", "driver"));
      meta.appendChild(el("span", "rv", data.steps + " virtual advances, final clock " + fmtNumber(data.final_ns) + " ns"));
      meta.appendChild(el("span", "rs", "SimDriver"));
      rows.appendChild(meta);
      view.appendChild(rows);
    }

    bindSeg(group);
    if (group) {
      group._onChange = function () {
        value = segValue(group) || "24";
        render();
      };
    }
    if (run) run.addEventListener("click", render);
    render();
  }

  /* ---------- Station 02: Event algebra ---------- */

  function initEvent() {
    const station = document.querySelector('[data-station="event"]');
    if (!station) return;
    const view = station.querySelector('[data-view="event"]');
    const leftGroup = station.querySelector("[data-event-left]");
    const rightGroup = station.querySelector("[data-event-right]");
    const opGroup = station.querySelector("[data-event-op]");
    const run = station.querySelector('[data-run="event"]');

    function current() {
      return {
        left: (segValue(leftGroup) || "ready") === "ready",
        right: (segValue(rightGroup) || "ready") === "ready",
        fair: (segValue(opGroup) || "priority") === "fair",
      };
    }

    function render() {
      const state = current();
      let data;
      try {
        data = JSON.parse(engine.demo_event(state.left, state.right, state.fair));
      } catch (error) {
        clear(view);
        view.appendChild(el("div", "empty-state", "Event demo failed."));
        return;
      }
      clear(view);
      const head = el("div", "view-status");
      head.appendChild(el("span", "", "mode " + data.mode));
      head.appendChild(
        data.waiting
          ? statusBadge("waiting", "bad")
          : statusBadge("selected " + data.picked, "ok"),
      );
      view.appendChild(head);

      const lanes = el("div", "lanes");
      [
        ["left", data.left_ready],
        ["right", data.right_ready],
      ].forEach(function (entry) {
        const name = entry[0];
        const ready = entry[1];
        const winner = data.picked === name;
        const nacked = data.nacked.indexOf(name) >= 0;
        const lane = el("div", "lane" + (ready ? " ready" : "") + (winner ? " win" : ""));
        lane.appendChild(el("span", "lane-name", name));
        const rail = el("div", "lane-rail");
        rail.appendChild(el("span", "lane-dot"));
        lane.appendChild(rail);
        const verdict = winner ? "selected" : nacked ? "nacked" : ready ? "ready" : "pending";
        lane.appendChild(el("span", "lane-verdict", verdict));
        lanes.appendChild(lane);
      });
      view.appendChild(lanes);

      const callout = el("p", "callout");
      if (data.waiting) {
        callout.textContent =
          "Neither branch is ready: try_wait() returns None and an async wait() would suspend until one branch fires.";
      } else if (data.fair) {
        callout.textContent =
          "Fair choice (^) permutes both branches before polling; " + data.picked + " won this round and the loser received nack.";
      } else {
        callout.textContent =
          "Left-biased choice (|) polls branches in order; " + data.picked + " won and every unselected branch fired its with_nack callback.";
      }
      view.appendChild(callout);
    }

    [leftGroup, rightGroup, opGroup].forEach(bindSeg);
    [leftGroup, rightGroup, opGroup].forEach(function (group) {
      if (group) group._onChange = render;
    });
    if (run) run.addEventListener("click", render);
    render();
  }

  /* ---------- Station 03: STM ---------- */

  function initStm() {
    const station = document.querySelector('[data-station="stm"]');
    if (!station) return;
    const view = station.querySelector('[data-view="stm"]');
    const inputA = station.querySelector("[data-stm-a]");
    const inputB = station.querySelector("[data-stm-b]");
    const inputD = station.querySelector("[data-stm-d]");
    const run = station.querySelector('[data-run="stm"]');

    function readInt(input, fallback) {
      const parsed = parseInt(input && input.value, 10);
      return Number.isFinite(parsed) ? parsed : fallback;
    }

    function render() {
      const a = readInt(inputA, 100);
      const b = readInt(inputB, 50);
      const d = readInt(inputD, 20);
      let data;
      try {
        data = JSON.parse(engine.demo_stm(a, b, d));
      } catch (error) {
        clear(view);
        view.appendChild(el("div", "empty-state", "STM demo failed."));
        return;
      }
      clear(view);
      if (!data.ok) {
        view.appendChild(el("div", "empty-state", "STM error: " + data.error));
        return;
      }
      const head = el("div", "view-status");
      head.appendChild(el("span", "", "atomically { or_else(write a; retry(), write b) }"));
      head.appendChild(
        statusBadge(data.left_rolled_back ? "committed b only" : "unexpected write", data.left_rolled_back ? "ok" : "bad"),
      );
      view.appendChild(head);

      const ledger = el("div", "ledger");
      [
        ["a", data.a_before, data.a_after, data.a_version, "write discarded"],
        ["b", data.b_before, data.b_after, data.b_version, "committed"],
      ].forEach(function (row) {
        const changed = Number(row[4]) !== 0;
        const line = el("div", "ledger-row " + (changed ? "changed" : "unchanged"));
        line.appendChild(el("span", "vname", row[0]));
        line.appendChild(el("span", "vnum before", row[1]));
        line.appendChild(el("span", "arrow", "->"));
        line.appendChild(el("span", "vnum after", row[2]));
        line.appendChild(el("span", "vdelta", row[4] + " · v" + row[3]));
        ledger.appendChild(line);
      });
      view.appendChild(ledger);

      const rows = el("ul", "data-rows");
      const sum = el("li");
      sum.appendChild(el("span", "rk", "sum_after"));
      sum.appendChild(el("span", "rv", data.sum_after + " (before " + (Number(data.a_before) + Number(data.b_before)) + ")"));
      sum.appendChild(el("span", "rs", data.sum_after === Number(data.a_before) + Number(data.b_before) ? "conserved" : "changed"));
      rows.appendChild(sum);
      view.appendChild(rows);

      const callout = el("p", "callout");
      callout.appendChild(el("b", "", "or_else "));
      callout.appendChild(
        document.createTextNode(
          "runs the left branch first. It writes a and calls retry(), so its staged write is rolled back; the right branch then decrements b by " +
            d +
            ". Final a = " +
            data.a_after +
            ", b = " +
            data.b_after +
            ".",
        ),
      );
      view.appendChild(callout);
    }

    [inputA, inputB, inputD].forEach(function (input) {
      if (!input) return;
      input.addEventListener("change", render);
      input.addEventListener("keydown", function (event) {
        if (event.key === "Enter") render();
      });
    });
    if (run) run.addEventListener("click", render);
    render();
  }

  /* ---------- Station 04: Schedule ---------- */

  function initSchedule() {
    const station = document.querySelector('[data-station="schedule"]');
    if (!station) return;
    const view = station.querySelector('[data-view="schedule"]');
    const attemptsGroup = station.querySelector("[data-sched-attempts]");
    const baseGroup = station.querySelector("[data-sched-base]");
    const run = station.querySelector('[data-run="schedule"]');

    function render() {
      const attempts = parseInt(segValue(attemptsGroup) || "6", 10);
      const base = parseInt(segValue(baseGroup) || "100", 10);
      let data;
      try {
        data = JSON.parse(engine.demo_schedule(attempts, base));
      } catch (error) {
        clear(view);
        view.appendChild(el("div", "empty-state", "Schedule demo failed."));
        return;
      }
      clear(view);
      const head = el("div", "view-status");
      head.appendChild(el("span", "", "exponential base " + data.base_ms + " ms, factor 2, cap 60 s"));
      head.appendChild(statusBadge("virtual total " + fmtNumber(data.total_ms) + " ms", "ok"));
      view.appendChild(head);

      const maxDelay = data.steps.reduce(function (m, s) {
        return Math.max(m, Number(s.delay_ms));
      }, 1);
      const bars = el("div", "bars");
      data.steps.forEach(function (step) {
        const bar = el("div", "bar");
        bar.appendChild(el("span", "bar-val", step.delay_ms + " ms"));
        const fill = el("div", "bar-fill");
        fill.style.height = Math.max(2, (Number(step.delay_ms) / maxDelay) * 78) + "px";
        bar.appendChild(fill);
        bar.appendChild(el("span", "bar-label", "#" + step.step));
        bars.appendChild(bar);
      });
      view.appendChild(bars);

      const rows = el("ul", "data-rows");
      data.steps.forEach(function (step) {
        const li = el("li");
        li.appendChild(el("span", "rk", "step " + step.step));
        li.appendChild(el("span", "rv", "wait " + step.delay_ms + " ms -> t = " + step.at_ms + " ms"));
        li.appendChild(el("span", "rs", step.cont ? "cont" : "stop"));
        rows.appendChild(li);
      });
      view.appendChild(rows);
    }

    [attemptsGroup, baseGroup].forEach(bindSeg);
    [attemptsGroup, baseGroup].forEach(function (group) {
      if (group) group._onChange = render;
    });
    if (run) run.addEventListener("click", render);
    render();
  }

  /* ---------- Station 05: Loom ---------- */

  function initLoom() {
    const station = document.querySelector('[data-station="loom"]');
    if (!station) return;
    const view = station.querySelector('[data-view="loom"]');
    const tsoGroup = station.querySelector("[data-loom-tso]");
    const fenceGroup = station.querySelector("[data-loom-fence]");
    const run = station.querySelector('[data-run="loom"]');

    function render() {
      const tso = (segValue(tsoGroup) || "1") === "1";
      const fence = (segValue(fenceGroup) || "off") === "on";
      let data;
      try {
        data = JSON.parse(engine.demo_loom(fence, tso));
      } catch (error) {
        clear(view);
        view.appendChild(el("div", "empty-state", "Loom demo failed."));
        return;
      }
      clear(view);
      const head = el("div", "view-status");
      head.appendChild(
        el("span", "", (data.tso ? "TSO store buffer" : "sequential consistency") + " · fence " + (data.fence ? "on" : "off")),
      );
      head.appendChild(
        data.passed
          ? statusBadge("property holds", "ok")
          : statusBadge("counterexample", "bad"),
      );
      view.appendChild(head);

      const rows = el("ul", "data-rows");
      const explored = el("li");
      explored.appendChild(el("span", "rk", "schedules"));
      explored.appendChild(el("span", "rv", fmtNumber(data.explored) + " explored, " + fmtNumber(data.pruned) + " pruned by DPOR"));
      explored.appendChild(el("span", "rs", data.passed ? "passed" : "failed"));
      rows.appendChild(explored);
      view.appendChild(rows);

      if (data.counterexample.length > 0) {
        const trace = el("ol", "trace");
        data.counterexample.forEach(function (step) {
          const li = el("li");
          li.appendChild(el("span", "tid", "T" + step.tid));
          li.appendChild(el("span", "pc", "pc " + step.pc));
          li.appendChild(el("span", "op", step.op));
          trace.appendChild(li);
        });
        view.appendChild(trace);
        view.appendChild(
          el("p", "callout", "Minimal interleaving that violates the Dekker property: both loads read 0."),
        );
      } else {
        view.appendChild(
          el("p", "callout", "Every explored interleaving preserves the property within the schedule budget."),
        );
      }
    }

    [tsoGroup, fenceGroup].forEach(bindSeg);
    [tsoGroup, fenceGroup].forEach(function (group) {
      if (group) group._onChange = render;
    });
    if (run) run.addEventListener("click", render);
    render();
  }

  /* ---------- Boot ---------- */

  function markFail(message) {
    document.querySelectorAll("[data-live-state]").forEach(function (state) {
      state.textContent = message;
      state.setAttribute("data-ready", "false");
    });
    document.querySelectorAll("[data-view]").forEach(function (view) {
      if (view.getAttribute("data-booted") === "true") return;
      clear(view);
      view.appendChild(el("div", "empty-state", message));
    });
  }

  function boot() {
    const needsEngine =
      document.querySelector("[data-live-list]") ||
      document.querySelector("[data-station]");
    if (!needsEngine) return;

    loadEngine()
      .then(function (mod) {
        renderOverview(mod);
        initSim();
        initEvent();
        initStm();
        initSchedule();
        initLoom();
      })
      .catch(function () {
        markFail(
          "Compiled engine not loaded. Build src/examples/browser to docs/engine/moonsync.js (see Docs workflow).",
        );
      });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", boot);
  } else {
    boot();
  }
})();
