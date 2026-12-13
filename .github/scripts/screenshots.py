#!/usr/bin/env python3
"""Pictures of the running application for the README and the listing (docs/), taken with headless Chromium.

usage: screenshots.py BASE_URL USER PASSWORD OUTDIR

The application's pages use HTTP Basic authentication; the IRIS BI portal uses its own login form. The words of the
home page are printed, so that the log shows what the picture says; its first line must be in docs/TOUR.md word for word.
"""
import os
import pathlib
import shutil
import sys

from playwright.sync_api import sync_playwright

base, user, password, out = sys.argv[1:5]
here = pathlib.Path(__file__).resolve().parent
results, errors = [], []
# a click on a supplier's name scrolls to the message above it: all of it is on the screen, or it starts at the top
MESSAGE_IN_SIGHT = """(() => {
  const box = document.getElementById('message').getBoundingClientRect();
  return box.height > 0 && box.top > -2 && (box.bottom < innerHeight + 2 || box.top < 16);
})()"""


def save(name, page, **options):
    page.screenshot(path=f'{out}/{name}.png', **options)
    results.append(name)
    print(name, 'ok', page.url.split('?')[0])


def part(page, first, last, margin=16):
    """The area of the page from the top of one element to the bottom of another, as a clip for a screenshot."""
    boxes = [page.locator(selector).first.evaluate(
        'e => { const b = e.getBoundingClientRect(); return [b.left + scrollX, b.top + scrollY, b.right + scrollX, b.bottom + scrollY]; }')
        for selector in (first, last)]
    left, top = min(b[0] for b in boxes) - margin, boxes[0][1] - margin
    right, bottom = max(b[2] for b in boxes) + margin, boxes[1][3] + margin
    return {'x': max(left, 0), 'y': max(top, 0), 'width': right - max(left, 0), 'height': bottom - max(top, 0)}


def portal_login(page):
    if page.locator('input[name="IRISUsername"]').count():
        page.fill('input[name="IRISUsername"]', user)
        page.fill('input[name="IRISPassword"]', password)
        page.press('input[name="IRISPassword"]', 'Enter')
        page.wait_for_load_state('networkidle', timeout=60000)


