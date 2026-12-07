// FEFO Picker pages: helpers shared by every page. The pages call the REST API of the same web
// application, so the browser's one login covers them.
'use strict';

const FEFO = (() => {
  const base = new URL('../api/v1/', window.location.href).pathname;
  const numberFormat = new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 });

  /** Call the API; resolves with the JSON body, rejects with an Error carrying status and body.
   *  options: method, body (an object is sent as JSON), contentType (for a text body, e.g. application/xml). */
  async function api(path, options = {}) {
    const init = { method: options.method || 'GET', credentials: 'same-origin', headers: { Accept: 'application/json' } };
    if (options.body !== undefined) {
      init.body = typeof options.body === 'string' ? options.body : JSON.stringify(options.body);
      init.headers['Content-Type'] = options.contentType || 'application/json';
    }
    const response = await fetch(base + path, init);
    let body = null;
    try { body = await response.json(); } catch (e) { body = null; }
    if (!response.ok) {
      const message = body && body.error ? body.error.message : response.status + ' ' + response.statusText;
      const error = new Error(message);
      error.status = response.status;
      error.body = body;
      throw error;
    }
    return body;
  }

  const num = (n) => (n === null || n === undefined || n === '' ? '' : numberFormat.format(Number(n)));
  const pct = (n) => (n === null || n === undefined ? '' : Number(n).toFixed(2) + ' %');
  /** 2027-01-11 -> Jan 11 */
  const day = (iso) => {
    if (!iso) return '';
    const d = new Date(iso.slice(0, 10) + 'T12:00:00Z');
    return d.toLocaleDateString('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
  };
  const daysLeft = (n) => {
    if (n === null || n === undefined) return 'no expiration date';
    if (n === 0) return 'expires today';
    if (n < 0) return 'expired ' + -n + (n === -1 ? ' day ago' : ' days ago');
    return n + (n === 1 ? ' day left' : ' days left');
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
      box.textContent = 'as of ' + info.date + (info.setting === 'today' ? ' (today)' : '');
      return info;
    } catch (e) {
      box.textContent = 'as-of date unavailable';
      return null;
    }
  }

  return { api, base, num, pct, day, daysLeft, html, $, showError, asOfChip };
})();
