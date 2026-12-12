// Picker page: product + quantity -> POST /pick-plans -> the lots to take, in FEFO order, and the older lots skipped.
// picker.html?product=...&quantity=... asks right away (the home page opens it like that).
'use strict';

(() => {
  const { api, num, count, day, daysLeft, html, product, $, showError } = FEFO;
  let items = [];

  async function loadItems() {
    try {
      const page = await api('items?limit=500');
      items = page.items;
      $('products').innerHTML = items.map((i) => '<option value="' + html(i.productId) + '">' + html(i.name) + '</option>').join('');
    } catch (e) {
      showError('error', e);
    }
  }

  /** The item a typed text means: the exact id, else the only item whose id and name contain every word of it. */
  function resolve(text) {
    const t = text.trim().toUpperCase();
    if (!t) return { matches: [] };
    const exact = items.find((i) => i.productId.toUpperCase() === t);
    if (exact) return { item: exact };
    const words = t.split(/\s+/);
    const matches = items.filter((i) => words.every((word) => (i.productId + ' ' + i.name).toUpperCase().includes(word)));
    return matches.length === 1 ? { item: matches[0] } : { matches };
  }

  function pickCard(p, withName = true) {
    return '<div class="pick"><div class="qty"><span class="hint">take</span>' + num(p.quantity) + '</div>' +
      '<div class="what">' + (withName ? product(p.name) + '<br>' : '') + 'lot <span class="lot">' + html(p.lot) + '</span></div>' +
      '<div class="meta">expires ' + html(day(p.expirationDate)) + ', ' + html(daysLeft(p.daysLeft)) + '<br>' + count(p.lotRemaining, 'unit') + ' stay in the lot</div></div>';
  }

  /** The lots that expire before the one to take and must stay on the shelf, each with the reason. */
  async function skippedLots(productId) {
    try {
      const page = await api('items/' + encodeURIComponent(productId) + '/lots?pickable=no&limit=50');
      const rows = page.items.filter((l) => l.skipReason !== 'noStock');
      if (!rows.length) return '';
      return '<h2 id="skipped">Skipped: ' + count(rows.length, 'older lot') + '</h2><div class="table-wrap"><table class="skipped"><thead><tr>' +
        '<th>Lot</th><th class="num">Units</th><th>Expires</th><th>Why not</th></tr></thead><tbody>' +
        rows.map((l) => '<tr><td class="mono">' + html(l.lot) + '</td><td class="num">' + num(l.available) + '</td><td class="nowrap">' + html(day(l.expirationDate)) +
          '</td><td>' + (l.skipReason === 'expired' ? 'expired' : 'too old: <span class="nowrap">' + html(daysLeft(l.daysLeft)) + '</span>') + '</td></tr>').join('') +
        '</tbody></table></div>';
    } catch (e) {
      return '';
    }
  }

  async function plan(item, quantity) {
    const result = $('result');
    result.innerHTML = '<p class="hint">Planning...</p>';
    const plan = await api('pick-plans', { method: 'POST', body: { lines: [{ productId: item.productId, quantity }] } });
    const line = plan.lines[0];
    let out = '<h2>' + product(line.name) + ' &times; ' + num(quantity) + '</h2>';
    if (plan.status === 'complete') {
      if (plan.picks.length > 1) out += '<p class="success">' + count(plan.picks.length, 'pick') + ' from ' + count(plan.totals.lots, 'lot') + ', oldest first.</p>';
    } else if (plan.status === 'partial') {
      out += '<p class="notice">Only ' + num(plan.totals.allocatedUnits) + ' of ' + num(plan.totals.requestedUnits) + ' units can be picked: ' + num(plan.totals.shortUnits) + ' short.' +
        (line.kind === 'kit' ? ' The parts allow ' + num(line.buildable) + ' complete kits.' : '') + '</p>';
    } else {
      out += '<p class="error">Nothing can be picked: every lot with stock is expired or expires within ' + plan.minShelfLifeDays + ' days.</p>';
    }
    if (line.kind === 'kit') {
      for (const c of line.components) {
        out += '<h2>' + product(c.name) + ' <span class="chip">' + num(c.required) + ' needed</span></h2>';
        out += plan.picks.filter((p) => p.productId === c.productId).map((p) => pickCard(p, false)).join('');
        if (c.short > 0) out += '<div class="pick short"><div class="qty">' + num(c.short) + '</div><div class="what">short</div><div class="meta">no pickable lot left</div></div>';
      }
    } else {
      out += plan.picks.map((p) => pickCard(p)).join('');
      out += await skippedLots(line.productId);
    }
    out += '<p class="hint">The rule: oldest expiry first, but never a lot that is expired or has ' + count(plan.minShelfLifeDays, 'day') + ' or fewer left: too old to ship.</p>';
    result.innerHTML = out;
  }

  $('form').addEventListener('submit', async (event) => {
    event.preventDefault();
    if (document.activeElement) document.activeElement.blur(); // a handheld's keyboard makes room for the answer
    $('error').hidden = true;
    $('choices').hidden = true;
    const quantity = parseInt($('quantity').value, 10);
    const found = resolve($('product').value);
    if (!found.item) {
      $('result').innerHTML = '';
      if (!found.matches.length) {
        showError('error', new Error('No product matches "' + $('product').value + '".'));
        return;
      }
      const box = $('choices');
      box.innerHTML = '<p class="hint">Which one?</p>' + found.matches.map((i) =>
        '<button type="button" class="secondary" data-id="' + html(i.productId) + '" style="display:block;width:100%;margin:0 0 0.4rem;text-align:left">' +
        html(i.productId) + ' &middot; ' + html(i.name) + '</button>').join('');
      box.hidden = false;
      return;
    }
    $('product').value = found.item.productId;
    try {
      await plan(found.item, quantity);
    } catch (e) {
      $('result').innerHTML = '';
      showError('error', e);
    }
  });

  $('choices').addEventListener('click', (event) => {
    const id = event.target.getAttribute('data-id');
    if (!id) return;
    $('product').value = id;
    $('form').requestSubmit();
  });

  // Camera scanning where the browser can read barcodes (BarcodeDetector); scanners that type work everywhere.
  if ('BarcodeDetector' in window && navigator.mediaDevices && window.isSecureContext) {
    const button = $('scan');
    button.hidden = false;
    button.addEventListener('click', async () => {
      const video = $('camera');
      let stream;
      try {
        stream = await navigator.mediaDevices.getUserMedia({ video: { facingMode: 'environment' } });
      } catch (e) {
        showError('error', new Error('The camera is not available: ' + e.message));
        return;
      }
      video.srcObject = stream;
      video.hidden = false;
      await video.play();
      const detector = new window.BarcodeDetector();
      const stop = () => { stream.getTracks().forEach((t) => t.stop()); video.hidden = true; };
      const started = Date.now();
      const look = async () => {
        try {
          const codes = await detector.detect(video);
          if (codes.length) {
            stop();
            $('product').value = codes[0].rawValue.trim();
            $('quantity').focus();
            return;
          }
        } catch (e) { /* keep looking */ }
        if (Date.now() - started > 20000) { stop(); return; }
        requestAnimationFrame(look);
      };
      look();
    });
  }

  FEFO.asOfChip();
  loadItems().then(() => {
    const wanted = new URLSearchParams(window.location.search);
    if (!wanted.get('product')) return;
    $('product').value = wanted.get('product');
    if (/^[1-9]\d*$/.test(wanted.get('quantity') || '')) $('quantity').value = wanted.get('quantity');
    $('form').requestSubmit();
  });
})();
