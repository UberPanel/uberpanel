#!/usr/bin/env python3
"""Reject remotely loaded panel assets while permitting navigation links."""
import hashlib
from html.parser import HTMLParser
from pathlib import Path
import re
import sys

errors = []
remote = re.compile(r'^(?:https?:)?//', re.I)


class Assets(HTMLParser):
    def handle_comment(self, data):
        nested = Assets()
        nested.path = self.path
        nested.feed(data)

    def handle_starttag(self, tag, attrs):
        for name, value in attrs:
            if not value:
                continue
            asset = name in ('src', 'srcset', 'poster', 'data', 'background')
            asset |= name in ('href', 'xlink:href') and tag not in ('a', 'area')
            if asset and (remote.search(value) or re.search(r'(?:https?:)?//', value) and name == 'srcset'):
                errors.append(f'{self.path}: remote {tag} {name}={value}')


roots = [Path('panel'), Path('installer/3rdparty/olsapp')]
for root in roots:
    for suffix in ('*.html', '*.php'):
        for path in root.rglob(suffix):
            parser = Assets()
            parser.path = path
            parser.feed(path.read_text(errors='replace'))

for suffix in ('*.html', '*.css', '*.js'):
    for path in (path for root in roots for path in root.rglob(suffix)):
        text = path.read_text(errors='replace')
        for match in re.finditer(r'''(?:url\(\s*['"]?|@import\s*['"])((?:https?:)?//[^\s'"\)]+)''', text):
            errors.append(f'{path}: remote CSS asset {match[1]}')
        if path.suffix == '.js':
            for match in re.finditer(r'''<(?:script|img|iframe|link)\b[^>]*\b(?:src|href)=["']((?:https?:)?//[^"']+)''', text, re.I):
                errors.append(f'{path}: embedded remote asset {match[1]}')
        if 'osmanfc/olsapp' in text:
            errors.append(f'{path}: upstream application mirror')

vendor = Path('panel/media/vendor')
for line in (vendor / 'SHA256SUMS').read_text().splitlines():
    digest, filename = line.split('  ', 1)
    path = vendor / filename
    if not path.is_file() or hashlib.sha256(path.read_bytes()).hexdigest() != digest:
        errors.append(f'{path}: vendored asset checksum mismatch')

print('\n'.join(errors) if errors else 'Frontend assets are local; vendor checksums match.')
sys.exit(bool(errors))
