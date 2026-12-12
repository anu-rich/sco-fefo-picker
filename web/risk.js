// Expiry-at-risk page: GET /expiry-risk and /expiry-risk/products, what-if parameters, issue sync.
// risk.html?reason=expired shows only those lots; risk.html#parts opens at the parts.
'use strict';

(() => {
  const { api, num, count, share, day, html, product, $, showError, issueLink } = FEFO;
  let nextOffset = null;
  // gift baskets by product id: the issue text has room for the ids only, the page shows their names
  const baskets = api('items?kind=kit&limit=100').then((page) => new Map(page.items.map((i) => [i.productId, i.name])), () => new Map());

  function query(extra) {
    const p = new URLSearchParams();
    if ($('minDays').value !== '21') p.set('minShelfLifeDays', $('minDays').value);
    if ($('factor').value !== '1') p.set('demandFactor', $('factor').value);
    if ($('incoming').value !== 'true') p.set('incoming', 'false');
    for (const [k, v] of Object.entries(extra || {})) if (v !== '' && v !== null && v !== undefined) p.set(k, v);
    const s = p.toString();
    return s ? '?' + s : '';
  }

  function row(l, names) {
    const action = l.suggestedAction.replace(/^Lot \S+ [^:]+: /, '').replace(/[A-Za-z0-9_.-]+/g, (word) => names.get(word) || word);
    return '<tr><td><span class="sev sev' + l.severity + '">' + l.severity + '</span></td>' +
      '<td class="mono">' + html(l.lot) + '</td><td>' + product(l.name) + '</td>' +
      '<td class="num">' + num(l.atRisk) + '</td><td class="nowrap">' + html(day(l.expirationDate)) + '</td>' +
      '<td class="nowrap">' + html(day(l.lastPickDate)) + '</td><td>' + html(action) + '</td>' +
      '<td class="mono">' + issueLink(l.issueUid) + '</td></tr>';
  }

  async function loadLots(append) {
    const page = await api('expiry-risk' + query({ reason: $('reason').value, limit: 50, offset: append ? nextOffset : 0 }));
    const s = page.summary;
    $('s-units').textContent = share(s.unitsAtRisk, s.unitsInStock);
    $('s-units-note').textContent = num(s.unitsAtRisk) + ' of ' + num(s.unitsInStock) + ' units, ' + count(s.lotsAtRisk, 'lot');
    $('s-expired').textContent = num(s.byReason.expired.units);
    $('s-soon').textContent = num(s.byReason.tooSoonToShip.units);
    $('s-later').textContent = num(s.byReason.notUsedInTime.units);
    $('s-short').textContent = num(s.shortageUnits);
    $('s-short-note').textContent = 'of ' + num(s.demandUnits) + ' units it needs by ' + day(page.horizon.to);
    const names = await baskets;
    const rows = page.items.map((l) => row(l, names)).join('');
    $('lots').innerHTML = append ? $('lots').innerHTML + rows : (rows || '<tr><td colspan="8">No lot at risk.</td></tr>');
    nextOffset = page.page.nextOffset;
    $('more').hidden = nextOffset === null;
    $('count').textContent = 'Showing ' + Math.min(page.page.offset + page.page.limit, page.page.total) + ' of ' + page.page.total + ' lots.';
  }

  async function loadProducts() {
    const page = await api('expiry-risk/products' + query({ limit: 500 }));
    $('short-soon').textContent = 'Short by ' + day(page.horizon.next14DaysTo);
    $('short-all').textContent = 'Short by ' + day(page.horizon.to);
    const runsShort = (p) => p.firstShortageDate || '9999';
    page.items.sort((a, b) => runsShort(a).localeCompare(runsShort(b)) || b.shortage - a.shortage);
    $('products').innerHTML = page.items.map((p) => '<tr><td>' + product(p.name) + '</td><td class="nowrap">' + html(day(p.firstShortageDate)) + '</td>' +
      '<td class="num">' + (p.shortageNext14Days ? num(p.shortageNext14Days) : '') + '</td><td class="num">' + (p.shortage ? num(p.shortage) : '') + '</td>' +
      '<td class="num">' + num(p.demand) + '</td><td class="num">' + num(p.used) + '</td>' +
      '<td class="num">' + num(p.atRisk) + '</td>' +
      '<td class="num">' + num(p.pickableUnitsNow) + (p.belowLowerThreshold ? ' <span class="sev sev1" title="below the lower inventory threshold">low</span>' : '') + '</td>' +
      '<td class="num">' + (p.incomingUnits ? num(p.incomingUnits) : '') + '</td><td class="nowrap">' + html(day(p.firstArrivalDate)) + '</td>' +
      '<td class="num">' + num(p.lowerThreshold) + '</td></tr>').join('');
  }

  async function refresh() {
    $('error').hidden = true;
    try {
      await Promise.all([loadLots(false), loadProducts()]);
    } catch (e) {
      showError('error', e);
    }
  }

  $('whatif').addEventListener('submit', (event) => { event.preventDefault(); refresh(); });
  $('more').addEventListener('click', () => loadLots(true).catch((e) => showError('error', e)));
  $('sync').addEventListener('click', async () => {
    const button = $('sync');
    button.disabled = true;
    try {
      const r = await api('expiry-risk/issues', { method: 'POST' });
      const box = $('sync-result');
      box.textContent = 'SCO issues for ' + r.lotsAtRisk + ' lots at risk: ' + r.opened + ' opened, ' + r.updated + ' updated, ' +
        r.unchanged + ' unchanged, ' + r.closed + ' closed.';
      box.hidden = false;
      await loadLots(false);
    } catch (e) {
      showError('error', e);
    } finally {
      button.disabled = false;
    }
  });

  const reason = new URLSearchParams(window.location.search).get('reason');
  if (reason && [...$('reason').options].some((o) => o.value === reason)) $('reason').value = reason;
  FEFO.asOfChip();
  refresh().then(() => { if (window.location.hash === '#parts') $('parts').scrollIntoView(); });
})();
