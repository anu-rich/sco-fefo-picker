"""The contest dataset for the tests.

The repository does not ship the contest CSV files. The application downloads them at setup from the pinned
commit named in data/contest/manifest.json, and so do the tests: ensure() downloads every file that is missing
or differs into data/contest/ (ignored by git) and checks each one against the manifest's SHA-256 sum.
Standard library only.

    python3 tests/py/contest_data.py      download the files now and print the folder
"""
import hashlib
import json
import os
import urllib.request

FOLDER = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..', 'data', 'contest'))
_ready = False


def manifest():
    """data/contest/manifest.json: repository, commit, base URL and the files with their bytes and SHA-256."""
    with open(os.path.join(FOLDER, 'manifest.json'), encoding='utf-8') as f:
        return json.load(f)


def sha256(path):
    digest = hashlib.sha256()
    with open(path, 'rb') as f:
        for block in iter(lambda: f.read(1 << 16), b''):
            digest.update(block)
    return digest.hexdigest()


def ensure():
    """The folder holding the 17 contest CSV files, downloading the ones that are missing or differ."""
    global _ready
    if _ready:
        return FOLDER
    info = manifest()
    for entry in info['files']:
        path = os.path.join(FOLDER, entry['name'])
        if os.path.exists(path) and sha256(path) == entry['sha256']:
            continue
        url = info['baseUrl'] + entry['name']
        request = urllib.request.Request(url, headers={'User-Agent': 'sco-fefo-picker-tests'})
        with urllib.request.urlopen(request, timeout=120) as response:
            data = response.read()
        digest = hashlib.sha256(data).hexdigest()
        if digest != entry['sha256']:
            raise RuntimeError(f'{url}: SHA-256 {digest} differs from the pinned {entry["sha256"]}')
        partial = path + '.part'
        with open(partial, 'wb') as f:
            f.write(data)
        os.replace(partial, path)
    _ready = True
    return FOLDER


if __name__ == '__main__':
    print(ensure())
