#!/usr/bin/env python3
"""Generate docs/api.html from pkg.generated.mbti files and /// comments.

Also fills version, package and entry-count markers in the hand-written pages so
no drifting numbers are typed by hand. Run from the repository root:

    python3 scripts/gen_api.py
"""

from __future__ import annotations

import html
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "src"
DOCS = ROOT / "docs"
MOD = (ROOT / "moon.mod").read_text(encoding="utf-8")
VERSION = re.search(r'^version\s*=\s*"([^"]+)"', MOD, re.M).group(1)
MOD_NAME = re.search(r'^name\s*=\s*"([^"]+)"', MOD, re.M).group(1)

PACKAGES = [
    ("moonsync", "", "Narrow-waist facade: Scope, Task, first-class Event algebra, CancelToken, Local, Transfer, Clock and Executor contracts."),
    ("atomic", "atomic", "Cache-padded atomics, 128-bit tagged pointers, fences and a portable Futex with multi-word waits."),
    ("rt", "rt", "Instance-local runtime: slab scheduler with run-next handoff, timer wheel, SimDriver, FrameDriver, ProactorDriver and wait-graph diagnostics."),
    ("stream", "stream", "Cold backpressure Stream pipelines with Transducer fusion, bounded async mapping, throttle, debounce, batching and retry."),
    ("fiber", "fiber", "Frame scheduler, signals, stackless CoroFiber and stackful fibers with symmetric transfer hooks."),
    ("chan", "chan", "SPSC and MPMC channels, rendezvous and byte-bounded rings, oneshot, broadcast, watch and BytePipe."),
    ("lock", "lock", "Mutex, RwLock, WaitPolicy, Semaphore, Barrier, Drain, Latch, WaitGroup, OnceCell, LazyLock, read-mostly cells, FlightGroup, BatchGather and TL2 Stm."),
    ("conc", "conc", "Epoch and hazard-pointer reclamation under a Treiber stack, Chase-Lev deque, sharded concurrent map and adaptive radix tree."),
    ("shm", "shm", "Shared-memory arena with loan, publish and sample semantics, ring, blackboard, OS region handles and automatic IPC transport negotiation."),
    ("isolate", "isolate", "IsolateBackend implementations, typed ActorRef mailboxes and OTP-style supervision policies."),
    ("par", "par", "Data-parallel Spliterator, par_for/map/reduce/scan/sort/transduce, deterministic reduction, task graph and tiered pools."),
    ("loom", "loom", "DPOR interleaving explorer with TSO store buffers, linearizability checker and trace reports."),
    ("laws", "laws", "Executable conservation and metamorphic laws over channels, events, shared memory, drivers and deterministic reduction."),
    ("laws/proof", "laws/proof", "Deductive proof obligations for capacity bounds, ownership, monotonic time and slot conservation."),
    ("cmd/syncgen", "cmd/syncgen", "Build-time generator and checker for #sync.actor and #sync.pod_msg annotations."),
    ("compat", "compat", "Optional bridge to moonbitlang/async queues and clocks."),
]

SECTION_LABELS = {
    "Values": "Values",
    "Errors": "Errors",
    "Types and methods": "Types and methods",
    "Type aliases": "Type aliases",
    "Traits": "Traits",
}

FN_RE = re.compile(
    r"^pub(?:\([^)]*\))?\s+(?:async\s+)?fn(?:\[[^\]]*\])?\s+([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?)"
)
TYPE_RE = re.compile(
    r"^(?:pub(?:\([^)]*\))?\s+)?(struct|enum|suberror|trait|type)\s+([A-Za-z_]\w*)"
)
IMPL_RE = re.compile(r"^pub\s+impl\b(.*)$")
DECL_RE = re.compile(
    r"^\s*(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?(?:"
    r"fn(?:\[[^\]]*\])?\s+([A-Za-z_]\w*(?:::[A-Za-z_]\w*)?)|"
    r"(?:struct|enum|suberror|trait|let)\s+([A-Za-z_]\w*)|"
    r"impl\b.*\bfor\s+([A-Za-z_]\w+))"
)


def source_files(folder: str) -> list[Path]:
    base = SRC / folder if folder else SRC
    out = []
    for path in sorted(base.glob("*.mbt")):
        if path.name.endswith(("_test.mbt", "_wbtest.mbt")):
            continue
        if path.name.startswith("."):
            continue
        out.append(path)
    return out


