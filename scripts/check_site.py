#!/usr/bin/env python3
"""Structural checks for the moonsync documentation site and its CI plumbing.

Run from the repository root after scripts/gen_api.py:

    python3 scripts/check_site.py
"""

from __future__ import annotations

import importlib.util
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DOCS = ROOT / "docs"
ASSETS = DOCS / "assets"

PAGES = ["index.html", "guide.html", "api.html", "playback.html"]
CJK = re.compile(r"[\u3400-\u4dbf\u4e00-\u9fff\uf900-\ufaff\u3040-\u30ff\uac00-\ud7af]")
EMOJI = re.compile(
    "[\U0001F000-\U0001FAFF\u2600-\u27BF\uFE0F\u200D]"
)


def fail(message: str) -> None:
    print(f"check_site: {message}", file=sys.stderr)
    raise SystemExit(1)


def read(path: Path) -> str:
    return path.read_text(encoding="utf-8")


def strip_css_comments(text: str) -> str:
    return re.sub(r"/\*.*?\*/", "", text, flags=re.S)


def css_blocks(css: str, header_pattern: str) -> list[str]:
    blocks = []
    for match in re.finditer(header_pattern, css):
        start = css.find("{", match.start())
        if start < 0:
            continue
        depth = 0
        for i in range(start, len(css)):
            if css[i] == "{":
                depth += 1
            elif css[i] == "}":
                depth -= 1
                if depth == 0:
                    blocks.append(css[start + 1 : i])
                    break
    return blocks


def check_pages() -> None:
    for name in PAGES:
        path = DOCS / name
        if not path.exists():
            fail(f"missing page docs/{name}")
        text = read(path)
        if not text.startswith("<!doctype html>"):
            fail(f"{name}: missing doctype")
        if '<html lang="en"' not in text:
            fail(f"{name}: html element must declare lang=\"en\"")
        if 'name="viewport"' not in text:
            fail(f"{name}: missing viewport")
        if "<title>" not in text:
            fail(f"{name}: missing title")
        if 'rel="icon"' not in text or "data:image/svg+xml," not in text:
            fail(f"{name}: missing inline SVG favicon")
        favicon = re.search(r'rel="icon"[^>]*href="([^"]+)"', text)
        if not favicon or "xmlns='http://www.w3.org/2000/svg'" not in favicon.group(1):
            fail(f"{name}: favicon data URI must carry xmlns in single quotes")
        for page in PAGES:
            if page not in text:
                fail(f"{name}: missing link to {page}")
        if "https://github.com/moonbitstack/moonsync" not in text:
            fail(f"{name}: missing GitHub repository link")
        if 'href="assets/site.css"' not in text:
            fail(f"{name}: missing assets/site.css")
        if 'src="assets/site.js"' not in text:
            fail(f"{name}: missing assets/site.js")
        for option in ("system", "light", "dark", "scheduled"):
            if f'data-theme-option="{option}"' not in text:
                fail(f"{name}: missing theme option {option}")
        if "data-tz-input" not in text or "data-tz-form" not in text:
            fail(f"{name}: missing IANA timezone control")
        if "data-theme-panel" not in text:
            fail(f"{name}: missing theme panel")
        if "data-logo" not in text:
            fail(f"{name}: missing data-logo hook for the easter egg")
        if name != "api.html":
            for marker in ("version",):
                if f"<!-- {marker} -->" not in text:
                    fail(f"{name}: missing generated marker <!-- {marker} -->")
        if name in ("index.html", "playback.html") and 'assets/demo.js' not in text:
            fail(f"{name}: missing live demo script")
        if CJK.search(text):
            fail(f"{name}: contains CJK text; the site is English")
        if EMOJI.search(text):
            fail(f"{name}: contains emoji")
    print(f"pages: {len(PAGES)} pages present with English copy, theme controls and favicons")


