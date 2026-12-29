#!/usr/bin/env python3
"""Regenerate Rove's offline SVG catalog from a local vscode-icons extension."""
import json
from pathlib import Path
import plistlib
import sys
import zlib

version = '13.0.0'
source = (Path(sys.argv[1]).expanduser() if len(sys.argv) > 1 else
          Path.home() / '.vscode/extensions' / ('vscode-icons-team.vscode-icons-' + version))
output = Path(__file__).resolve().parents[1] / 'Resources/CodeIcons'
package = json.loads((source / 'package.json').read_text())
if package['name'] != 'vscode-icons' or package['version'] != version:
    raise SystemExit('Expected vscode-icons ' + version + '. Review attribution before changing versions.')

# VS Code resolves most programming languages using editor language IDs.
# The extension also ships the equivalent suffix lists for standalone use.
dist = source / 'dist/src'
vscode = json.loads((dist / 'vsicons-icon-theme.json').read_text())
presets = json.loads((dist / 'vsicons-icon-theme-zed.json').read_text())['themes']


def index(appearance):
    theme = vscode if appearance == 'Dark' else vscode['light']
    preset = next(p for p in presets if p['name'] == f'VSCode Icons for Zed ({appearance})')
    paths = {k: v['path'] for k, v in preset['file_icons'].items()}
    paths.update({k: v['iconPath'] for k, v in vscode['iconDefinitions'].items()})

    def combine(main, fallback=None):
        names = {k.lower(): v for k, v in preset.get(fallback, {}).items()}
        names.update({k.lower(): v for k, v in theme[main].items()})
        return {key: Path(paths[value]).stem for key, value in names.items() if '/' not in key}

    names = combine('fileNames', 'file_stems')
    suffixes = combine('fileExtensions', 'file_suffixes')
    # Standalone filename conventions which normally rely on editor language detection.
    names.setdefault('makefile', suffixes['makefile'])
    names.setdefault('gnumakefile', suffixes['makefile'])
    for suffix in ('local', 'example', 'sample', 'development', 'production', 'test', 'staging'):
        names.setdefault('.env.' + suffix, suffixes['env'])
    return dict(names=names, suffixes=suffixes, folders=combine('folderNames'))


catalog = index('Dark')
light = index('Light')
variants = {}
for group, mappings in catalog.items():
    assert mappings.keys() == light[group].keys()
    for name, icon in mappings.items():
        alternate = light[group][name]
        assert variants.setdefault(icon, alternate) == alternate

# Compress each SVG independently so only visible icons need to be inflated.
# NSData's .zlib codec expects a raw DEFLATE stream.
images = {}
for icon in sorted(variants.keys() | set(variants.values())):
    raw = (source / 'icons' / (icon + '.svg')).read_bytes()
    compressor = zlib.compressobj(level=9, wbits=-15)
    images[icon] = compressor.compress(raw) + compressor.flush()
    assert zlib.decompress(images[icon], -15) == raw

catalog['variants'] = {k: v for k, v in variants.items() if k != v}
catalog['images'] = images
output.mkdir(exist_ok=True, parents=True)
(output / 'Icons.plist').write_bytes(plistlib.dumps(catalog, fmt=plistlib.FMT_BINARY))
(output / 'LICENSE.txt').write_bytes((source / 'LICENSE.txt').read_bytes())
print({key: len(value) for key, value in catalog.items()})
