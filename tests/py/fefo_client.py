"""HTTP client and OpenAPI response checker for the FEFO Picker tests. Standard library only.

Settings: BASE_URL (default http://localhost:52773), IRIS_USER (superuser), IRIS_PASSWORD (SYS).
"""
import base64
import json
import os
import re
import urllib.error
import urllib.request

BASE = os.environ.get('BASE_URL', 'http://localhost:52773').rstrip('/')
USER = os.environ.get('IRIS_USER', 'superuser')
PASSWORD = os.environ.get('IRIS_PASSWORD', 'SYS')
APP = BASE + '/fefo'
API = APP + '/api/v1'
SCO = BASE + '/api/SC'


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def call(method, url, body=None, auth=True, headers=None, raw=None, follow=True):
    """Return (status, headers, parsed JSON or text). raw: bytes sent as they are."""
    data = raw if raw is not None else (json.dumps(body).encode() if body is not None else None)
    request = urllib.request.Request(url, data=data, method=method)
    if data is not None and not (headers and 'Content-Type' in headers):
        request.add_header('Content-Type', 'application/json')
    for name, value in (headers or {}).items():
        request.add_header(name, value)
    if auth:
        token = base64.b64encode(f'{USER}:{PASSWORD}'.encode()).decode()
        request.add_header('Authorization', 'Basic ' + token)
    opener = urllib.request.build_opener() if follow else urllib.request.build_opener(NoRedirect)
    try:
        with opener.open(request, timeout=300) as response:
            status, response_headers, content = response.status, response.headers, response.read()
    except urllib.error.HTTPError as error:
        status, response_headers, content = error.code, error.headers, error.read()
    text = content.decode('utf-8', 'replace')
    try:
        return status, response_headers, json.loads(text)
    except ValueError:
        return status, response_headers, text


def get(path, **params):
    """GET an API path with query parameters; returns (status, headers, body)."""
    query = '&'.join(f'{k}={v}' for k, v in params.items() if v is not None)
    return call('GET', API + path + ('?' + query if query else ''))


def all_pages(path, limit=500, **params):
    """Every item of a paginated list, following page.nextOffset; also returns the first reply."""
    items, offset, first = [], 0, None
    while True:
        status, _, body = get(path, limit=limit, offset=offset, **params)
        assert status == 200, (status, body)
        first = first or body
        items.extend(body['items'])
        if body['page']['nextOffset'] is None:
            return items, first
        offset = body['page']['nextOffset']


_DOCUMENT = None


def document():
    global _DOCUMENT
    if _DOCUMENT is None:
        status, _, body = call('GET', API + '/openapi.json')
        assert status == 200, (status, body)
        _DOCUMENT = body
    return _DOCUMENT


def resolve(doc, node):
    """Follow #/... references."""
    hops = 0
    while isinstance(node, dict) and '$ref' in node and hops < 10:
        target = doc
        for key in node['$ref'].lstrip('#/').split('/'):
            target = target[key]
        node, hops = target, hops + 1
    return node


DATE = re.compile(r'^\d{4}-\d{2}-\d{2}$')


def problems(doc, schema, value, where='$'):
    """Ways in which value breaks schema (a JSON Schema subset, as OpenAPI 2.0 uses it)."""
    schema = resolve(doc, schema)
    if not isinstance(schema, dict):
        return []
    if value is None:
        return [] if schema.get('x-nullable') or 'type' not in schema else [f'{where}: null']
    kind = schema.get('type')
    checks = {
        'object': lambda v: isinstance(v, dict),
        'array': lambda v: isinstance(v, list),
        'string': lambda v: isinstance(v, str),
        'boolean': lambda v: isinstance(v, bool),
        'number': lambda v: isinstance(v, (int, float)) and not isinstance(v, bool),
        'integer': lambda v: isinstance(v, int) and not isinstance(v, bool) or (isinstance(v, float) and v.is_integer()),
    }
    if kind in checks and not checks[kind](value):
        return [f'{where}: expected {kind}, got {type(value).__name__} {value!r:.60}']
    found = []
    if 'enum' in schema and value not in schema['enum']:
        found.append(f'{where}: {value!r} not in {schema["enum"]}')
    if kind == 'string' and schema.get('format') == 'date' and not DATE.match(value):
        found.append(f'{where}: {value!r} is not a date')
    if kind == 'object':
        for name in schema.get('required', []):
            if name not in value:
                found.append(f'{where}.{name}: missing')
        properties = schema.get('properties', {})
        for name, child in value.items():
            if name in properties:
                found.extend(problems(doc, properties[name], child, f'{where}.{name}'))
            elif isinstance(schema.get('additionalProperties'), dict):
                found.extend(problems(doc, schema['additionalProperties'], child, f'{where}.{name}'))
            elif schema.get('additionalProperties') is False:
                found.append(f'{where}.{name}: not allowed')
    if kind == 'array' and 'items' in schema:
        for i, child in enumerate(value):
            found.extend(problems(doc, schema['items'], child, f'{where}[{i}]'))
    return found


def response_schema(doc, method, template, status):
    """The schema the contract declares for an operation's response with this status."""
    responses = doc['paths'][template][method.lower()]['responses']
    response = resolve(doc, responses.get(str(status)) or responses.get('default'))
    return response.get('schema') if response else None