def collect_docs(folder: str) -> dict[str, str]:
    docs: dict[str, str] = {}
    for path in source_files(folder):
        pending: list[str] = []
        for raw in path.read_text(encoding="utf-8").splitlines():
            stripped = raw.strip()
            if stripped == "///|":
                pending = []
                continue
            if stripped.startswith("///"):
                text = stripped[3:].strip()
                if text and not text.startswith("```"):
                    pending.append(text)
                continue
            if not stripped or stripped.startswith("#"):
                continue
            m = DECL_RE.match(raw)
            if m:
                key = m.group(1) or m.group(2) or m.group(3)
                if pending and key not in docs:
                    docs[key] = " ".join(pending)
                pending = []
                continue
    return docs


def classify(sig_line: str) -> tuple[str, str]:
    line = sig_line.strip()
    m = FN_RE.match(line)
    if m:
        name = m.group(1)
        return ("method" if "::" in name else "function"), name
    m = TYPE_RE.match(line)
    if m:
        return m.group(1), m.group(2)
    m = IMPL_RE.match(line)
    if m:
        return "implementation", m.group(1).strip()
    if line.startswith("pub using"):
        return "re-export", line[len("pub using"):].strip()
    if line.startswith("pub let"):
        return "let", line.split(None, 2)[1].rstrip(":")
    return "entry", line


def parse_mbti(folder: str) -> list[dict]:
    path = (SRC / folder / "pkg.generated.mbti") if folder else (SRC / "pkg.generated.mbti")
    lines = path.read_text(encoding="utf-8").splitlines()
    entries: list[dict] = []
    section = "Values"
    attrs: list[str] = []
    i = 0
    while i < len(lines):
        line = lines[i].strip()
        if line.startswith("// ") and line[3:].strip() in SECTION_LABELS:
            section = line[3:].strip()
            attrs = []
            i += 1
            continue
        if line.startswith("//"):
            i += 1
            continue
        if line.startswith("#"):
            if not line.startswith("#derive"):
                attrs.append(line)
            i += 1
            continue
        if not line or not (line.startswith("pub") or line.startswith("type ") or line.startswith("struct ")):
            attrs = []
            i += 1
            continue
        sig_lines = list(attrs)
        attrs = []
        if line.endswith("{"):
            sig_lines.append(line)
            i += 1
            while i < len(lines):
                inner = lines[i].rstrip()
                sig_lines.append(inner)
                i += 1
                if inner.strip() == "}":
                    break
        else:
            sig_lines.append(line)
            i += 1
        first = next((s for s in sig_lines if s.startswith("pub") or s.startswith("type ") or s.startswith("struct ")), line)
        kind, name = classify(first)
        entries.append({
            "section": section,
            "kind": kind,
            "name": name,
            "sig": "\n".join(sig_lines),
            "lookup": name,
        })
    return entries


def doc_html(text: str) -> str:
    escaped = html.escape(text, quote=False)
    escaped = re.sub(r"`([^`]+)`", r"<code>\1</code>", escaped)
    return escaped


def slugify(value: str) -> str:
    return re.sub(r"[^a-z0-9]+", "-", value.lower()).strip("-")


def resolve_doc(entry: dict, docs: dict[str, str], global_docs: dict[str, str]) -> str:
    for key in (entry["lookup"], entry["name"]):
        if docs.get(key):
            return docs[key]
    short = entry["name"].rsplit("::", 1)[-1]
    if global_docs.get(short):
        return global_docs[short]
    if entry["kind"] == "implementation":
        target = entry["name"]
        return f"Trait implementation declared in this package for `{html.escape(target)}`."
    if entry["kind"] == "let":
        return "Public preset or constant."
    return ""


