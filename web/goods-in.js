// Goods-in page: GET /despatch-advices (every received UBL despatch advice, checked lot by lot), GET /suppliers,
// POST /despatch-advices to check or receive a document. With a supplier chosen, the page shows only its trucks and
// lots and writes the message to send.
//
// Two dates are kept apart: the ETA says when to expect the truck, the promised date is the supplier's word. Only a
// promised date that has passed is held against the supplier.
'use strict';

(() => {
  const { api, num, count, share, money, day, html, product, $, showError, issueLink } = FEFO;
  let advices = null;
  let suppliers = null;

  const rule = () => ($('minDays').value === '21' ? '' : '&minShelfLifeDays=' + encodeURIComponent($('minDays').value));
  const chosen = (a) => !$('supplier').value || a.supplier.id === $('supplier').value;
  /** The figures of the chosen supplier, or of all of them together. */
  const figures = () => suppliers.items.find((s) => s.supplierId === $('supplier').value) || suppliers.summary;

  /** An amount with cents, so that a column adds up. The currency stands in the column's head unless it differs. */
  function amount(value, currency) {
    if (value === null || value === undefined || !currency || currency === 'mixed') return '';
    return (currency === advices.summary.currency ? '' : html(currency) + ' ') + Number(value).toLocaleString('en-US', { minimumFractionDigits: 2, maximumFractionDigits: 2 });
  }

  /** When the truck comes: its ETA, or today once the ETA has passed without delivery. */
  function arrives(a) {
    return html(day(a.expectedArrival)) + (a.overdueDays ? '<br><span class="sev sev2" title="ETA ' + html(day(a.estimatedArrival)) +
      ', not delivered">' + count(a.overdueDays, 'day') + ' past its ETA</span>' : '');
  }

  /** The date the supplier promised, marked when it has passed without delivery. */
  function promised(a) {
    return html(day(a.promisedDelivery)) + (a.daysPastPromised ? '<br><span class="sev sev1">' + count(a.daysPastPromised, 'day') + ' ago</span>' : '');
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

  /** The tiles: the trucks and lots of every supplier, or of the chosen one. */
  function showSummary() {
    const s = figures(), value = money(s.refusedValue, s.currency), lots = advices.items.filter(chosen).flatMap((a) => a.lots);
    const refused = lots.filter((l) => l.verdict === 'refuse'), accepted = lots.filter((l) => l.verdict === 'accept');
    const unused = accepted.filter((l) => l.plan && l.plan.atRisk);
    const units = (list, of) => count(list.reduce((total, l) => total + of(l), 0), 'unit');
    $('s-refuse').textContent = num(refused.length);
    $('s-refuse-note').textContent = !refused.length ? '' : units(refused, (l) => l.quantity) + (value ? ', ' + value + ' at purchase price' : '') + (rule() ? '' : '; each lot is an open SCO issue');
    $('s-shipments').textContent = num(s.shipmentsInTransit);
    $('s-shipments-note').textContent = num(s.overdueShipments) + ' past their ETA, ' + num(s.pastPromisedShipments) + ' past the promised date; ' + count(lots.length, 'lot');
    $('s-accept').textContent = num(accepted.length);
    $('s-accept-note').textContent = units(accepted, (l) => l.quantity) + ' the plan counts from their arrival';
    $('s-late').textContent = num(unused.length);
    $('s-late-note').textContent = !unused.length ? '' : units(unused, (l) => l.plan.atRisk) + ': promote them, or ask for later lots';
  }

  /** What to tell the chosen supplier: the lots to refuse, the trucks past the date it promised, and the question where
   *  the trucks are that are only past their ETA. */
  function showMessage(lots) {
    const trucks = advices.items.filter((a) => chosen(a) && a.incoming);
    const late = trucks.filter((a) => a.daysPastPromised).sort((a, b) => b.daysPastPromised - a.daysPastPromised);
    const expected = trucks.filter((a) => a.overdueDays && !a.daysPastPromised);
    const area = $('message-text'), name = figures().name, text = [name + ','];
    $('message').hidden = !$('supplier').value || !(lots.length || late.length || expected.length);
    if ($('message').hidden) return;
    if (lots.length) {
      const [{ site }] = lots[0], one = lots.length === 1;
      text.push('We will refuse ' + (one ? 'this lot' : 'these ' + lots.length + ' lots') + ' at the dock of ' + (site.name || site.id) + '. Our stores need more than ' +
        count(advices.minShelfLifeDays, 'day') + ' of shelf life when the truck arrives.');
      text.push(lots.map(([a, l]) => '- Lot ' + l.lotNumber + ', ' + l.name + ', ' + count(l.quantity, 'unit') + ', expires ' + day(l.expiryDate) + ': ' + count(Math.max(l.daysLeftAtArrival, 0), 'day') +
        ' left ' + (a.overdueDays ? 'if it arrives today' : 'on arrival ' + day(a.expectedArrival)) + '. Delivery note ' + a.id + '.').join('\n'));
      text.push('Please tell us what should happen to ' + (one ? 'it' : 'them') + ', and when you can send later lots.');
    }
    if (late.length) {
      text.push((late.length === 1 ? 'This truck is' : 'These ' + late.length + ' trucks are') + ' past the date you promised: ' +
        late.map((a) => a.id + ' (' + day(a.promisedDelivery) + ')').join(', ') + '. When will ' + (late.length === 1 ? 'it' : 'they') + ' arrive?');
    }
    if (expected.length) {
      text.push('We expected ' + (expected.length === 1 ? 'this truck' : 'these ' + expected.length + ' trucks') + ' by now: ' +
        expected.map((a) => a.id + ' (' + day(a.estimatedArrival) + ')').join(', ') + '. Where ' + (expected.length === 1 ? 'is it' : 'are they') + '?');
    }
    $('message-title').textContent = 'Message to ' + name;
    area.value = text.join('\n\n');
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
    const s = figures();
    $('refuse-total').innerHTML = lots.length ? '<tr><td colspan="4">' + count(lots.length, 'lot') + '</td><td class="num">' + num(s.refusedUnits) + '</td>' +
      '<td class="num">' + amount(s.refusedValue, s.currency) + '</td><td colspan="3"></td></tr>' : '';
  }

  function supplierCells(s) {
    return '<td class="num">' + share(s.onTime, s.deliveries) + '</td><td class="num">' + num(s.onTime) + ' of ' + num(s.deliveries) + '</td><td class="num">' + num(s.shipmentsInTransit) +
      '</td><td class="num">' + num(s.overdueShipments) + '</td><td class="num">' + num(s.pastPromisedShipments) + '</td><td class="num">' + num(s.refusedLots) + '</td><td class="num">' + num(s.refusedUnits) + '</td><td class="num">' + amount(s.refusedValue, s.currency) + '</td>';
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
      return '<tr><td class="nowrap">' + arrives(a) + '</td><td class="nowrap">' + promised(a) + '</td><td>' + html(a.supplier.name) + '</td>' +
        '<td><button type="button" class="link" data-lots="lots-' + i + '" aria-expanded="false">' + html(a.id) + '</button></td>' +
        '<td class="num">' + a.summary.acceptedLots + (a.summary.refusedLots ? ' <span class="sev sev1">' + a.summary.refusedLots + ' refuse</span>' : '') + '</td>' +
        '<td class="num">' + num(a.summary.units) + '</td><td class="num">' + num(used) + '</td><td class="num">' + (late ? num(late) : '') + '</td></tr>' +
        '<tr id="lots-' + i + '" class="lots" hidden><td colspan="8">' + lotsTable(a) + '<p class="hint">' + (a.requestedDelivery ? 'Requested delivery: ' + html(day(a.requestedDelivery)) + '. ' : '') + documentLink(a) + ' (UBL document as received)</p></td></tr>';
    }).join('') || '<tr><td colspan="8">No delivery note received.</td></tr>';
  }

  function showAll() {
    $('copied').textContent = 'Send it before the truck arrives. Nothing is sent from here.';
    const currency = advices.summary.currency;
    for (const head of document.querySelectorAll('th.value')) head.textContent = currency && currency !== 'mixed' ? 'Value (' + currency + ')' : 'Value';
    showSummary();
    showRefused();
    showSuppliers();
    showShipments();
  }

  async function load() {
    $('error').hidden = true;
    try {
      [advices, suppliers] = await Promise.all([api('despatch-advices?limit=500' + rule()), api('suppliers?limit=500' + rule())]);
      const before = $('supplier').value;
      $('supplier').innerHTML = '<option value="">every supplier</option>' + [...suppliers.items].sort((a, b) => a.name.localeCompare(b.name))
        .map((s) => '<option value="' + html(s.supplierId) + '">' + html(s.name) + '</option>').join('');
      $('supplier').value = before;
      // documents that came with the install, not from a supplier: say whose dates these are
      $('made-up').hidden = !advices.items.some((a) => (a.source || '').startsWith('file:'));
      showAll();
    } catch (e) {
      showError('error', e);
    }
  }

  function showCheck(a, title) {
    $('checked').innerHTML = '<h2>' + html(title) + '</h2><p class="' + (a.summary.refusedLots ? 'notice' : 'success') + '">' +
      html(a.supplier.name || a.supplier.id) + ', shipment ' + html(a.shipmentId.slice(0, 8)) + ', arrives ' + html(day(a.expectedArrival)) +
      (a.overdueDays ? ' (' + count(a.overdueDays, 'day') + ' past its ETA)' : '') + ': ' + count(a.summary.acceptedLots, 'lot') + ' to accept, ' + num(a.summary.refusedLots) + ' to refuse.</p>' +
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
    // the lots and the message are above the table that was clicked; on a phone the message can be taller than the screen
    const target = $('message').hidden ? $('refuse') : $('message');
    target.scrollIntoView({ behavior: 'smooth', block: target.offsetHeight < window.innerHeight ? 'center' : 'start' });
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