def check_css() -> None:
    css = strip_css_comments(read(ASSETS / "site.css"))
    if "font-variant-ligatures: no-contextual" not in css:
        fail("site.css: missing no-contextual ligature rule")
    if "user-select: none" not in css or "user-select: text" not in css:
        fail("site.css: missing selection guard rules")
    if "-webkit-user-drag: none" not in css:
        fail("site.css: missing drag guard")
    if "::-webkit-scrollbar" not in css:
        fail("site.css: missing custom webkit scrollbar")
    if "@supports not selector(::-webkit-scrollbar)" not in css:
        fail("site.css: missing standard scrollbar fallback block")

    # Standard scrollbar properties belong only inside the fallback block.
    fallback_blocks = css_blocks(css, r"@supports\s+not\s+selector\(::-webkit-scrollbar\)")
    fallback_text = "\n".join(fallback_blocks)
    total_props = len(re.findall(r"\bscrollbar-(?:width|color)\s*:", css))
    fallback_props = len(re.findall(r"\bscrollbar-(?:width|color)\s*:", fallback_text))
    if total_props != fallback_props:
        fail(
            "site.css: scrollbar-width/scrollbar-color may only appear inside "
            "@supports not selector(::-webkit-scrollbar)"
        )

    webkit_blocks = css_blocks(css, r"@supports\s+selector\(::-webkit-scrollbar\)")
    if not any("html::-webkit-scrollbar" in b for b in webkit_blocks):
        fail("site.css: missing html webkit scrollbar block")
    if not any("pre::-webkit-scrollbar" in b for b in webkit_blocks):
        fail("site.css: missing inner scrollbar block")

    # No single-side stripe together with a rounded corner in one rule.
    for block in re.findall(r"\{([^{}]*)\}", css):
        has_stripe = re.search(r"border-(?:left|top)\s*:", block)
        has_radius = re.search(r"border-radius\s*:\s*(?!0(?:\s|;|$))", block)
        if has_stripe and has_radius:
            fail("site.css: single-side border combined with a non-zero border-radius")

    print("css: custom scrollbars, selection guards and geometry rules are clean")


def check_js() -> None:
    site = read(ASSETS / "site.js")
    for needle in (
        "sessionStorage",
        "Intl.DateTimeFormat",
        "data-theme-option",
        "data-tz-input",
        "dragstart",
        "data-api-filter",
        "navigator.clipboard",
        "LOGO_EGG_RATE = 0.05",
        "svg[data-logo]",
        "LOGO_C_MARK",
        "LOGO_C_FAVICON",
    ):
        if needle not in site:
            fail(f"assets/site.js: missing {needle}")
    if "Ctrl" not in site and "ctrlKey" not in site:
        fail("assets/site.js: missing select-all guard")
    demo = read(ASSETS / "demo.js")
    for export in ("demo_overview", "demo_sim", "demo_event", "demo_stm", "demo_schedule", "demo_loom"):
        if export not in demo:
            fail(f"assets/demo.js: missing live binding {export}")
    if "../engine/moonsync.js" not in demo:
        fail("assets/demo.js: engine URL must point to ../engine/moonsync.js")
    print("scripts: theme, selection guards, API filter and live demo bindings present")


def check_assets() -> None:
    logo = read(ASSETS / "logo.svg")
    if 'xmlns="http://www.w3.org/2000/svg"' not in logo:
        fail("logo.svg: missing xmlns")
    if "<rect" in logo:
        fail("logo.svg: must not place the mark inside a rectangle shell")
    if 'viewBox="0 0 72 40"' not in logo:
        fail("logo.svg: expected the bold exchange mark (B) viewBox")
    if "prefers-color-scheme: dark" not in logo:
        fail("logo.svg: missing dark-theme colour adaptation")
    if 'stroke-linecap="round"' not in logo or "stroke:#1a7f37" not in logo:
        fail("logo.svg: missing rounded strokes or accent colour")
    egg = read(ASSETS / "logo-c.svg")
    if 'viewBox="0 0 64 64"' not in egg or 'fill-rule="evenodd"' not in egg:
        fail("logo-c.svg: missing the block-mark easter egg geometry")
    if "prefers-color-scheme: dark" not in egg:
        fail("logo-c.svg: missing dark-theme colour adaptation")
    print("logo: bold exchange mark (B) with block-mark easter egg (C)")


def check_readme() -> None:
    text = read(ROOT / "README.md")
    for target in (
        "https://moonbitstack.github.io/moonsync/",
        "docs/guide.html",
        "docs/api.html",
        "https://mooncakes.io/docs/moonbitstack/moonsync",
    ):
        if target not in text:
            fail(f"README.md: missing entry link {target}")
    if "docs/assets/logo.svg" not in text:
        fail("README.md: missing logo image")
    if CJK.search(text) or EMOJI.search(text):
        fail("README.md: keep the README in English without emoji")
    print("readme: four entry links, logo and English copy present")