def render_package(name: str, folder: str, desc: str, entries: list[dict], docs: dict[str, str], global_docs: dict[str, str]) -> tuple[str, str]:
    slug = "pkg-" + slugify(name.replace("/", "-"))
    parts: list[str] = []
    parts.append(f'<section class="api-package" id="{slug}" data-pkg="{html.escape(name)}">')
    parts.append('  <div class="api-package-head">')
    parts.append(f'    <h2>{html.escape(name)}</h2>')
    parts.append(f'    <span class="pkg-path">{html.escape(MOD_NAME + (("/" + folder) if folder else ""))}</span>')
    parts.append("  </div>")
    parts.append(f'  <p class="api-package-desc">{html.escape(desc)}</p>')
    current = None
    ordinal = 0
    for entry in entries:
        if entry["kind"] == "entry":
            continue
        ordinal += 1
        if entry["section"] != current:
            if current is not None:
                parts.append("  </div>")
            current = entry["section"]
            parts.append(f'  <div class="api-kind-group" data-kind="{html.escape(current)}">')
            parts.append(f'    <h3 class="api-kinds">{html.escape(SECTION_LABELS.get(current, current))}</h3>')
        doc = resolve_doc(entry, docs, global_docs)
        entry_id = f"api-{slugify(name.replace('/', '-'))}-{ordinal}"
        parts.append(f'    <article class="api-entry" id="{entry_id}" data-entry-kind="{html.escape(entry["kind"])}">')
        parts.append('      <div class="api-entry-head">')
        parts.append(f'        <span class="api-entry-kind">{html.escape(entry["kind"])}</span>')
        parts.append(f'        <span class="api-entry-name">{html.escape(entry["name"])}</span>')
        parts.append("      </div>")
        parts.append(f'      <pre class="api-sig" data-nocheck>{html.escape(entry["sig"], quote=False)}</pre>')
        if doc:
            parts.append(f'      <p class="api-doc">{doc_html(doc)}</p>')
        else:
            parts.append('      <p class="api-doc">Exported member of this package; see the signature above.</p>')
        parts.append("    </article>")
    if current is not None:
        parts.append("  </div>")
    parts.append("</section>")
    nav = f'<li><a href="#{slug}"><span>{html.escape(name)}</span><span>{ordinal}</span></a></li>'
    return "\n".join(parts), nav


def fill_markers(page_name: str, values: dict[str, str]) -> None:
    path = DOCS / page_name
    if not path.exists():
        return
    text = path.read_text(encoding="utf-8")
    for key, value in values.items():
        pattern = re.compile(
            r"<!--\s*" + re.escape(key) + r"\s*-->.*?<!--\s*/\s*" + re.escape(key) + r"\s*-->",
            re.S,
        )
        text = pattern.sub(f"<!-- {key} -->{value}<!-- /{key} -->", text)
    path.write_text(text, encoding="utf-8", newline="\n")


ICON = "data:image/svg+xml,%3Csvg%20xmlns='http://www.w3.org/2000/svg'%20viewBox='0%200%2072%2072'%3E%3Cg%20transform='translate(0%2016)'%3E%3Cpath%20d='M11%2010.5H29'%20stroke='%23111315'%20stroke-width='7.2'%20stroke-linecap='round'%20fill='none'/%3E%3Cpath%20d='M27.5%203.1L49%2010.5L27.5%2017.9Z'%20fill='%23111315'%20stroke='%23111315'%20stroke-width='2.2'%20stroke-linejoin='round'/%3E%3Cpath%20d='M56.5%2010.5H60.5'%20stroke='%231a7f37'%20stroke-width='6.4'%20stroke-linecap='round'%20fill='none'/%3E%3Cpath%20d='M11.5%2029.5H15.5'%20stroke='%231a7f37'%20stroke-width='6.4'%20stroke-linecap='round'%20fill='none'/%3E%3Cpath%20d='M44.5%2022.1L23%2029.5L44.5%2036.9Z'%20fill='%23111315'%20stroke='%23111315'%20stroke-width='2.2'%20stroke-linejoin='round'/%3E%3Cpath%20d='M61%2029.5H43'%20stroke='%23111315'%20stroke-width='7.2'%20stroke-linecap='round'%20fill='none'/%3E%3C/g%3E%3C/svg%3E"

LOGO = '<svg data-logo viewBox="0 0 72 40" aria-hidden="true"><path d="M11 10.5H29" fill="none" stroke="currentColor" stroke-width="7.2" stroke-linecap="round"/><path d="M27.5 3.1L49 10.5L27.5 17.9Z" fill="currentColor" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round"/><path d="M56.5 10.5H60.5" fill="none" stroke="var(--add)" stroke-width="6.4" stroke-linecap="round"/><path d="M11.5 29.5H15.5" fill="none" stroke="var(--add)" stroke-width="6.4" stroke-linecap="round"/><path d="M44.5 22.1L23 29.5L44.5 36.9Z" fill="currentColor" stroke="currentColor" stroke-width="2.2" stroke-linejoin="round"/><path d="M61 29.5H43" fill="none" stroke="currentColor" stroke-width="7.2" stroke-linecap="round"/></svg>'

