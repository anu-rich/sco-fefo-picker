// FEFO Picker pages: helpers shared by every page. The pages call the REST API of the same web
// application, so the browser's one login covers them.
'use strict';

const FEFO = (() => {
  const base = new URL('../api/v1/', window.location.href).pathname;
  const numberFormat = new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 });
  // the as-of date of the figures on the page: every answer of the API carries it
  let asOf = null;

  /** Call the API; resolves with the JSON body, rejects with an Error carrying status and body.
   *  options: method, body (an object is sent as JSON), contentType (for a text body, e.g. application/xml). */
  async function api(path, options = {}) {
    const init = { method: options.method || 'GET', credentials: 'same-origin', headers: { Accept: 'application/json' } };
    if (options.body !== undefined) {
      init.body = typeof options.body === 'string' ? options.body : JSON.stringify(options.body);
      init.headers['Content-Type'] = options.contentType || 'application/json';
    }
    const response = await fetch(path.startsWith('/') ? path : base + path, init);
    let body = null;
    try { body = await response.json(); } catch (e) { body = null; }
    if (!response.ok) {
      const message = body && body.error ? body.error.message : response.status + ' ' + response.statusText;
      const error = new Error(message);
      error.status = response.status;
      error.body = body;
      throw error;
    }
    if (body && body.asOf) asOf = body.asOf;
    return body;
  }

  const num = (n) => (n === null || n === undefined || n === '' ? '' : numberFormat.format(Number(n)));
  /** 1 lot, 17 lots */
  const count = (n, word) => num(n) + ' ' + word + (Number(n) === 1 ? '' : 's');
  /** A share with one decimal, from the figures themselves: share(64569, 122783) -> 52.6% */
  const share = (part, whole) => (whole ? (100 * part / whole).toFixed(1) + '%' : '');
  /** USD 20,706; empty without a price or with several currencies. */
  const money = (value, currency) => (value === null || value === undefined || !currency || currency === 'mixed' ? '' :
    currency + ' ' + Math.round(value).toLocaleString('en-US'));
  const dateOf = (iso) => new Date(iso.slice(0, 10) + 'T12:00:00Z');
  /** 2027-01-11 -> Jan 11; with the year when it is more than 300 days from the as-of date: Jan 14, 2028 */
  const day = (iso) => {
    if (!iso) return '';
    const far = asOf && Math.abs(dateOf(iso) - dateOf(asOf)) > 300 * 86400000;
    return dateOf(iso).toLocaleDateString('en-US', { month: 'short', day: 'numeric', year: far ? 'numeric' : undefined, timeZone: 'UTC' });
  };
  /** 2026-12-11 -> Friday, December 11, 2026 */
  const longDay = (iso) => dateOf(iso).toLocaleDateString('en-US', { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
  const daysLeft = (n) => {
    if (n === null || n === undefined) return 'no expiration date';
    if (n === 0) return 'expires today';
    if (n < 0) return 'expired ' + count(-n, 'day') + ' ago';
    return count(n, 'day') + ' left';
  };
  const html = (s) => String(s === null || s === undefined ? '' : s)
    .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
  const $ = (id) => document.getElementById(id);

  function showError(target, error) {
    const box = typeof target === 'string' ? $(target) : target;
    if (!box) return;
    let text = error && error.message ? error.message : String(error);
    const details = error && error.body && error.body.error && error.body.error.details;
    if (details && details.length) text += ' (' + details.map((d) => (d.name || d.pointer || '') + ' ' + d.message).join('; ') + ')';
    box.textContent = text;
    box.hidden = false;
  }

  /** Fill the as-of chip of the page header. */
  async function asOfChip(id = 'asof') {
    const box = $(id);
    if (!box) return null;
    try {
      const info = await api('as-of');
      box.textContent = 'as of ' + dateOf(info.date).toLocaleDateString('en-US', { weekday: 'short', month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
      box.title = 'Every figure is for this day' + (info.setting === 'today' ? ' (the server\'s date)' : '');
      return info;
    } catch (e) {
      box.textContent = 'as-of date unavailable';
      return null;
    }
  }

  // ---- SCO issues ----

  const issueUrl = (uid) => '/api/SC/scdata/v1/issues/' + encodeURIComponent(uid);

  /** A link to an SCO issue. A click shows the issue in a box on the page; without JavaScript, or opened in a new
   *  tab, the link leads to the record in SCO's Data API. */
  const issueLink = (uid, text) => (uid ? '<a href="' + html(issueUrl(uid)) + '" data-issue="' + html(uid) + '">' + html(text || uid) + '</a>' : '');

  async function showIssue(uid) {
    let box = $('issue-box');
    if (!box) {
      box = document.createElement('dialog');
      box.id = 'issue-box';
      document.body.appendChild(box);
      box.addEventListener('click', (event) => { if (event.target === box || event.target.closest('[data-close]')) box.close(); });
    }
    const shell = (body) => {
      box.innerHTML = '<h2>SCO issue</h2>' + body + '<p class="inline"><a href="' + html(issueUrl(uid)) + '">The record in SCO\'s Data API (JSON)</a>' +
        '<button type="button" class="secondary" data-close>Close</button></p>';
    };
    shell('<p class="hint">Reading it from Supply Chain Orchestrator...</p>');
    box.showModal();
    try {
      const issue = await api(issueUrl(uid));
      const urgency = { 1: '1, act today', 2: '2, this week', 3: '3, plan ahead' }[issue.severity] || issue.severity;
      const about = { ProductInventory: 'inventory lot', SupplyShipment: 'supply shipment' }[issue.impactedObjectType] || issue.impactedObjectType;
      const rows = [['Issue', issue.uid], ['Status', issue.status], ['Severity', urgency], ['About', about + ' ' + issue.impactedObjectId],
        ['Trigger', issue.triggerObjectId]];
      shell('<p class="issue-text">' + html(issue.description) + '</p><dl>' +
        rows.map(([name, value]) => '<dt>' + html(name) + '</dt><dd>' + html(value) + '</dd>').join('') + '</dl>');
    } catch (e) {
      shell('<p class="error">' + html(e.message) + '</p>');
    }
  }

  document.addEventListener('click', (event) => {
    const link = event.target.closest('a[data-issue]');
    if (!link || event.ctrlKey || event.metaKey || event.shiftKey || !window.HTMLDialogElement) return;
    event.preventDefault();
    showIssue(link.dataset.issue);
  });

  return { api, base, num, count, share, money, day, longDay, daysLeft, html, $, showError, asOfChip, issueLink };
})();
