#!/usr/bin/env python3
# APE's headers in C++: the functions they declare with C++ linkage (outside
# extern "C"), from clang's AST of each header included alone. gcc hid such
# gaps (SYSTEM_IMPLICIT_EXTERN_C); clang makes no system header extern "C".
# usage: find-cxx-linkage.py CLANG++ SYSROOT OBJTYPE TRIPLE
import json, os, subprocess, sys
clang, sysroot, objtype, triple = sys.argv[1:5]
dirs = [os.path.join(sysroot, objtype, 'include/ape'), os.path.join(sysroot, 'sys/include/ape')]
def headers():
    for d in dirs:
        for root, _, files in os.walk(d, followlinks=True):
            for f in files:
                if f.endswith('.h'):
                    yield os.path.relpath(os.path.join(root, f), d)
bad = {}
for h in sorted(set(headers())):
    src = '#include <%s>\n' % h
    p = subprocess.run([clang, '--target=' + triple, '--sysroot=' + sysroot, '-std=gnu++20',
        '-fsyntax-only', '-Xclang', '-ast-dump=json', '-x', 'c++', '-'],
        input=src, capture_output=True, text=True)
    if p.returncode != 0 or not p.stdout:
        print('%s: does not compile in C++: %s' % (h, (p.stderr.strip().splitlines() or [''])[0]))
        continue
    tu = json.loads(p.stdout)
    cur = None
    for n in tu.get('inner', []):
        loc = n.get('loc', {})
        cur = loc.get('includedFrom') and loc.get('file') or loc.get('file', cur)
        f = loc.get('file') or loc.get('spellingLoc', {}).get('file') or cur
        if n.get('kind') == 'FunctionDecl' and not n.get('isImplicit') and f and \
                any(os.path.realpath(f).startswith(os.path.realpath(d)) for d in dirs):
            bad.setdefault(os.path.relpath(os.path.realpath(f), os.path.realpath(sysroot)), set()).add(n.get('name'))
for f in sorted(bad):
    print('%s: %s' % (f, ' '.join(sorted(bad[f]))))
