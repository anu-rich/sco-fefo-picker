// Home page: what is too old on the shelf, GET /today (what to do today, in four answers) and the stock by expiry.
'use strict';

(() => {
  const { api, num, count, share, money, html, $, showError } = FEFO;
  const LINK = { refuse: 'See the lots', pull: 'See the lots', lastDays: 'See the lots', order: 'See the parts' };

  async function answers() {
    const today = await api('today');
    $('answers').innerHTML = today.answers.map((a, i) => '<li class="' + (i === 0 ? 'first' : '') + (a.units ? '' : ' done') + '"><a href="' + html(a.page) + '">' +
      '<span class="text"><strong class="title" id="t-' + html(a.id) + '">' + html(a.title) + '</strong><span class="detail">' + html(a.detail) + '</span></span>' +
      '<span class="go">' + html(LINK[a.id] || 'Open') + '</span></a></li>').join('');
  }

  /** The line under the title: the units in stock that no store takes any more. Without such units it stays as it is. */
  function shelf(expiry) {
    const { TooSoonToShip: old, Expired: expired } = expiry.units, worth = money(expiry.value.TooSoonToShip, expiry.currency);
    const text = [];
    if (old) text.push(num(old) + ' of the ' + count(expiry.unitsInStock, 'unit') + ' on the shelf' + (worth ? ', worth ' + worth + ',' : '') + ' are too old to ship to a store.');
    if (expired) text.push(num(expired) + (old ? ' more have expired.' : ' of the ' + count(expiry.unitsInStock, 'unit') + ' on the shelf have expired.'));
    if (text.length) $('shelf').innerHTML = html(text.join(' ')) + ' <a href="risk.html?reason=' + (old ? 'tooSoonToShip' : 'expired') + '">See the lots</a>';
  }

  async function stock() {
    const [expiry, risk] = await Promise.all([api('inventory/expiry'), api('expiry-risk?limit=1')]);
    shelf(expiry);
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
