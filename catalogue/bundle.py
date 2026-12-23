"""Bundle the Zig launcher, kit assets and browser sketches into one offline file."""

import base64
import html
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


def licences(path):
    """A part of the page with the licence of everything of others in it. parts.txt lists them."""
    root = path.resolve().parents[2]
    texts = []
    for line in path.read_text(encoding='utf-8').splitlines():
        if line.startswith('#'):
            continue
        needed_by, title, file = (part.strip() for part in line.split('|'))
        if 'kit' in needed_by.split():
            texts.append(f'=== {title} ===\n\n' + (root / file).read_text(encoding='utf-8').strip())
    # The page gives most keys to the simulated device. In here they work as in any page.
    return (
        '<details id="licences" onkeydown="event.stopPropagation()" onkeyup="event.stopPropagation()">'
        '<summary>Licences</summary><p>This page holds the work of others: fonts, a dictionary and a library.'
        ' These are the licences of all parts.</p><pre tabindex="0" aria-label="Texts of the Licences"'
        ' style="max-height: 60vh; overflow: auto; white-space: pre-wrap; font: 13px monospace">'
        + html.escape('\n\n\n'.join(texts)) + '</pre></details>'
    )


def main():
    wasm, font, parts, default, orange, template, *scripts, output = map(Path, sys.argv[1:])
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
    mark = '<!-- FONT LICENCE -->'
    if mark not in page:
        sys.exit(f'{template} has no place for the licences: {mark}')
    page = page.replace(mark, licences(parts))
    output.write_text(page, encoding='utf-8')


if __name__ == '__main__':
    main()
