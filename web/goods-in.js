// Goods-in page: GET /despatch-advices (every received UBL despatch advice, checked lot by lot),
// GET /expiry-risk for the incoming supply totals, POST /despatch-advices to check or receive a document.
'use strict';

(() => {
  const { api, num, day, html, $, showError } = FEFO;

  function rule() {
    return $('minDays').value === '21' ? '' : '&minShelfLifeDays=' + encodeURIComponent($('minDays').value);
  }

  function arrives(a) {
    return html(day(a.expectedArrival)) + (a.overdueDays > 0 ? ' <span class="sev sev1" title="estimated ' + html(day(a.estimatedArrival)) +
      ', not delivered">overdue ' + a.overdueDays + ' d</span>' : '');
  }

  function timing(a) {
    if (a.daysVersusRequested === null || a.daysVersusRequested === undefined) return '';
    const n = a.daysVersusRequested;
    if (n === 0) return 'on the requested day';
    return (n > 0 ? '<span class="late">' + n + ' d late</span>' : Math.abs(n) + ' d early') + ' <span class="hint">(requested ' + html(day(a.requestedDelivery)) + ')</span>';
  }

  function documentLink(a) {
    return '<a href="../api/v1/despatch-advices/' + encodeURIComponent(a.id) + '/document" class="mono">' + html(a.id) + '</a>';
  }

  function lotsTable(a) {
    return '<div class="table-wrap"><table><thead><tr><th>Line</th><th>Lot</th><th>Product</th><th class="num">Units</th><th>Expires</th>' +
      '<th class="num">Days left at arrival</th><th>Verdict</th><th class="num">Plan uses</th><th class="num">Not used in time</th></tr></thead><tbody>' +
      a.lots.map((l) => '<tr><td>' + html(l.lineId) + '</td><td class="mono">' + html(l.lotNumber) + '</td><td>' + html(l.name) + '</td>' +
        '<td class="num">' + num(l.quantity) + '</td><td class="nowrap">' + html(day(l.expiryDate)) + '</td><td class="num">' + num(l.daysLeftAtArrival) + '</td>' +
        '<td>' + (l.verdict === 'refuse' ? '<span class="sev sev1">refuse</span>' : 'accept, pick until ' + html(day(l.lastPickDate))) + '</td>' +
        '<td class="num">' + (l.plan ? num(l.plan.usedByPlan) : '') + '</td><td class="num">' + (l.plan && l.plan.atRisk ? num(l.plan.atRisk) : '') + '</td></tr>').join('') +
      '</tbody></table></div>' + (a.warnings.length ? '<p class="notice">' + a.warnings.map(html).join('<br>') + '</p>' : '');
  }

  async function load() {
    $('error').hidden = true;
    try {
      const [page, risk] = await Promise.all([
        api('despatch-advices?limit=500' + rule()),
        api('expiry-risk?limit=1' + rule()),
      ]);
      const s = page.summary;
      $('s-shipments').textContent = num(s.shipmentsInTransit);
      $('s-shipments-note').textContent = s.overdueShipments + ' overdue, ' + num(s.units) + ' units in ' + s.lots + ' lots';
      $('s-refuse').textContent = num(s.refusedLots);
      $('s-refuse-note').textContent = num(s.refusedUnits) + ' units; each is an SCO issue';
      $('s-accept').textContent = num(s.acceptedLots);
      $('s-accept-note').textContent = num(s.acceptedUnits) + ' units of incoming supply';
      const incoming = risk.summary.incoming;
      $('s-late').textContent = num(incoming.lotsAtRisk);
      $('s-late-note').textContent = num(incoming.unitsAtRisk) + ' units: promote or ask for later lots';

      const refuse = [];
      for (const a of page.items) {
        for (const l of a.lots) if (l.verdict === 'refuse') refuse.push([a, l]);
      }
      $('refuse').innerHTML = refuse.map(([a, l]) => '<tr><td class="nowrap">' + arrives(a) + '</td><td>' + html(a.supplier.name) + '</td>' +
        '<td class="mono">' + html(l.lotNumber) + '</td><td>' + html(l.name) + '</td><td class="num">' + num(l.quantity) + '</td>' +
        '<td class="nowrap">' + html(day(l.expiryDate)) + '</td><td class="num">' + num(l.daysLeftAtArrival) + '</td>' +
        '<td class="nowrap">' + (l.issueUid ? '<a href="/api/SC/scdata/v1/issues/' + encodeURIComponent(l.issueUid) + '" title="' + html(l.issueUid) + '">open issue</a>' : '') + '</td></tr>').join('') ||
        '<tr><td colspan="8">No lot to refuse.</td></tr>';

      // each shipment row opens a full-width row with the lots of its despatch advice
      $('shipments').innerHTML = page.items.map((a, i) => {
        const used = a.lots.reduce((t, l) => t + (l.plan ? l.plan.usedByPlan : 0), 0);
        const late = a.lots.reduce((t, l) => t + (l.plan ? l.plan.atRisk : 0), 0);
        return '<tr><td class="nowrap">' + arrives(a) + '</td><td>' + html(a.supplier.name) + '</td><td>' + timing(a) + '</td>' +
          '<td><button type="button" class="link" data-lots="lots-' + i + '" aria-expanded="false">' + html(a.id) + '</button></td>' +
          '<td class="num">' + a.summary.acceptedLots + (a.summary.refusedLots ? ' <span class="sev sev1">' + a.summary.refusedLots + ' refuse</span>' : '') + '</td>' +
          '<td class="num">' + num(a.summary.units) + '</td><td class="num">' + num(used) + '</td><td class="num">' + (late ? num(late) : '') + '</td></tr>' +
          '<tr id="lots-' + i + '" class="lots" hidden><td colspan="8">' + lotsTable(a) + '<p class="hint">' + documentLink(a) + ' (UBL document as received)</p></td></tr>';
      }).join('') || '<tr><td colspan="8">No despatch advice received.</td></tr>';
    } catch (e) {
      showError('error', e);
    }
  }

  function showCheck(a, title) {
    $('checked').innerHTML = '<h2>' + html(title) + '</h2><p class="' + (a.summary.refusedLots ? 'notice' : 'success') + '">' +
      html(a.supplier.name || a.supplier.id) + ', shipment ' + html(a.shipmentId.slice(0, 8)) + ', arrives ' + html(day(a.expectedArrival)) +
      (a.overdueDays > 0 ? ' (overdue ' + a.overdueDays + ' d)' : '') + ': ' + a.summary.acceptedLots + ' lots to accept, ' + a.summary.refusedLots + ' to refuse.</p>' +
      lotsTable(a);
  }

  async function submit(dryRun) {
    $('error').hidden = true;
    const text = $('document').value.trim();
    if (!text) {
      showError('error', new Error('Paste a despatch advice or choose a file first.'));
      return;
    }
    try {
      const a = await api('despatch-advices' + (dryRun ? '?dryRun=true' : ''), { method: 'POST', body: text, contentType: 'application/xml' });
      showCheck(a, dryRun ? 'Checked (not stored)' : 'Received: ' + a.received);
      if (!dryRun) await load();
    } catch (e) {
      $('checked').innerHTML = '';
      showError('error', e);
    }
  }

  $('shipments').addEventListener('click', (event) => {
    const button = event.target.closest('button[data-lots]');
    if (!button) return;
    const row = $(button.dataset.lots);
    row.hidden = !row.hidden;
    button.setAttribute('aria-expanded', String(!row.hidden));
  });
  $('rule').addEventListener('submit', (event) => { event.preventDefault(); load(); });
  $('check').addEventListener('submit', (event) => { event.preventDefault(); submit(true); });
  $('receive').addEventListener('click', () => submit(false));
  $('file').addEventListener('change', async () => {
    const file = $('file').files[0];
    if (file) $('document').value = await file.text();
  });
  $('example').addEventListener('click', async () => {
    const response = await fetch('despatch-advice-example.xml', { credentials: 'same-origin' });
    $('document').value = await response.text();
  });

  FEFO.asOfChip();
  load();
})();