GITHUB = '<svg viewBox="0 0 16 16" width="15" height="15" aria-hidden="true" fill="currentColor"><path d="M8 0C3.58 0 0 3.58 0 8c0 3.54 2.29 6.53 5.47 7.59.4.07.55-.17.55-.38 0-.19-.01-.82-.01-1.49-2.01.37-2.53-.49-2.69-.94-.09-.23-.48-.94-.82-1.13-.28-.15-.68-.52-.01-.53.63-.01 1.08.58 1.23.82.72 1.21 1.87.87 2.33.66.07-.52.28-.87.51-1.07-1.78-.2-3.64-.89-3.64-3.95 0-.87.31-1.59.82-2.15-.08-.2-.36-1.02.08-2.12 0 0 .67-.21 2.2.82.64-.18 1.32-.27 2-.27.68 0 1.36.09 2 .27 1.53-1.04 2.2-.82 2.2-.82.44 1.1.16 1.92.08 2.12.51.56.82 1.27.82 2.15 0 3.07-1.87 3.75-3.65 3.95.29.25.54.73.54 1.48 0 1.07-.01 1.93-.01 2.2 0 .21.15.46.55.38A8.01 8.01 0 0 0 16 8c0-4.42-3.58-8-8-8z"/></svg>'


def build_page(total_packages: int, total_entries: int, nav_items: list[str], sections: list[str]) -> str:
    nav = "\n".join(nav_items)
    body = "\n".join(sections)
    return f'''<!doctype html>
<html lang="en" data-theme="light" data-mode="system">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <title>API reference — moonsync</title>
  <meta name="description" content="Complete generated API reference for moonsync: every public package, type, function, method, error, trait and trait implementation.">
  <meta name="theme-color" content="#fcfcfb">
  <link rel="icon" type="image/svg+xml" href="{ICON}">
  <link rel="preconnect" href="https://fonts.googleapis.com">
  <link rel="preconnect" href="https://fonts.gstatic.com" crossorigin>
  <link href="https://fonts.googleapis.com/css2?family=Inter+Tight:ital,wght@0,400;0,500;0,600;1,400&family=JetBrains+Mono:wght@400;500;600&display=swap" rel="stylesheet">
  <link rel="stylesheet" href="assets/site.css">
  <script>
    (function () {{
      try {{
        var m = sessionStorage.getItem("moonsync.theme") || "system";
        var z = sessionStorage.getItem("moonsync.tz") || Intl.DateTimeFormat().resolvedOptions().timeZone || "UTC";
        var h = 12;
        try {{ h = parseInt(new Intl.DateTimeFormat("en-GB", {{ timeZone: z, hour: "2-digit", hourCycle: "h23" }}).format(new Date()), 10); }} catch (e) {{}}
        var t = m === "light" || m === "dark" ? m : m === "scheduled" ? (h >= 7 && h < 19 ? "light" : "dark") : (matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light");
        document.documentElement.setAttribute("data-theme", t);
        document.documentElement.style.colorScheme = t;
      }} catch (e) {{}}
    }})();
  </script>
  <script src="assets/site.js" defer></script>
</head>
<body>
  <a class="skip-link" href="#main">Skip to content</a>
  <header class="top">
    <div class="top-inner">
      <a class="brand" href="index.html" aria-label="moonsync home">
        {LOGO}
        <span>moonsync</span>
        <span class="brand-sub">v{VERSION}</span>
      </a>
      <nav class="nav" aria-label="Primary">
        <a href="index.html">Home</a>
        <a href="guide.html">Guide</a>
        <a href="api.html" aria-current="page">API</a>
        <a href="playback.html">Playback</a>
      </nav>
      <div class="top-tools">
        <button class="icon-btn" type="button" data-theme-switch aria-expanded="false" aria-controls="theme-panel" title="Theme and daylight timezone">
          <span data-theme-label>System</span>
          <svg width="9" height="9" viewBox="0 0 10 10" aria-hidden="true"><path d="M1 3l4 4 4-4" fill="none" stroke="currentColor" stroke-width="1.3"/></svg>
        </button>
        <a class="icon-btn" href="https://github.com/moonbitstack/moonsync" target="_blank" rel="noopener" aria-label="moonsync on GitHub">{GITHUB}</a>
      </div>
    </div>
    <div class="theme-panel" id="theme-panel" data-theme-panel hidden>
      <h2>Theme &amp; daylight</h2>
      <p>Follow the system, pin a surface, or switch with local daylight hours in an IANA timezone.</p>
      <span class="theme-label">Appearance</span>
      <div class="theme-grid" role="group" aria-label="Theme">
        <button type="button" data-theme-option="system" aria-pressed="true">System</button>
        <button type="button" data-theme-option="light" aria-pressed="false">Light</button>
        <button type="button" data-theme-option="dark" aria-pressed="false">Dark</button>
        <button type="button" data-theme-option="scheduled" aria-pressed="false">Scheduled</button>
      </div>
      <label class="theme-label" for="tz-input">Daylight timezone</label>
      <form class="tz-form" data-tz-form>
        <input id="tz-input" data-tz-input type="text" value="UTC" spellcheck="false" autocomplete="off" placeholder="Europe/London">
        <button type="submit">Set</button>
      </form>
      <div class="tz-presets">
        <button type="button" data-tz-preset="UTC">UTC</button>
        <button type="button" data-tz-preset="Europe/London">Europe/London</button>
        <button type="button" data-tz-preset="America/New_York">America/New_York</button>
        <button type="button" data-tz-preset="Asia/Shanghai">Asia/Shanghai</button>
        <button type="button" data-tz-preset="Asia/Tokyo">Asia/Tokyo</button>
      </div>
      <p class="tz-status" data-tz-status aria-live="polite"></p>
      <p class="theme-clock" data-theme-clock></p>
    </div>
  </header>

  <main id="main">
    <section class="page-head">
      <div class="wrap">
        <div class="eyebrow">Reference · generated from compiled interfaces</div>
        <h1>Every public signature.</h1>
        <p>Generated from each package's <code>pkg.generated.mbti</code> and its <code>///</code> doc comments. Signatures are copied verbatim; comments are attached where the source declares them.</p>
        <div class="page-meta">
          <span><b>version</b> v{VERSION}</span>
          <span><b>packages</b> {total_packages}</span>
          <span><b>entries</b> {total_entries}</span>
          <span><b>targets</b> wasm &middot; wasm-gc &middot; js &middot; native</span>
        </div>
      </div>
    </section>

    <div class="wrap api-shell">
      <aside class="api-side" aria-label="API packages and filter">
        <label class="side-title" for="api-filter">Filter</label>
        <input class="api-search" id="api-filter" type="search" data-api-filter placeholder="Filter entries" spellcheck="false" autocomplete="off">
        <p class="api-count" data-api-count>{total_entries} of {total_entries} entries</p>
        <ul class="api-pkg-nav">
{nav}
        </ul>
        <div class="side-card">
          <strong>How to read this</strong>
          <span>Re-exports, trait implementations and presets each appear once under the package that declares them. Filter matches names, signatures and descriptions.</span>
        </div>
      </aside>
      <div class="api-main">
        <p class="api-guide-note">Package order follows the dependency spine: root facade first, then atomic, rt, stream, fiber, chan, lock, conc, shm, isolate, par, loom, laws, proof, generator and compat.</p>
{body}
        <p class="api-empty" data-api-empty hidden>No entry matches that filter.</p>
      </div>
    </div>
  </main>

  <footer class="foot">
    <div class="wrap">
      <div class="foot-grid">
        <div class="foot-brand">
          {LOGO}
          <p>Unified async, concurrency, parallelism and zero-copy IPC for MoonBit.</p>
        </div>
        <div class="foot-links">
          <a href="index.html">Home</a>
          <a href="guide.html">Guide</a>
          <a href="api.html">API</a>
          <a href="playback.html">Playback</a>
          <a href="https://github.com/moonbitstack/moonsync" target="_blank" rel="noopener">GitHub</a>
          <a href="https://mooncakes.io/docs/moonbitstack/moonsync" target="_blank" rel="noopener">mooncakes</a>
        </div>
      </div>
      <div class="foot-end">
        <span>moonbitstack/moonsync &middot; Apache-2.0</span>
        <span>wasm &middot; wasm-gc &middot; js &middot; native</span>
      </div>
    </div>
  </footer>
</body>
</html>
'''