def check_browser_engine() -> None:
    pkg_dir = ROOT / "src" / "examples" / "browser"
    pkg = read(pkg_dir / "moon.pkg")
    if 'pkgtype(kind: "foreign_library")' not in pkg:
        fail("browser moon.pkg: foreign_library package type is required for JS export")
    if '"format": "esm"' not in pkg:
        fail("browser moon.pkg: JS link format esm is required")
    demo = read(pkg_dir / "demo.mbt")
    for name in ("demo_overview", "demo_sim", "demo_event", "demo_stm", "demo_schedule", "demo_loom"):
        if f'#export_name("{name}")' not in demo:
            fail(f"src/examples/browser/demo.mbt: missing export {name}")
    tests = read(pkg_dir / "browser_wbtest.mbt")
    if tests.count('test "') < 6:
        fail("browser_wbtest.mbt: expected at least six behavioural tests")
    if "src/examples/" not in read(ROOT / ".moonignore"):
        fail(".moonignore: src/examples/ must be ignored")
    if "docs/engine/" not in read(ROOT / ".gitignore"):
        fail(".gitignore: docs/engine/ must be ignored")
    print("browser: six exported demos, whitebox tests and ignored build directories")


def check_workflows() -> None:
    docs_yml = read(ROOT / ".github" / "workflows" / "docs.yml")
    for needle in (
        "name: Docs",
        "ubuntu-26.04",
        "scripts/gen_api.py",
        "git -c core.autocrlf=false diff --exit-code",
        "scripts/check_snippets.py",
        "scripts/check_site.py",
        "moon build --target js --release src/examples/browser",
        "docs/engine/moonsync.js",
        "actions/configure-pages@v6",
        "actions/upload-pages-artifact@v5",
        "actions/deploy-pages@v5",
    ):
        if needle not in docs_yml:
            fail(f"docs.yml: missing {needle}")
    if "gh-pages" in docs_yml:
        fail("docs.yml: deployment must stay on Pages workflow, not gh-pages")
    ci = read(ROOT / ".github" / "workflows" / "ci.yml")
    for needle in ("moon test --target all", "check_snippets.py", "skills-ref"):
        if needle not in ci:
            fail(f"ci.yml: missing {needle}")
    print("workflows: Docs builds the engine and deploys via Pages; CI keeps the gates")


def check_api() -> None:
    spec = importlib.util.spec_from_file_location("gen_api", ROOT / "scripts" / "gen_api.py")
    gen = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gen)
    api = read(DOCS / "api.html")
    expected_entries = 0
    for name, folder, _desc in gen.PACKAGES:
        entries = gen.parse_mbti(folder)
        kept = [entry for entry in entries if entry["kind"] != "entry"]
        expected_entries += len(kept)
        slug = "pkg-" + gen.slugify(name.replace("/", "-"))
        if f'id="{slug}"' not in api:
            fail(f"api.html: missing package section {name}")
        for entry in kept:
            if f"<!-- api:{name}:{entry['name']} -->" in api:
                continue
            escaped = gen.html.escape(entry["name"])
            if escaped not in api:
                fail(f"api.html: missing entry {name} :: {entry['name']}")
    rows = api.count('<article class="api-entry"')
    if rows != expected_entries:
        fail(f"api.html: {rows} rendered entries, expected {expected_entries}")
    if "data-api-filter" not in api:
        fail("api.html: missing filter input")
    if CJK.search(api) or EMOJI.search(api):
        fail("api.html: contains CJK text or emoji")
    print(f"api: {rows} entries across {len(gen.PACKAGES)} packages")


def check_english_files() -> None:
    for rel in (
        "docs/assets/site.css",
        "docs/assets/site.js",
        "docs/assets/demo.js",
        "docs/assets/logo.svg",
        "docs/skills/moonsync/SKILL.md",
    ):
        text = read(ROOT / rel)
        if CJK.search(text) or EMOJI.search(text):
            fail(f"{rel}: contains CJK text or emoji")
    print("english: site assets and skill are English-only")


def main() -> int:
    check_pages()
    check_css()
    check_js()
    check_assets()
    check_readme()
    check_browser_engine()
    check_workflows()
    check_api()
    check_english_files()
    print("check_site: all checks passed")
    return 0


if __name__ == "__main__":
    sys.exit(main())
