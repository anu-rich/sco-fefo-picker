// Home page: GET /today (what to do today, in four answers) and the stock by expiry.
'use strict';

(() => {
  const { api, num, count, share, html, $, showError } = FEFO;
  const LINK = { refuse: 'See the lots', pull: 'See the lots', lastDays: 'See the lots', order: 'See the parts' };

  async function answers() {
    const today = await api('today');
    $('answers').innerHTML = today.answers.map((a, i) => '<li class="' + (i === 0 ? 'first' : '') + (a.units ? '' : ' done') + '"><a href="' + html(a.page) + '">' +
      '<span class="text"><strong class="title" id="t-' + html(a.id) + '">' + html(a.title) + '</strong><span class="detail">' + html(a.detail) + '</span></span>' +
      '<span class="go">' + html(LINK[a.id] || 'Open') + '</span></a></li>').join('');
  }

  async function stock() {
    const [expiry, risk] = await Promise.all([api('inventory/expiry'), api('expiry-risk?limit=1')]);
    for (const [id, status] of [['t-expiring', 'TooSoonToShip'], ['t-expired', 'Expired'], ['t-ok', 'OkToShip']]) {
      $(id).textContent = share(expiry.units[status], expiry.unitsInStock);
      $(id + '-note').textContent = count(expiry.units[status], 'unit') + ' in ' + count(expiry.lots[status], 'lot');
    }
    const s = risk.summary;
    $('t-risk').textContent = share(s.unitsAtRisk, s.unitsInStock);
    $('t-risk-note').textContent = num(s.unitsAtRisk) + ' of ' + count(s.unitsInStock, 'unit') + '; ' + num(s.byReason.notUsedInTime.units) + ' of them sit in lots that can still ship today';
  }

  FEFO.asOfChip();
  answers().catch((e) => showError('error', e));
  stock().catch((e) => showError('error', e));
})();
