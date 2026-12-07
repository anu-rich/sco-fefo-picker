// API console: builds a form for every operation of the OpenAPI document and sends the requests.
'use strict';

(() => {
  const { html, $, showError } = FEFO;
  let doc = null;

  function resolve(node) {
    let hops = 0;
    while (node && node.$ref && hops < 10) {
      node = node.$ref.replace(/^#\//, '').split('/').reduce((n, key) => (n ? n[key] : undefined), doc);
      hops += 1;
    }
    return node;
  }

  /** An example body for a schema: its example, or a skeleton with the required fields. */
  function example(schema) {
    schema = resolve(schema);
    if (!schema) return null;
    if (schema.example !== undefined) return schema.example;
    if (schema.type === 'object') {
      const out = {};
      for (const name of schema.required || []) out[name] = example((schema.properties || {})[name]);
      return out;
    }
    if (schema.type === 'array') return [example(schema.items)];
    if (schema.enum) return schema.enum[0];
    if (schema.default !== undefined) return schema.default;
    return { string: '', integer: 1, number: 1, boolean: true }[schema.type] ?? null;
  }

  function field(opId, p) {
    const id = opId + '-' + p.name;
    const hint = [p.type, p.enum ? 'one of ' + p.enum.join(', ') : '', p.default !== undefined ? 'default ' + p.default : '',
      p.minimum !== undefined ? 'min ' + p.minimum : '', p.maximum !== undefined ? 'max ' + p.maximum : ''].filter(Boolean).join(', ');
    const preset = p.name === 'id' ? 'PART003' : '';
    return '<div><label for="' + html(id) + '">' + html(p.name) + (p.required ? ' *' : '') + ' <span class="hint">' + html(p.in) + '</span></label>' +
      '<input id="' + html(id) + '" data-name="' + html(p.name) + '" data-in="' + html(p.in) + '" value="' + html(preset) + '" placeholder="' + html(hint) + '">' +
      (p.description ? '<div class="hint">' + html(p.description) + '</div>' : '') + '</div>';
  }

  function operation(path, verb, op) {
    const params = (op.parameters || []).filter((p) => p.in !== 'body');
    const body = (op.parameters || []).find((p) => p.in === 'body');
    let out = '<details class="op"><summary><span class="verb ' + verb + '">' + verb.toUpperCase() + '</span><span class="path">' + html(path) +
      '</span><span class="hint">' + html(op.summary || '') + '</span></summary><div class="body">';
    if (op.description) out += '<p class="hint">' + html(op.description) + '</p>';
    out += '<form class="stack" data-path="' + html(path) + '" data-verb="' + verb + '">' + params.map((p) => field(op.operationId, p)).join('');
    if (body) out += '<div><label>Body (application/json)</label><textarea rows="6" spellcheck="false">' + html(JSON.stringify(example(body.schema), null, 2)) + '</textarea></div>';
    out += '<button type="submit">Send</button><div class="answer"></div></form></div></details>';
    return out;
  }

  async function send(form) {
    let path = form.dataset.path;
    const verb = form.dataset.verb.toUpperCase();
    const query = new URLSearchParams();
    for (const input of form.querySelectorAll('input[data-name]')) {
      const value = input.value.trim();
      if (!value) continue;
      if (input.dataset.in === 'path') path = path.replace('{' + input.dataset.name + '}', encodeURIComponent(value));
      else query.set(input.dataset.name, value);
    }
    const url = doc.basePath + path + (query.toString() ? '?' + query : '');
    const init = { method: verb, credentials: 'same-origin', headers: { Accept: 'application/json' } };
    const textarea = form.querySelector('textarea');
    let curl = 'curl -u superuser:SYS';
    if (verb !== 'GET') curl += ' -X ' + verb;
    if (textarea) {
      init.body = textarea.value;
      init.headers['Content-Type'] = 'application/json';
      curl += " -H 'Content-Type: application/json' -d '" + textarea.value.replace(/\s+/g, ' ').replace(/'/g, "'\\''") + "'";
    }
    curl += " '" + window.location.origin + url + "'";
    const answer = form.querySelector('.answer');
    answer.innerHTML = '<p class="hint">Sending...</p>';
    const started = performance.now();
    const response = await fetch(url, init);
    const ms = Math.round(performance.now() - started);
    const text = await response.text();
    let shown = text;
    try { shown = JSON.stringify(JSON.parse(text), null, 2); } catch (e) { /* not JSON */ }
    const link = response.headers.get('Link');
    answer.innerHTML = '<p><strong>' + response.status + ' ' + html(response.statusText) + '</strong> <span class="hint">' + ms + ' ms</span>' +
      (link ? '<br><span class="hint">Link: ' + html(link) + '</span>' : '') + '</p><pre>' + html(shown) + '</pre><p class="hint">curl</p><pre>' + html(curl) + '</pre>';
  }

  async function start() {
    FEFO.asOfChip();
    try {
      doc = await FEFO.api('openapi.json');
    } catch (e) {
      $('ops').textContent = '';
      showError('error', e);
      return;
    }
    $('base').textContent = doc.basePath;
    const byTag = {};
    for (const [path, item] of Object.entries(doc.paths)) {
      for (const [verb, op] of Object.entries(item)) {
        const tag = (op.tags && op.tags[0]) || 'Other';
        (byTag[tag] = byTag[tag] || []).push(operation(path, verb, op));
      }
    }
    const order = (doc.tags || []).map((t) => t.name);
    $('ops').innerHTML = Object.keys(byTag).sort((a, b) => order.indexOf(a) - order.indexOf(b))
      .map((tag) => '<h2>' + html(tag) + '</h2>' + byTag[tag].join('')).join('');
    $('ops').addEventListener('submit', (event) => {
      event.preventDefault();
      send(event.target).catch((e) => { event.target.querySelector('.answer').textContent = String(e); });
    });
  }

  start();
})();
