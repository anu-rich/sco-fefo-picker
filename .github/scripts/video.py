#!/usr/bin/env python3
"""Demo video of the running application, recorded with headless Chromium (Playwright) in CI.

usage: video.py BASE_URL USER PASSWORD OUTDIR

Sam's Monday morning in the application's own pages: the question, what Sam checks, the decision. Short captions and a
mouse pointer are drawn on the pages (headless Chromium records neither), so they are part of the recording. Writes
OUTDIR/raw.webm; the workflow turns it into an mp4.
"""
import sys
import time

from playwright.sync_api import sync_playwright

base, user, password, out = sys.argv[1:5]
SIZE = {'width': 1280, 'height': 720}

# The caption and the pointer are popovers, so that they stay above a dialog of the page.
OVERLAY = """
(() => {
  const layer = (id, css) => {
    let box = document.getElementById(id);
    if (!box) {
      box = document.createElement('div');
      box.id = id;
      box.popover = 'manual';
      box.style.cssText = 'position:fixed;margin:0;border:0;overflow:visible;' + css;
      document.documentElement.appendChild(box);
    }
    if (box.matches(':popover-open')) box.hidePopover();
    box.showPopover();
    return box;
  };
  let x = 1230, y = 330;
  const pointer = () => {
    const box = layer('video-pointer', 'inset:0 auto auto 0;width:26px;height:26px;padding:0;background:none;pointer-events:none;');
    if (!box.firstChild) {
      box.innerHTML = '<svg width="26" height="26" viewBox="0 0 26 26"><path d="M3 2l17 12.2-7.6 1.1 4.3 7.9-3.4 1.8-4.2-8L3 22z" fill="#111" stroke="#fff" stroke-width="1.8" stroke-linejoin="round"/></svg>';
    }
    box.style.transform = 'translate(' + x + 'px,' + y + 'px)';
    return box;
  };
  window.__caption = (text) => {
    const box = layer('video-caption', 'inset:auto 0 0 0;width:100%;box-sizing:border-box;background:rgba(12,22,38,0.92);color:#fff;' +
      'font:600 25px/1.35 Inter,system-ui,sans-serif;padding:15px 40px;text-align:center;');
    box.textContent = text;
    if (!text) box.hidePopover();
    pointer();
  };
  document.addEventListener('mousemove', (event) => {
    x = event.clientX; y = event.clientY;
    const box = document.getElementById('video-pointer');
    if (box) box.style.transform = 'translate(' + x + 'px,' + y + 'px)';
  }, true);
  document.addEventListener('mousedown', () => {
    const box = document.getElementById('video-pointer');
    if (box) box.animate([{ filter: 'drop-shadow(0 0 0 rgba(255,184,77,1))' }, { filter: 'drop-shadow(0 0 14px rgba(255,184,77,1))' }, { filter: 'none' }], 500);
  }, true);
})();
"""

mouse = {'x': 1230.0, 'y': 330.0}


def say(page, text, seconds=0):
    """Show a caption, and leave it alone for a while."""
    page.evaluate('t => window.__caption(t)', text)
    time.sleep(seconds)


def scroll_to(page, selector, above=80):
    page.locator(selector).first.evaluate(
        '(e, above) => window.scrollTo({ top: e.getBoundingClientRect().top + window.scrollY - above, behavior: "smooth" })', above)
    page.wait_for_timeout(900)


def point(page, selector, dx=0.5, dy=0.5):
    """Move the pointer to an element, at a speed the eye can follow."""
    box = page.locator(selector).first.bounding_box()
    x, y = box['x'] + box['width'] * dx, box['y'] + box['height'] * dy
    start_x, start_y, steps = mouse['x'], mouse['y'], 28
    for i in range(1, steps + 1):
        part = i / steps
        part = part * part * (3 - 2 * part)
        page.mouse.move(start_x + (x - start_x) * part, start_y + (y - start_y) * part)
        time.sleep(0.022)
    mouse['x'], mouse['y'] = x, y


def click(page, selector, dx=0.5, dy=0.5):
    point(page, selector, dx, dy)
    time.sleep(0.25)
    page.mouse.click(mouse['x'], mouse['y'])


def arrive(page, path, ready, text):
    """Open a page of the application with a caption and wait until it shows its figures."""
    page.goto(base + path, wait_until='domcontentloaded', timeout=120000)
    say(page, text)
    page.mouse.move(mouse['x'], mouse['y'])
    page.wait_for_function(ready, timeout=60000)


