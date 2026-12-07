#!/usr/bin/env python3
"""Demo video of the running application, recorded with headless Chromium (Playwright) in CI.

usage: video.py BASE_URL USER PASSWORD OUTDIR

Walks through Sam's Monday morning in the application's own pages, with short captions drawn on the page
(so they are part of the recording), and writes OUTDIR/raw.webm; the workflow turns it into an mp4.
"""
import sys
import time

from playwright.sync_api import sync_playwright

base, user, password, out = sys.argv[1:5]
SIZE = {'width': 1280, 'height': 720}

CAPTION = """
window.__caption = (text) => {
  let box = document.getElementById('fefo-caption');
  if (!box) {
    box = document.createElement('div');
    box.id = 'fefo-caption';
    box.style.cssText = 'position:fixed;left:0;right:0;bottom:0;z-index:2147483647;background:rgba(12,22,38,0.9);' +
      'color:#fff;font:600 24px/1.35 system-ui,-apple-system,Segoe UI,Roboto,sans-serif;padding:14px 32px;text-align:center;';
    document.documentElement.appendChild(box);
  }
  box.textContent = text;
  box.style.display = text ? 'block' : 'none';
};
"""


def say(page, text, seconds):
    page.evaluate('t => window.__caption(t)', text)
    time.sleep(seconds)


def scroll_to(page, selector):
    page.locator(selector).first.evaluate("e => e.scrollIntoView({block: 'start'})")
    page.evaluate('() => window.scrollBy(0, -70)')
    page.wait_for_timeout(500)


with sync_playwright() as p:
    browser = p.chromium.launch()
    credentials = {'username': user, 'password': password}
    context = browser.new_context(viewport=SIZE, http_credentials=credentials, record_video_dir=out, record_video_size=SIZE)
    context.add_init_script(CAPTION)

    # Warm-up in a page of its own (its recording is thrown away): the first answers are slower, and the
    # IRIS BI portal needs its own login form once.
    warm = context.new_page()
    for path in ('/fefo/ui/', '/fefo/api/v1/expiry-risk?limit=1', '/fefo/api/v1/despatch-advices?limit=500'):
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

    # 1. Home
    page.goto(base + '/fefo/ui/', wait_until='networkidle')
    page.wait_for_function("document.getElementById('t-refuse').textContent !== '...'", timeout=60000)
    say(page, 'Recorded automatically in CI from the running application. No voice-over.', 6)
    say(page, "Sam's question on Monday morning: which stock will expire before we can use it, and what do we do today?", 8)
    say(page, 'Home: units inside the 21-day shipping window, expired, not used before expiry, and lots on the way to refuse.', 8)

    # 2. Picker
    page.goto(base + '/fefo/ui/picker.html', wait_until='networkidle')
    say(page, 'At the shelf: the picker asks for 300 Butter Sugar Cookies.', 3)
    page.fill('#product', '')
    page.type('#product', 'butter', delay=90)
    page.fill('#quantity', '')
    page.type('#quantity', '300', delay=120)
    page.click('#go')
    page.wait_for_selector('#result .pick', timeout=30000)
    say(page, 'FEFO Picker names the lot to take: earliest expiry first, never one inside the 21-day window.', 8)
    page.click('#result details summary')
    say(page, 'The older lots stay on the shelf: they expire too soon to ship to a store.', 7)
    page.fill('#product', '')
    page.type('#product', 'PROD001', delay=70)
    page.fill('#quantity', '50')
    page.click('#go')
    page.wait_for_function("document.querySelectorAll('#result .pick').length >= 5", timeout=30000)
    say(page, 'A gift basket order is exploded through the BOM: one pick per part, oldest lots first.', 8)

    # 3. Expiry at risk
    page.goto(base + '/fefo/ui/risk.html', wait_until='networkidle')
    page.wait_for_selector('#lots td.mono', timeout=60000)
    say(page, 'Sam checks the expiry risk: the demand plan runs day by day over the stock and the trucks on the way.', 9)
    scroll_to(page, '#lots')
    say(page, 'Every lot at risk has a severity, a suggested action and an open SCO issue.', 8)
    scroll_to(page, '#products')
    say(page, 'Per part: where demand outruns the stock and the deliveries on the way, and from which day.', 8)
    page.evaluate('() => window.scrollTo(0, 0)')
    page.select_option('#minDays', '14')
    page.click('#whatif button[type=submit]')
    page.wait_for_timeout(1500)
    say(page, 'What if stores take lots with 14 days left? The simulation answers in about a second.', 8)
    page.select_option('#minDays', '21')
    page.click('#whatif button[type=submit]')
    page.wait_for_timeout(1500)

    # 4. Goods in
    page.goto(base + '/fefo/ui/goods-in.html', wait_until='networkidle')
    page.wait_for_selector('#refuse td.mono', timeout=60000)
    say(page, "Goods in: the suppliers' UBL despatch advices for every truck on the way, checked lot by lot.", 9)
    scroll_to(page, '#refuse')
    say(page, 'These lots arrive with 21 days or fewer left. They could never ship to a store: refuse them at the dock.', 10)
    late = page.locator('#shipments tr', has_text='overdue').first
    late.locator('button[data-lots]').click()
    page.wait_for_timeout(500)
    late.evaluate("e => e.scrollIntoView({block: 'start'})")
    page.evaluate('() => window.scrollBy(0, -70)')
    page.wait_for_timeout(500)
    say(page, 'Late trucks cost shelf life: an overdue shipment is judged on the day it can still arrive.', 10)
    scroll_to(page, '#check')
    page.click('#example')
    page.wait_for_timeout(1200)
    page.click('#dry')
    page.wait_for_selector('#checked table', timeout=30000)
    scroll_to(page, '#checked')
    say(page, 'A new advance ship notice can be checked before the truck arrives.', 9)

    # 5. In SCO
    page.goto(base + '/api/SC/scdata/v1/issues?triggerObjectId=FEFODespatchAdvice&status=open&pageSize=3', wait_until='networkidle')
    say(page, 'Every lot to refuse is an open issue in Supply Chain Orchestrator.', 7)
    page.goto(dashboard, wait_until='networkidle', timeout=120000)
    page.wait_for_timeout(6000)
    say(page, 'The IRIS BI dashboard shows the stock by expiry status, product and days left, and what is at risk.', 8)

    # 6. The decision
    page.goto(base + '/fefo/ui/goods-in.html', wait_until='networkidle')
    page.wait_for_selector('#refuse td.mono', timeout=60000)
    say(page, "Sam's decision: refuse the short-dated lots at the dock, pick the oldest lot that can ship, promote the baskets at risk.", 12)
    say(page, '', 1)

    print(f'recorded {time.time() - started:.0f} s')
    video = page.video
    page.close()
    context.close()
    video.save_as(f'{out}/raw.webm')
    warm_video.delete()
    browser.close()
