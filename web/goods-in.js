// Goods-in page: GET /despatch-advices (every received UBL despatch advice, checked lot by lot), GET /suppliers,
// GET /expiry-risk for the incoming supply totals, POST /despatch-advices to check or receive a document. With a
// supplier chosen, the page also writes the message to send.
'use strict';

(() => {
  const { api, num, count, share, money, day, html, product, $, showError, issueLink } = FEFO;
  let advices = null;
  let suppliers = null;

  const rule = () => ($('minDays').value === '21' ? '' : '&minShelfLifeDays=' + encodeURIComponent($('minDays').value));
  const chosen = (a) => !$('supplier').value || a.supplier.id === $('supplier').value;

  /** An amount with cents, so that a column adds up. The currency stands in the column's head unless it differs. */
  function amount(value, currency) {
    if (value === null || value === undefined || !currency || currency === 'mixed') return '';
    return (currency === advices.summary.currency ? '' : html(currency) + ' ') + Number(value).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  function arrives(a) {
    return html(day(a.expectedArrival)) + (a.overdueDays > 0 ? '<br><span class="sev sev1" title="estimated ' + html(day(a.estimatedArrival)) +
      ', not delivered">' + count(a.overdueDays, 'day') + ' overdue</span>' : '');
  }

  function timing(a) {
    if (a.daysVersusRequested === null || a.daysVersusRequested === undefined) return '';
    const n = a.daysVersusRequested;
    if (n === 0) return 'on the requested day';
    return (n > 0 ? '<span class="late">' + count(n, 'day') + ' late</span>' : count(-n, 'day') + ' early') + ' <span class="hint">(requested ' + html(day(a.requestedDelivery)) + ')</span>';
  }

  function documentLink(a) {
    return '<a href="../api/v1/despatch-advices/' + encodeURIComponent(a.id) + '/document" class="mono">' + html(a.id) + '</a>';
  }

  function lotsTable(a) {
    return '<div class="table-wrap"><table><thead><tr><th>Line</th><th>Lot</th><th>Product</th><th class="num">Units</th><th>Expires</th>' +
      '<th class="num">Days left on arrival</th><th>Verdict</th><th class="num">Plan uses</th><th class="num">Not used in time</th></tr></thead><tbody>' +
      a.lots.map((l) => '<tr><td>' + html(l.lineId) + '</td><td class="mono">' + html(l.lotNumber) + '</td><td>' + product(l.name) + '</td>' +
        '<td class="num">' + num(l.quantity) + '</td><td class="nowrap">' + html(day(l.expiryDate)) + '</td><td class="num">' + num(l.daysLeftAtArrival) + '</td>' +
        '<td>' + (l.verdict === 'refuse' ? '<span class="sev sev1">refuse</span>' : 'accept, pick until ' + html(day(l.lastPickDate))) + '</td>' +
        '<td class="num">' + (l.plan ? num(l.plan.usedByPlan) : '') + '</td><td class="num">' + (l.plan && l.plan.atRisk ? num(l.plan.atRisk) : '') + '</td></tr>').join('') +
      '</tbody></table></div>' + (a.warnings.length ? '<p class="notice">' + a.warnings.map(html).join('<br>') + '</p>' : '');
  }

  function showSummary(s, incoming) {
    const value = money(s.refusedValue, s.currency);
    $('s-refuse').textContent = num(s.refusedLots);
    $('s-refuse-note').textContent = count(s.refusedUnits, 'unit') + (value ? ', ' + value + ' at purchase price' : '') + (rule() ? '' : '; each lot is an open SCO issue');
    $('s-shipments').textContent = num(s.shipmentsInTransit);
    $('s-shipments-note').textContent = num(s.overdueShipments) + ' overdue; ' + count(s.units, 'unit') + ' in ' + count(s.lots, 'lot');
    $('s-accept').textContent = num(s.acceptedLots);
    $('s-accept-note').textContent = count(s.acceptedUnits, 'unit') + ' the plan counts from their arrival';
    $('s-late').textContent = num(incoming.lotsAtRisk);
    $('s-late-note').textContent = count(incoming.unitsAtRisk, 'unit') + ': promote them, or ask for later lots';
  }

  /** What to tell the chosen supplier: its lots to refuse, each with the reason. */
  function showMessage(lots) {
    $('message').hidden = !$('supplier').value || !lots.length;
    if ($('message').hidden) return;
    const [first] = lots[0];
    const area = $('message-text');
    $('message-title').textContent = 'Message to ' + first.supplier.name;
    area.value = first.supplier.name + ',\n\nwe will refuse ' + (lots.length === 1 ? 'this lot' : 'these ' + lots.length + ' lots') + ' at the dock of ' +
      (first.site.name || first.site.id) + '. Our stores need more than ' + count(advices.minShelfLifeDays, 'day') + ' of shelf life when the truck arrives.\n\n' +
      lots.map(([a, l]) => '- Lot ' + l.lotNumber + ', ' + l.name + ', ' + count(l.quantity, 'unit') + ', expires ' + day(l.expiryDate) + ': ' + count(l.daysLeftAtArrival, 'day') + ' left on arrival ' +
        day(a.expectedArrival) + (a.overdueDays > 0 ? ' (due ' + day(a.estimatedArrival) + ')' : '') + '. Delivery note ' + a.id + '.').join('\n') +
      '\n\nPlease tell us what should happen to ' + (lots.length === 1 ? 'it' : 'them') + ', and when you can send later lots.';
    area.style.height = 'auto';
    area.style.height = area.scrollHeight + 4 + 'px';
  }

  function showRefused() {
    const lots = [];
    for (const a of advices.items.filter(chosen)) {
      for (const l of a.lots) if (l.verdict === 'refuse') lots.push([a, l]);
    }
    showMessage(lots);
    $('refuse').innerHTML = lots.map(([a, l]) => '<tr><td class="nowrap">' + arrives(a) + '</td><td>' + html(a.supplier.name) + '</td>' +
      '<td class="mono">' + html(l.lotNumber) + '</td><td>' + product(l.name) + '</td><td class="num">' + num(l.quantity) + '</td><td class="num">' + amount(l.value, l.currency) + '</td>' +
      '<td class="nowrap">' + html(day(l.expiryDate)) + '</td><td class="num">' + num(l.daysLeftAtArrival) + '</td>' +
      '<td class="nowrap">' + issueLink(l.issueUid, 'open issue') + '</td></tr>').join('') || '<tr><td colspan="9">No lot to refuse.</td></tr>';
    const s = $('supplier').value ? suppliers.items.find((x) => x.supplierId === $('supplier').value) : suppliers.summary;
    $('refuse-total').innerHTML = lots.length && s ? '<tr><td colspan="4">' + count(lots.length, 'lot') + '</td><td class="num">' + num(s.refusedUnits) + '</td>' +
      '<td class="num">' + amount(s.refusedValue, s.currency) + '</td><td colspan="3"></td></tr>' : '';
  }

  function supplierCells(s) {
    return '<td class="num">' + share(s.onTime, s.deliveries) + '</td><td class="num">' + num(s.onTime) + ' of ' + num(s.deliveries) + '</td><td class="num">' + num(s.shipmentsInTransit) +
      '</td><td class="num">' + num(s.overdueShipments) + '</td><td class="num">' + num(s.refusedLots) + '</td><td class="num">' + num(s.refusedUnits) + '</td><td class="num">' + amount(s.refusedValue, s.currency) + '</td>';
  }

  function showSuppliers() {
    $('suppliers').innerHTML = suppliers.items.map((s) => '<tr' + (s.supplierId === $('supplier').value ? ' class="chosen"' : '') + '><td><button type="button" class="link" data-supplier="' +
      html(s.supplierId) + '">' + html(s.name) + '</button></td>' + supplierCells(s) + '</tr>').join('');
    $('suppliers-total').innerHTML = '<tr><td>All suppliers</td>' + supplierCells(suppliers.summary) + '</tr>';
  }

  /** Each shipment row opens a full-width row with the lots of its despatch advice. */
  function showShipments() {
    $('shipments').innerHTML = advices.items.filter(chosen).map((a, i) => {
      const used = a.lots.reduce((t, l) => t + (l.plan ? l.plan.usedByPlan : 0), 0);
      const late = a.lots.reduce((t, l) => t + (l.plan ? l.plan.atRisk : 0), 0);
      return '<tr><td class="nowrap">' + arrives(a) + '</td><td>' + html(a.supplier.name) + '</td><td>' + timing(a) + '</td>' +
        '<td><button type="button" class="link" data-lots="lots-' + i + '" aria-expanded="false">' + html(a.id) + '</button></td>' +
        '<td class="num">' + a.summary.acceptedLots + (a.summary.refusedLots ? ' <span class="sev sev1">' + a.summary.refusedLots + ' refuse</span>' : '') + '</td>' +
        '<td class="num">' + num(a.summary.units) + '</td><td class="num">' + num(used) + '</td><td class="num">' + (late ? num(late) : '') + '</td></tr>' +
        '<tr id="lots-' + i + '" class="lots" hidden><td colspan="8">' + lotsTable(a) + '<p class="hint">' + documentLink(a) + ' (UBL document as received)</p></td></tr>';
    }).join('') || '<tr><td colspan="8">No delivery note received.</td></tr>';
  }

  function showAll() {
    $('copied').textContent = 'Send it before the truck arrives. Nothing is sent from here.';
    const currency = advices.summary.currency;
    for (const head of document.querySelectorAll('th.value')) head.textContent = currency && currency !== 'mixed' ? 'Value (' + currency + ')' : 'Value';
    showRefused();
    showSuppliers();
    showShipments();
  }

  async function load() {
    $('error').hidden = true;
    try {
      const [page, risk, perSupplier] = await Promise.all([api('despatch-advices?limit=500' + rule()), api('expiry-risk?limit=1' + rule()), api('suppliers?limit=500' + rule())]);
      advices = page;
      suppliers = perSupplier;
      const before = $('supplier').value;
      $('supplier').innerHTML = '<option value="">every supplier</option>' + [...suppliers.items].sort((a, b) => a.name.localeCompare(b.name))
        .map((s) => '<option value="' + html(s.supplierId) + '">' + html(s.name) + '</option>').join('');
      $('supplier').value = before;
      showSummary(page.summary, risk.summary.incoming);
      showAll();
    } catch (e) {
      showError('error', e);
    }
  }

  function showCheck(a, title) {
    $('checked').innerHTML = '<h2>' + html(title) + '</h2><p class="' + (a.summary.refusedLots ? 'notice' : 'success') + '">' +
      html(a.supplier.name || a.supplier.id) + ', shipment ' + html(a.shipmentId.slice(0, 8)) + ', arrives ' + html(day(a.expectedArrival)) +
      (a.overdueDays > 0 ? ' (' + count(a.overdueDays, 'day') + ' overdue)' : '') + ': ' + count(a.summary.acceptedLots, 'lot') + ' to accept, ' + num(a.summary.refusedLots) + ' to refuse.</p>' +
      lotsTable(a);
  }

  async function submit(dryRun) {
    $('error').hidden = true;
    try {
      const text = $('document').value.trim();
      if (!text) throw new Error('Paste a delivery note or choose a file first.');
      const a = await api('despatch-advices' + (dryRun ? '?dryRun=true' : ''), { method: 'POST', body: text, contentType: 'application/xml' });
      showCheck(a, dryRun ? 'Checked (not stored)' : 'Received: ' + a.received);
      if (!dryRun) await load();
    } catch (e) {
      // the message also goes next to the form, which sits far below the top of the page
      showError('error', e);
      $('checked').innerHTML = '<p class="error">' + html($('error').textContent) + '</p>';
    }
  }

  $('shipments').addEventListener('click', (event) => {
    const button = event.target.closest('button[data-lots]');
    if (!button) return;
    const row = $(button.dataset.lots);
    row.hidden = !row.hidden;
    button.setAttribute('aria-expanded', String(!row.hidden));
  });
  $('suppliers').addEventListener('click', (event) => {
    const button = event.target.closest('button[data-supplier]');
    if (!button) return;
    $('supplier').value = $('supplier').value === button.dataset.supplier ? '' : button.dataset.supplier;
    showAll();
  });
  $('supplier').addEventListener('change', () => { if (suppliers) showAll(); });
  $('copy').addEventListener('click', async () => {
    $('message-text').select();
    try { await navigator.clipboard.writeText($('message-text').value); } catch (e) { document.execCommand('copy'); }
    $('copied').textContent = 'Copied.';
  });
  $('minDays').addEventListener('change', load);
  $('rule').addEventListener('submit', (event) => event.preventDefault());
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