def main() -> int:
    nav_items: list[str] = []
    sections: list[str] = []
    global_docs: dict[str, str] = {}
    total_entries = 0
    for name, folder, desc in PACKAGES:
        entries = parse_mbti(folder)
        docs = collect_docs(folder)
        for key, value in docs.items():
            global_docs.setdefault(key, value)
            if "::" in key:
                global_docs.setdefault(key.rsplit("::", 1)[-1], value)
        section_html, nav = render_package(name, folder, desc, entries, docs, global_docs)
        sections.append(section_html)
        nav_items.append(nav)
        total_entries += sum(1 for entry in entries if entry["kind"] != "entry")
    page = build_page(len(PACKAGES), total_entries, nav_items, sections)
    rows = page.count('<article class="api-entry"')
    if rows != total_entries:
        print(f"gen_api: entry count mismatch: wrote {rows}, expected {total_entries}", file=sys.stderr)
        return 1
    (DOCS / "api.html").write_text(page, encoding="utf-8", newline="\n")
    values = {
        "version": VERSION,
        "packages": str(len(PACKAGES)),
        "entries": str(total_entries),
    }
    for page_name in ("index.html", "guide.html", "playback.html"):
        fill_markers(page_name, values)
    print(f"wrote docs/api.html ({len(PACKAGES)} packages, {total_entries} entries)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