with sync_playwright() as p:
    browser = p.chromium.launch()
    credentials = {'username': user, 'password': password}
    phone = browser.new_context(viewport={'width': 390, 'height': 844}, device_scale_factor=2,
                                is_mobile=True, has_touch=True, http_credentials=credentials)
    desk = browser.new_context(viewport={'width': 1080, 'height': 860}, device_scale_factor=2, http_credentials=credentials)
    wide = browser.new_context(viewport={'width': 1360, 'height': 900}, http_credentials=credentials)

    def open_page(context, path, ready):
        page = context.new_page()
        page.on('pageerror', lambda e: errors.append(f'{path}: {e}'))
        page.goto(base + path, wait_until='networkidle', timeout=90000)
        page.wait_for_function(ready, timeout=60000)
        return page

    def home():
        page = open_page(desk, '/fefo/ui/', "document.getElementById('t-risk').textContent.includes('%') && document.querySelectorAll('#answers li').length === 4 && !!document.querySelector('#shelf a')")
        print(page.inner_text('main'))
        answers = part(page, '#answers', '#answers')
        save('home', page, clip={'x': 0, 'y': 0, 'width': 1080, 'height': answers['y'] + answers['height']})
        page.locator('header.top .chip').evaluate("e => e.style.visibility = 'hidden'")
        save('home-cut', page, clip={'x': 0, 'y': 0, 'width': 1080, 'height': 800})
        line = page.inner_text('#shelf').replace(page.inner_text('#shelf a'), '').strip()
        tour = ' '.join((here.parent.parent / 'docs' / 'TOUR.md').read_text(encoding='utf-8').split())
        assert line in tour, f'docs/TOUR.md does not quote the first line of the page: {line}'

    def picker():
        page = open_page(phone, '/fefo/ui/picker.html?product=popcorn&quantity=300', "document.querySelectorAll('#result .pick').length === 1 && !!document.querySelector('#result table')")
        save('picker', page, full_page=True)
        page.fill('#product', 'butter cookies')
        page.click('#go')
        page.wait_for_function("document.getElementById('product').value === 'PART003' && document.querySelectorAll('#result .pick').length === 1", timeout=30000)
        page.fill('#product', 'cookie')
        page.click('#go')
        page.wait_for_selector('#choices button', timeout=30000)
        print('choices for "cookie":', page.inner_text('#choices').replace('\n', ' | '))
        page.fill('#product', 'PROD001')
        page.fill('#quantity', '50')
        page.click('#go')
        page.wait_for_function("document.querySelectorAll('#result .pick').length >= 5", timeout=30000)
        save('picker-kit', page, full_page=True)

    def goods_in():
        page = open_page(desk, '/fefo/ui/goods-in.html', "!!document.querySelector('#refuse td.mono') && !!document.querySelector('#suppliers button')")
        save('goods-in', page, clip={'x': 0, 'y': 0, 'width': 1080, 'height': 880}, full_page=True)
        save('suppliers', page, clip=part(page, 'h2:has-text("Suppliers")', '#suppliers-total'), full_page=True)
        tiles = {name: page.inner_text('#' + name).replace('\n', ' ') for name in ('s-refuse', 's-refuse-note', 's-shipments', 's-shipments-note', 's-accept', 's-accept-note', 's-late', 's-late-note')}
        print(tiles)
        api = page.evaluate("async () => [(await (await fetch('../api/v1/despatch-advices?limit=1')).json()).summary, (await (await fetch('../api/v1/expiry-risk?limit=1')).json()).summary.incoming]")
        assert [tiles[name] for name in ('s-refuse', 's-shipments', 's-accept', 's-late')] == [str(n) for n in (api[0]['refusedLots'], api[0]['shipmentsInTransit'], api[0]['acceptedLots'], api[1]['lotsAtRisk'])], 'the tiles and the API differ'
        page.locator('#refuse a[data-issue]').first.click()
        page.wait_for_selector('#issue-box dl, #issue-box .error', timeout=30000)
        print(page.inner_text('#issue-box'))
        assert page.locator('#issue-box dl').count() == 1, 'the issue did not open'
        save('issue', page)
        page.click('#issue-box [data-close]')
        for name in page.locator('#suppliers button').all_inner_texts():
            page.locator('#suppliers button', has_text=name).click()
            page.wait_for_function(MESSAGE_IN_SIGHT, timeout=10000)
            assert page.inner_text('#s-refuse') == str(page.locator('#refuse td.mono').count()), 'the tile and the list differ'
            print('---', name, '|', page.inner_text('#s-shipments'), 'on the way,', page.inner_text('#s-shipments-note'), page.input_value('#message-text'), sep='\n')
        page.select_option('#supplier', label='Cocoa Ridge Chocolatiers')
        save('supplier-message', page, clip=part(page, 'h2:has-text("Refuse before unloading")', '#message'), full_page=True)
        page.locator('#shipments button', has_text='DA-20261203-df41b076').click()
        save('shipments', page, clip=part(page, 'h2:has-text("Shipments on the way")', '#shipments tr:nth-child(9)'), full_page=True)
        page.click('#example')
        page.wait_for_function("document.getElementById('document').value.length > 100", timeout=30000)
        page.click('#dry')
        page.wait_for_selector('#checked table', timeout=30000)
        print(page.inner_text('#checked'))

    def risk():
        page = open_page(desk, '/fefo/ui/risk.html', "!!document.querySelector('#lots td.mono') && document.querySelectorAll('#products tr').length > 10")
        save('risk', page, clip={'x': 0, 'y': 0, 'width': 1080, 'height': 880}, full_page=True)
        save('parts', page, clip=part(page, '#parts', '#products'), full_page=True)
        page = open_page(desk, '/fefo/ui/risk.html?reason=expired', "document.querySelectorAll('#lots td.mono').length > 0")
        print('expired lots listed:', page.inner_text('#count'))
        page = open_page(desk, '/fefo/ui/risk.html?reason=notUsedInTime', "document.querySelectorAll('#lots td.mono').length > 0")
        print('first lot not used in time:', page.inner_text('#lots tr:first-child'))

    def console():
        page = open_page(desk, '/fefo/api/v1/docs', "document.querySelectorAll('details.op').length > 20")
        op = page.locator('details.op', has_text='/items/{id}/next-lot').first
        op.locator('summary').click()
        op.locator('button[type=submit]').click()
        op.locator('.answer pre').first.wait_for(timeout=30000)
        op.scroll_into_view_if_needed()
        op.screenshot(path=f'{out}/api-console.png')
        results.append('api-console')

    def phones():
        """Every page on a phone, 390 px wide: none is wider than the screen, and the lists people work through need no
        scrolling sideways either (the other tables scroll in their own box)."""
        for name, path, ready in (
                ('home', '/fefo/ui/', "document.querySelectorAll('#answers li').length === 4 && document.getElementById('t-risk').textContent.includes('%')"),
                ('goods-in', '/fefo/ui/goods-in.html', "!!document.querySelector('#suppliers button')"),
                ('picker', '/fefo/ui/picker.html?product=popcorn&quantity=300', "!!document.querySelector('#result table')"),
                ('risk', '/fefo/ui/risk.html', "!!document.querySelector('#lots td.mono') && document.querySelectorAll('#products tr').length > 10"),
                ('api', '/fefo/ui/api.html', "document.querySelectorAll('details.op').length > 20"),
                ('docs', '/fefo/api/v1/docs', "document.querySelectorAll('details.op').length > 20")):
            page = open_page(phone, path, ready)
            width, height = page.evaluate('[document.documentElement.scrollWidth, document.documentElement.scrollHeight]')
            save(name + '-phone', page, clip={'x': 0, 'y': 0, 'width': 390, 'height': min(height, 3600)}, full_page=True)
            assert width <= 390, f'{path} is {width} px wide on a phone'
            assert page.evaluate("[...document.querySelectorAll('.cards')].every((t) => t.parentElement.scrollWidth <= t.parentElement.clientWidth)"), f'{path}: a list is wider than the phone'
            if name == 'risk':
                save('parts-phone', page, clip=part(page, '#parts', '#products tr:nth-child(6)', 0), full_page=True)
            if name == 'goods-in':
                save('suppliers-phone', page, clip=part(page, 'h2:has-text("Suppliers")', '#suppliers-total', 0), full_page=True)
                save('shipments-phone', page, clip=part(page, 'h2:has-text("Shipments on the way")', '#shipments tr:nth-child(9)', 0), full_page=True)
                page.locator('#suppliers button').first.tap()
                page.wait_for_function(MESSAGE_IN_SIGHT, timeout=10000)
                page.wait_for_timeout(800)
                save('message-phone', page)

    def dashboard():
        page = wide.new_page()
        url = base + '/csp/sc/_DeepSee.UserPortal.DashboardViewer.zen?DASHBOARD=FEFO/Expiry%20at%20risk.dashboard'
        page.goto(url, wait_until='networkidle', timeout=90000)
        portal_login(page)
        page.goto(url, wait_until='networkidle', timeout=90000)
        page.wait_for_timeout(8000)
        save('dashboard', page)

    def cover():
        folder = pathlib.Path(out, 'cover-files')
        folder.mkdir()
        shutil.copy(here / 'cover.html', folder)
        shutil.copy(here.parent.parent / 'docs' / 'logo.svg', folder)
        os.replace(f'{out}/home-cut.png', folder / 'home-cut.png')
        page = browser.new_page(viewport={'width': 1280, 'height': 640})
        page.goto((folder / 'cover.html').as_uri(), wait_until='networkidle')
        save('cover', page)
        shutil.rmtree(folder)

    for action in (home, picker, goods_in, risk, console, phones, dashboard, cover):
        try:
            action()
        except Exception as error:  # keep going: one failed page should not hide the others
            errors.append(f'{action.__name__}: {str(error)[:600]}')
    browser.close()

print(len(results), 'pictures')
for error in errors:
    print('ERROR', error)
sys.exit(1 if errors else 0)
