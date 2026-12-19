"""Bundle the Zig launcher, kit assets and browser sketches into one offline file."""

import base64
import json
from pathlib import Path
import sys


def encode(path):
    return base64.b64encode(path.read_bytes()).decode('ascii')


def palette(path):
    roles = {}
    for line in path.read_text(encoding='utf-8').splitlines():
        if '=' in line:
            key, value = line.split('=', 1)
            roles[key.strip()] = value.strip()
    return roles


def main():
    wasm, font, licence, default, orange, template, *scripts, output = map(Path, sys.argv[1:])
    assets = {
        'wasm': encode(wasm),
        'font': encode(font),
        'themes': [palette(default), palette(orange)],
    }
    # Embed the same approved sketches that illustrate the design document.
    assets['screens'] = {p.stem[7:]: encode(p) for p in scripts if p.suffix == '.png'}
    scripts = [p for p in scripts if p.suffix == '.js']
    code = '\n'.join(script.read_text(encoding='utf-8') for script in scripts)
    page = template.read_text(encoding='utf-8')
    page = page.replace('/* ASSETS */', 'const assets = ' + json.dumps(assets) + ';')
    page = page.replace('/* SCRIPTS */', code)
    page = page.replace('FONT LICENCE', licence.read_text(encoding='utf-8'))
    output.write_text(page, encoding='utf-8')


if __name__ == '__main__':
    main()