with sync_playwright() as p:
    browser = p.chromium.launch()
    credentials = {'username': user, 'password': password}
    context = browser.new_context(viewport=SIZE, http_credentials=credentials, record_video_dir=out, record_video_size=SIZE)
    context.add_init_script(OVERLAY)

    # Warm-up in a page of its own (its recording is thrown away): the first answers are slower, and the
    # IRIS BI portal needs its own login form once.
    warm = context.new_page()
    for path in ('/fefo/ui/', '/fefo/ui/goods-in.html', '/fefo/ui/risk.html'):
        warm.goto(base + path, wait_until='networkidle', timeout=120000)
    dashboard = base + '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard'
    warm.goto(dashboard, wait_until='networkidle', timeout=120000)
    if warm.locator('input[name="IRISUsername"]').count():
        warm.fill('input[name="IRISUsername"]', user)
        warm.fill('input[name="IRISPassword"]', password)
        warm.press('input[name="IRISPassword"]', 'Enter')
        warm.wait_for_load_state('networkidle', timeout=120000)
    warm_video = warm.video
    warm.close()

    page = context.new_page()
    started = time.time()
    HOME = "document.querySelectorAll('#answers li').length === 4 && !!document.querySelector('#shelf a')"
    GOODS_IN = "!!document.querySelector('#refuse td.mono') && !!document.querySelector('#suppliers button')"

    # 1. The question
    arrive(page, '/fefo/ui/', HOME, '64,569 of the 122,783 units on the shelf are too old to ship to a store. They are worth USD 344,561.')
    point(page, '#shelf', 0.3)
    time.sleep(6)
    say(page, "Monday morning. Sam's question: what must not come in, what goes out next, what will we lose?", 7)
    say(page, 'The place to stop the next ones is the dock: refuse 17 lots, worth USD 20,706 at purchase price.')
    point(page, '#t-refuse', 0.9)
    time.sleep(5)
    click(page, '#answers li.first .go')
    page.wait_for_function(GOODS_IN, timeout=60000)

    # 2. Goods in: what must not come in
    say(page, 'The delivery note names every lot and its expiry date while the truck is still on the road.', 7)
    say(page, '21 days or fewer left on arrival: no store takes these lots. Refuse them at the dock.')
    scroll_to(page, 'h2:has-text("Refuse before unloading")')
    point(page, '#refuse tr:nth-child(3) td:nth-child(8)')
    time.sleep(8)
    click(page, '#refuse tr:nth-child(2) a[data-issue]')
    page.wait_for_selector('#issue-box dl', timeout=30000)
    say(page, 'Each lot to refuse is an open issue in Supply Chain Orchestrator, with the reason.', 7)
    click(page, '#issue-box [data-close]')
    say(page, 'Whom to call? Cocoa Ridge Chocolatiers: 8 of its 20 trucks are past the date it promised.')
    scroll_to(page, 'h2:has-text("Suppliers")')
    point(page, '#suppliers tr:has-text("Cocoa Ridge") td:nth-child(3)')
    time.sleep(7)
    click(page, '#suppliers button:has-text("Cocoa Ridge")')
    page.wait_for_timeout(1200)
    say(page, 'The message is ready to send: the lots we refuse, and the trucks past the promised date.')
    point(page, '#message-text', 0.75, 0.3)
    time.sleep(7)
    say(page, 'One truck is only past its ETA, not past the promise. The message just asks where it is.')
    point(page, '#copy')
    time.sleep(6)
    say(page, 'A new delivery note is checked as soon as it comes: 235 truffles, 14 days left on arrival, refuse.')
    scroll_to(page, '#check', 130)
    click(page, '#example')
    page.wait_for_timeout(900)
    click(page, '#dry')
    page.wait_for_selector('#checked table', timeout=30000)
    scroll_to(page, '#checked', 260)
    time.sleep(6)

    # 3. The picker: what goes out next
    arrive(page, '/fefo/ui/picker.html', "document.querySelectorAll('#products option').length > 0", 'At the shelf: 300 tins of caramel popcorn. Which lot?')
    time.sleep(1)
    click(page, '#product')
    page.keyboard.type('popcorn', delay=150)
    click(page, '#go')
    page.wait_for_selector('#result table', timeout=30000)
    say(page, 'One lot to take. The older ones stay: two have expired, three are too old to ship.')
    scroll_to(page, '#result', 90)
    time.sleep(8)
    say(page, 'A gift basket works too: one pick per part, the oldest good lot first.')
    page.evaluate('() => window.scrollTo({ top: 0, behavior: "smooth" })')
    page.wait_for_timeout(700)
    page.fill('#product', '')
    click(page, '#product')
    page.keyboard.type('PROD001', delay=80)
    page.fill('#quantity', '50')
    click(page, '#go')
    page.wait_for_function("document.querySelectorAll('#result .pick').length >= 5", timeout=30000)
    scroll_to(page, '#result', 90)
    time.sleep(5)

    # 4. Expiry at risk: what we will lose
    arrive(page, '/fefo/ui/risk.html', "!!document.querySelector('#lots td.mono')",
           'What will we lose? The demand plan is played forward, day by day, over the stock and the trucks.')
    time.sleep(7)
    say(page, 'Every lot at risk has a suggested action and an issue in SCO.')
    scroll_to(page, 'h2:has-text("Lots, most urgent first")')
    point(page, '#lots tr:nth-child(3) td:nth-child(7)')
    time.sleep(5)
    say(page, 'Would a softer rule save them? If stores took goods until their last day, 90,771 units would still be lost.')
    page.evaluate('() => window.scrollTo({ top: 0, behavior: "smooth" })')
    page.wait_for_timeout(800)
    point(page, '#minDays')
    page.select_option('#minDays', '0')
    click(page, '#whatif button[type=submit]')
    page.wait_for_function("document.getElementById('s-units-note').textContent.startsWith('90,771')", timeout=30000)
    time.sleep(6)

    # 5. The same in SCO
    page.goto(dashboard, wait_until='networkidle', timeout=120000)
    say(page, 'The figures of the stock in SCO too: Business KPIs and an IRIS BI dashboard.', 7)

    # 6. The decision
    arrive(page, '/fefo/ui/', HOME, "Sam's decision: refuse 17 lots, pull 8, ship or promote 2 by tomorrow, order the Santas.")
    for answer in ('refuse', 'pull', 'lastDays', 'order'):
        point(page, '#t-' + answer, 0.95)
        time.sleep(2)
    time.sleep(1)
    say(page, "The expiry dates on the trucks are this entry's own data. Everything else is the contest's.", 5)
    say(page, 'Recorded automatically from the running application, captions instead of a voice.', 4)

    print(f'recorded {time.time() - started:.0f} s')
    video = page.video
    page.close()
    context.close()
    video.save_as(f'{out}/raw.webm')
    warm_video.delete()
    browser.close()
