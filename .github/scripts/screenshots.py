#!/usr/bin/env python3
"""Screenshots of the running application for the README (docs/), taken with headless Chromium.

usage: screenshots.py BASE_URL USER PASSWORD OUTDIR

The application's pages use HTTP Basic authentication; the IRIS BI portal uses its own login form.
"""
import sys

from playwright.sync_api import sync_playwright

base, user, password, out = sys.argv[1:5]
results = []


def shot(page, name, full=True):
    page.screenshot(path=f'{out}/{name}.png', full_page=full)
    results.append(name)
    print(name, 'ok', page.url.split('?')[0])


def portal_login(page):
    if page.locator('input[name="IRISUsername"]').count():
        page.fill('input[name="IRISUsername"]', user)
        page.fill('input[name="IRISPassword"]', password)
        page.press('input[name="IRISPassword"]', 'Enter')
        page.wait_for_load_state('networkidle', timeout=60000)


def step(name, action):
    try:
        action()
    except Exception as error:  # keep going: one failed page should not hide the others
        print(name, 'failed', str(error)[:300])


with sync_playwright() as p:
    browser = p.chromium.launch()
    credentials = {'username': user, 'password': password}
    phone = browser.new_context(viewport={'width': 390, 'height': 844}, device_scale_factor=2,
                                is_mobile=True, has_touch=True, http_credentials=credentials)
    desk = browser.new_context(viewport={'width': 1360, 'height': 900}, http_credentials=credentials)

    def picker():
        page = phone.new_page()
        page.goto(base + '/fefo/ui/picker.html', wait_until='networkidle')
        page.fill('#product', 'butter')
        page.fill('#quantity', '300')
        page.click('#go')
        page.wait_for_selector('#result .pick', timeout=30000)
        shot(page, 'picker')
        page.fill('#product', 'PROD001')
        page.fill('#quantity', '50')
        page.click('#go')
        page.wait_for_function("document.querySelectorAll('#result .pick').length >= 5", timeout=30000)
        shot(page, 'picker-kit')

    def home():
        page = desk.new_page()
        page.goto(base + '/fefo/ui/', wait_until='networkidle')
        page.wait_for_function("document.getElementById('t-risk').textContent.indexOf('%') > 0 && document.getElementById('t-refuse').textContent !== '...'", timeout=30000)
        shot(page, 'home')

    def risk():
        page = desk.new_page()
        page.goto(base + '/fefo/ui/risk.html', wait_until='networkidle')
        page.wait_for_selector('#lots td.mono', timeout=30000)
        shot(page, 'risk')

    def goods_in():
        page = desk.new_page()
        page.set_viewport_size({'width': 1360, 'height': 1180})
        page.goto(base + '/fefo/ui/goods-in.html', wait_until='networkidle')
        page.wait_for_selector('#refuse td.mono', timeout=60000)
        shot(page, 'goods-in', full=False)

    def console():
        page = desk.new_page()
        page.goto(base + '/fefo/ui/api.html', wait_until='networkidle')
        page.wait_for_selector('details.op', timeout=30000)
        op = page.locator('details.op', has_text='/items/{id}/next-lot').first
        op.locator('summary').click()
        op.locator('button[type=submit]').click()
        op.locator('.answer pre').first.wait_for(timeout=30000)
        shot(page, 'api-console')

    def dashboard():
        page = desk.new_page()
        url = base + '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard'
        page.goto(url, wait_until='networkidle', timeout=90000)
        portal_login(page)
        page.goto(url, wait_until='networkidle', timeout=90000)
        page.wait_for_timeout(8000)
        shot(page, 'dashboard', full=False)

    for name, action in (('picker', picker), ('home', home), ('risk', risk), ('goods-in', goods_in), ('api-console', console), ('dashboard', dashboard)):
        step(name, action)
    browser.close()

print(len(results), 'screenshots')
sys.exit(0 if len(results) >= 7 else 1)
