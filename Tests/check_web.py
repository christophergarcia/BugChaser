#!/usr/bin/env python3
"""Run the Bug Chaser product page checks with a clean Chrome profile.

In a Python 3.12 virtual environment on a Mac with Google Chrome installed:
    python -m pip install playwright==1.66.1 axe-playwright-python==0.1.10
    python Tests/check_web.py

The local preview serves only Website under its production URL prefix on loopback.
Use --seed to replay navigation or --live to check the public page after deployment.
On push, use --push to keep UI and accessibility assertions with informational timing.
Budgets apply to the local release preview at 390x844 touch and 1366x900 desktop.
Require a usable heading and controls within 2.5 s, a 32 MiB JavaScript heap ceiling
(sampled before and after interaction, excluding native codecs and axe), and a visible
scroll response within 500 ms for both the first and subsequent fast wheel gestures.
Chrome emulation and axe do not replace hardware and screen reader checks.
"""

import argparse
import random
import re
import sys
from contextlib import contextmanager
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from tempfile import TemporaryDirectory
from threading import Thread
from time import monotonic

from axe_playwright_python.sync_playwright import Axe
from playwright.sync_api import expect, sync_playwright

SLUG = "bugchaser"
SITE = Path(__file__).resolve().parents[1] / "Website"


class Preview(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def copyfile(self, source, output):
        try:
            super().copyfile(source, output)
        except (BrokenPipeError, ConnectionResetError):
            pass  # Chrome cancels pending video reads on theme changes.


@contextmanager
def preview(live):
    if live:
        yield f"https://cmgarcia.com/{SLUG}/"
        return
    with TemporaryDirectory() as root:
        (Path(root) / SLUG).symlink_to(SITE, target_is_directory=True)
        handler = partial(Preview, directory=root)
        with ThreadingHTTPServer(("127.0.0.1", 0), handler) as server:
            Thread(target=server.serve_forever, daemon=True).start()
            try:
                yield f"http://127.0.0.1:{server.server_port}/{SLUG}/"
            finally:
                server.shutdown()


def audit(page):
    report = Axe().run(page, options={
        "runOnly": {"type": "tag", "values": [
            "wcag2a", "wcag2aa", "wcag21a", "wcag21aa", "wcag22aa"
        ]},
        "resultTypes": ["violations"],
    })
    if report.violations_count:
        raise AssertionError(report.generate_report())


def check_copy(page):
    # The page and link previews should make sense without playing the demo.
    county = re.compile("Kern County", re.IGNORECASE)
    expect(page.get_by_role("heading", level=1, name=county)).to_be_visible()
    expect(page).to_have_title(county)
    expect(page.locator('meta[property="og:title"]')).to_have_attribute("content", page.title())
    description = page.locator('meta[name="description"]')
    expect(description).to_have_attribute("content", re.compile("wastewater", re.IGNORECASE))
    expect(page.locator('meta[property="og:description"]')).to_have_attribute(
        "content", description.get_attribute("content"))
    expect(page.get_by_role("link", name="How it works", exact=True)).to_have_attribute("href", "#tour")
    for section in (".hero", "#tour"):
        note = page.locator(f"{section} .demo-note")
        expect(note).to_be_visible()
        expect(note).to_contain_text("example data")
    expect(description).to_have_attribute("content", re.compile("reports by disease", re.IGNORECASE))
    overview = page.locator("#overview-tab")
    expect(overview).to_have_accessible_name(re.compile("Reports by disease"))
    expect(overview).to_have_attribute("data-alt", re.compile("all sources over 90 days"))
    expect(overview.locator(".tour-detail")).to_contain_text("report count, share and latest date")
    expect(page.locator("#sync-tab .tour-detail")).to_contain_text("first launch")
    expect(page.locator("#signals").get_by_role("heading")).to_contain_text(
        ["Kern County", "Regional lab results"])
    for disease in ("rotavirus", "enteric adenovirus", "human metapneumovirus", "respiratory adenovirus"):
        expect(page.locator("#signals")).to_contain_text(disease)
    guide = page.locator("#methodology")
    for label in ("more days with reports", "Negative tests count", "Source", "Period",
                  "Detection days only", "14 days", "80%", "Outbreak Radar", "90%", "Customize", "Site map"):
        expect(guide).to_contain_text(label)
    expect(page.locator("#privacy")).to_contain_text("offline")
    sources = page.locator("#sources")
    expect(sources.get_by_role("link")).to_have_count(5)
    expect(sources).to_contain_text("CC BY")
    expect(page.get_by_role("contentinfo")).to_contain_text("personal risk")


def check_layout(page, scale):
    # Test root text enlargement separately from phone viewport emulation.
    page.evaluate("scale => document.documentElement.style.fontSize = scale", scale)
    issues = page.evaluate("""width => {
        const issues = [];
        const doc = document.documentElement;
        if (doc.scrollWidth > width + 1) issues.push('page width ' + doc.scrollWidth);
        for (const e of document.querySelectorAll('h1,h2,h3,p,button,a,li,small,strong')) {
            const r = e.getBoundingClientRect();
            if (!r.width || !r.height) continue;
            if (e.matches('a,button') && (r.width < 44 || r.height < 44))
                issues.push('Small target ' + e.outerHTML.slice(0,60));
            if (r.left < -1 || r.right > width + 1 ||
                (e.clientWidth && e.scrollWidth > e.clientWidth + 2) ||
                (getComputedStyle(e).overflowY !== "visible" &&
                 e.clientHeight && e.scrollHeight > e.clientHeight + 2)) {
                issues.push(e.tagName + ' ' + e.innerText.trim().slice(0,55));
            }
        }
        return issues;
    }""", page.viewport_size["width"])
    if issues:
        raise AssertionError(f"Layout at {scale} text: {issues}")


def scroll_latency(page):
    # Measure input to the next frame after a real viewport change.
    elapsed = []
    for delta in (1750, -1750):
        before = page.evaluate("scrollY")
        start = monotonic()
        page.mouse.wheel(0, delta)
        page.wait_for_function("y => Math.abs(scrollY-y) > 100", arg=before)
        page.evaluate("new Promise(resolve => requestAnimationFrame(() => resolve()))")
        elapsed.append(round((monotonic() - start) * 1000, 1))
    return elapsed


def anchors(page):
    links = page.locator('a[href^="#"]')
    targets = links.evaluate_all("links => links.map(link => link.hash)")
    if "#tour" not in targets:
        raise AssertionError("Missing tour link")
    for target in set(targets):
        expect(page.locator(target)).to_have_count(1)
    link = page.get_by_role("link", name="How it works", exact=True)
    link.click()
    expect(page.locator("#tour")).to_be_in_viewport()


def playing(page, movie, name):
    expect(movie).to_be_in_viewport()
    page.wait_for_function("""({video, name}) =>
        video.currentSrc.endsWith('/' + name) && video.videoWidth > 0 &&
        video.muted && video.loop && !video.paused && video.currentTime > .05 &&
        video.getVideoPlaybackQuality().totalVideoFrames > 1""",
        arg={"video": movie.element_handle(), "name": name})


def selected(page, tab, theme):
    expect(tab).to_have_attribute("aria-selected", "true")
    expect(page.get_by_role("tab", selected=True)).to_have_count(1)
    expect(page.get_by_role("tabpanel")).to_have_attribute("aria-labelledby", tab.get_attribute("id"))
    expect(tab).to_have_js_property("tabIndex", 0)
    shot = page.locator("#tour-shot")
    filename = tab.get_attribute("data-" + theme) or tab.get_attribute("data-src")
    expect(shot).to_have_attribute("src", filename)
    expect(shot).to_have_attribute("alt", tab.get_attribute("data-alt"))
    if page.locator(".tour-caption").is_visible():
        expect(page.locator(".tour-caption")).to_have_text(tab.locator(".tour-detail").text_content())
    shot.evaluate("img => img.decode()")


def exercise(page, rng, theme, phone):
    # The label and fill exchange light/dark roles on selection. A crossfade
    # briefly made step 02 unreadable between otherwise valid axe snapshots.
    page.evaluate("""() => {
        window.selectionFades = [];
        document.addEventListener("transitionrun", event => {
            if (event.target.matches(".tour-step-num, .theme-toggle button") &&
                ["color", "background-color"].includes(event.propertyName)) {
                window.selectionFades.push([event.target.innerText, event.propertyName]);
            }
        });
    }""")
    toggle = page.locator("#demo-toggle")
    # The preview pauses when less than 35% is on screen. Bring both the
    # handset and its controls into view before changing the appearance.
    stage = page.locator(".phone-stage:has(#preview)")
    stage.evaluate("stage => stage.scrollIntoView({block:'center',behavior:'instant'})")
    expect(page.locator("#preview")).to_be_in_viewport(ratio=0.9)
    expect(toggle).to_be_in_viewport(ratio=1)
    expect(page.locator(f"#hero-{theme}-btn")).to_have_attribute("aria-pressed", "true")
    other = "dark" if theme == "light" else "light"
    button = page.locator(f"#hero-{other}-btn")
    if phone:
        button.tap()
    else:
        button.click()
    expect(button).to_have_attribute("aria-pressed", "true")
    movie = page.locator(".demo-layer.active video")
    playing(page, movie, f"demo-{other}.mp4")
    expect(movie).to_have_attribute("aria-label", re.compile("flu A in Reports by disease"))
    expect(toggle).to_have_accessible_name("Pause demo")
    toggle.press("Space")
    expect(toggle).to_have_accessible_name("Play demo")
    expect(movie).to_have_js_property("paused", True)
    toggle.press("Enter")
    playing(page, movie, f"demo-{other}.mp4")

    tabs = page.get_by_role("tab")
    count = 7
    expect(tabs).to_have_count(count)
    for index in (1, rng.randrange(2, count)):
        tab = tabs.nth(index)
        if phone:
            tab.tap()
        else:
            tab.click()
        selected(page, tab, other)
    expect(movie).to_have_js_property("paused", True)
    tabs.nth(1).focus()
    for key, index in (("End", count - 1), ("Home", 0)):
        page.keyboard.press(key)
        expect(tabs.nth(index)).to_be_focused()
        selected(page, tabs.nth(index), other)

    tour = page.locator("#tour-toggle")
    tour.click()
    expect(tour).to_have_accessible_name("Pause tour")
    tour.click()
    expect(tour).to_have_accessible_name("Play tour")
    fades = page.evaluate("window.selectionFades")
    assert not fades, f"Selection colors must switch together: {fades}"


def stills(page, theme):
    still = page.locator(".demo-layer.active img")
    still.scroll_into_view_if_needed()
    still.evaluate("img => img.decode()")
    assert still.evaluate("img => img.naturalWidth > 0 && img.alt.length > 10")
    expect(still).to_have_accessible_name(re.compile("90 days of example reports by disease"))
    assert still.get_attribute("src").endswith(f"_{theme}.png")
    expect(page.locator("#demo-toggle")).to_have_accessible_name("Play demo")
    assert page.locator("video").evaluate_all("movies => movies.every(video => video.paused)")
    expect(page.locator("#tour-toggle")).to_have_accessible_name("Play tour")


def run(browser, url, options, width, height, theme):
    phone = width < 700
    rng = random.Random(options.seed)
    page = browser.new_page(viewport={"width": width, "height": height},
                            is_mobile=phone, has_touch=phone, color_scheme=theme)
    page.set_default_timeout(12000 if options.live else 5000)
    errors = []
    page.on("pageerror", lambda error: errors.append(str(error)))
    page.on("response", lambda r: errors.append(f"{r.url} {r.status}") if r.status >= 400 else None)
    cdp = page.context.new_cdp_session(page)
    print(f"{width}x{height} {theme} seed={options.seed}", flush=True)
    page.goto(url, wait_until="domcontentloaded")
    expect(page.get_by_role("heading", level=1)).to_be_visible()
    expect(page.locator('#demo-toggle').first).to_be_visible()
    ready = round(page.evaluate("performance.now()"))
    check_layout(page, "100%")
    check_copy(page)
    for logo in page.locator("header img, footer img").all():
        logo.evaluate("img => img.decode()")
    if not options.full:
        audit(page)
        print(f"Ready {ready} ms (essential check)", flush=True)
        if errors:
            raise AssertionError(errors)
        page.close()
        return
    heap = [cdp.send("Runtime.getHeapUsage")["usedSize"]]
    scrolls = scroll_latency(page)
    page.keyboard.press("Tab")
    expect(page.locator("a:focus, button:focus")).to_have_count(1)
    anchors(page)
    exercise(page, rng, theme, phone)
    heap.append(cdp.send("Runtime.getHeapUsage")["usedSize"])
    peak = round(max(heap) / (1024 ** 2), 2)
    print(f"Ready {ready}/2500 ms, sampled heap {peak}/32 MiB, "
          f"scrolls {scrolls}/500 ms", flush=True)
    if not (options.live or options.push) and (ready > 2500 or peak > 32 or max(scrolls) > 500):
        raise AssertionError("Local performance budget exceeded")
    audit(page)
    page.emulate_media(reduced_motion="reduce")
    page.reload(wait_until="domcontentloaded")
    stills(page, theme)
    check_layout(page, "200%")
    if errors:
        raise AssertionError(errors)
    page.close()


if __name__ == "__main__":
    if not __debug__:
        sys.exit("Run without -O to enable all assertions")
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seed", type=int, default=20261224)
    parser.add_argument("--full", action="store_true", help="Run full media, scroll, and budget matrix")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--live", action="store_true")
    mode.add_argument("--push", action="store_true", help="Check essential UI and accessibility")
    args = parser.parse_args()
    profiles = ((390, 844, "light"), (1366, 900, "dark")) if args.full else ((390, 844, "light"),)
    with preview(args.live) as address, sync_playwright() as api:
        chrome = api.chromium.launch(channel="chrome")
        print(f"Chrome {chrome.version} {address}", flush=True)
        for width, height, mode in profiles:
            run(chrome, address, args, width, height, mode)
        chrome.close()
    print("Product page checks passed")
