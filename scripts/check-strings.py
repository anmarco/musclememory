#!/usr/bin/env python3
"""Confere que todo texto da interface tem tradução em inglês.

Os textos do código estão em português e servem de chave; a tradução fica em
Resources/en.lproj/Localizable.strings. Sai com erro se faltar alguma chave ou
sobrar alguma que o código não usa mais.
"""
import glob, json, re, subprocess, sys

SOURCES = glob.glob('Sources/MuscleMemory/*.swift') + glob.glob('Sources/SystemSettings/*.swift')
TABLE = 'Resources/en.lproj/Localizable.strings'

# Textos literais em views do SwiftUI e em String(localized:).
LITERAL = re.compile(r'(?:Button|Toggle|Text|Label|Picker|\.help|String\(localized:|step\(\d+,)\s*\(?\s*"((?:[^"\\]|\\.)*)"')
MULTILINE = re.compile(r'Text\("""\n(.*?)\n\s*"""\)', re.S)

def keys():
    found = set()
    for path in SOURCES:
        src = open(path).read()
        for m in MULTILINE.finditer(src):
            lines = m.group(1).split('\n')
            indent = min(len(l) - len(l.lstrip()) for l in lines if l.strip())
            found.add('\n'.join(l[indent:] for l in lines))
        for m in LITERAL.finditer(src):
            k = re.sub(r'\\\(.*?\)\)?', '%@', m.group(1)).replace('\\"', '"')
            if k.strip():
                found.add(k)
    return found

def table():
    out = subprocess.run(['plutil', '-convert', 'json', '-o', '-', TABLE], capture_output=True, check=True)
    return json.loads(out.stdout)

code, en = keys(), table()
missing, unused = sorted(code - en.keys()), sorted(en.keys() - code)
for k in missing: print(f'sem tradução: {k!r}')
for k in unused: print(f'não usada: {k!r}')
if missing or unused:
    sys.exit(1)
print(f'textos: {len(code)} traduzidos')
