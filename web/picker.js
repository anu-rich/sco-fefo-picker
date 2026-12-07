// Picker page: product + quantity -> POST /pick-plans -> the lots to take, in FEFO order.
'use strict';

(() => {
  const { api, num, day, daysLeft, html, $, showError } = FEFO;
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

  /** The item a typed text means: exact id, else the only id or name containing it. */
  function resolve(text) {
    const t = text.trim().toUpperCase();
    if (!t) return { matches: [] };
    const exact = items.find((i) => i.productId.toUpperCase() === t);
    if (exact) return { item: exact };
    const matches = items.filter((i) => i.productId.toUpperCase().includes(t) || i.name.toUpperCase().includes(t));
    return matches.length === 1 ? { item: matches[0] } : { matches };
  }

  function pickCard(p, withName = true) {
    return '<div class="pick"><div class="qty">' + num(p.quantity) + '</div>' +
      '<div class="what">' + (withName ? html(p.name) + ' &middot; ' : '') + 'lot <span class="lot">' + html(p.lot) + '</span></div>' +
      '<div class="meta">expires ' + html(day(p.expirationDate)) + ', ' + html(daysLeft(p.daysLeft)) +
      ' &middot; lot keeps ' + num(p.lotRemaining) + '</div></div>';
  }

  async function skippedLots(productId) {
    try {
      const page = await api('items/' + encodeURIComponent(productId) + '/lots?pickable=no&limit=50');
      const rows = page.items.filter((l) => l.skipReason !== 'noStock');
      if (!rows.length) return '';
      return '<details><summary>' + rows.length + ' older lot(s) of ' + html(page.item.name) + ' not picked</summary><div class="table-wrap"><table><thead><tr>' +
        '<th>Lot</th><th class="num">Units</th><th>Expires</th><th>Why not</th></tr></thead><tbody>' +
        rows.map((l) => '<tr><td class="mono">' + html(l.lot) + '</td><td class="num">' + num(l.available) + '</td><td>' + html(day(l.expirationDate)) +
          '</td><td>' + (l.skipReason === 'expired' ? 'expired' : 'too soon to ship (' + html(daysLeft(l.daysLeft)) + ')') + '</td></tr>').join('') +
        '</tbody></table></div></details>';
    } catch (e) {
      return '';
    }
  }

  async function plan(item, quantity) {
    const result = $('result');
    result.innerHTML = '<p class="hint">Planning...</p>';
    const plan = await api('pick-plans', { method: 'POST', body: { lines: [{ productId: item.productId, quantity }] } });
    const line = plan.lines[0];
    let out = '<h2>' + html(line.name) + ' &times; ' + num(quantity) + '</h2>';
    if (plan.status === 'complete') {
      out += '<p class="success">' + (plan.picks.length === 1 ? html(plan.picks[0].instruction) : 'Take ' + plan.picks.length + ' picks from ' + plan.totals.lots + ' lots, oldest first.') + '</p>';
    } else if (plan.status === 'partial') {
      out += '<p class="notice">Only ' + num(plan.totals.allocatedUnits) + ' of ' + num(plan.totals.requestedUnits) + ' units can be picked: ' + num(plan.totals.shortUnits) + ' short.' +
        (line.kind === 'kit' ? ' The parts allow ' + num(line.buildable) + ' complete kits.' : '') + '</p>';
    } else {
      out += '<p class="error">Nothing can be picked: every lot with stock is expired or expires within ' + plan.minShelfLifeDays + ' days.</p>';
    }
    if (line.kind === 'kit') {
      for (const c of line.components) {
        out += '<h2>' + html(c.name) + ' <span class="chip">' + num(c.required) + ' needed</span></h2>';
        out += plan.picks.filter((p) => p.productId === c.productId).map((p) => pickCard(p, false)).join('');
        if (c.short > 0) out += '<div class="pick short"><div class="qty">' + num(c.short) + '</div><div class="what">short</div><div class="meta">no pickable lot left</div></div>';
      }
    } else {
      out += plan.picks.map((p) => pickCard(p)).join('');
      out += await skippedLots(line.productId);
    }
    out += '<p class="hint">Rule: never a lot that is expired or expires within ' + plan.minShelfLifeDays + ' days of ' + html(plan.asOf) + '; oldest expiry first.</p>';
    result.innerHTML = out;
  }

  $('form').addEventListener('submit', async (event) => {
    event.preventDefault();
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
  loadItems();
})();
