#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Fetch the programs listed in s32x_roms.tsv into <out dir>/<name>.32x. Gate 6.

An image is kept only if its SHA-256 is the manifest's; one that is there already is left
alone. Nothing is executed.

usage: s32x_fetch_roms.py <out dir>
"""
import hashlib
import io
import os
import sys
import urllib.request
import zipfile


def main():
    out = sys.argv[1]
    os.makedirs(out, exist_ok=True)
    failed = 0
    for line in open(os.path.join(os.path.dirname(os.path.abspath(__file__)), 's32x_roms.tsv'), encoding='utf-8'):
        if line.startswith('#') or not line.strip():
            continue
        name, sha, member, url, _ = line.rstrip('\r\n').split('\t')
        path = os.path.join(out, name + '.32x')
        if os.path.isfile(path) and hashlib.sha256(open(path, 'rb').read()).hexdigest() == sha:
            print(f'{name}: there')
            continue
        try:
            with urllib.request.urlopen(url, timeout=120) as r:
                data = r.read()
            if member != '-':
                with zipfile.ZipFile(io.BytesIO(data)) as z:
                    data = z.read(next(n for n in z.namelist() if os.path.basename(n) == member))
        except (OSError, StopIteration, zipfile.BadZipFile) as e:
            print(f'{name}: FAIL: {e!r}')
            failed += 1
            continue
        got = hashlib.sha256(data).hexdigest()
        if got != sha:
            print(f'{name}: FAIL: SHA-256 {got}, the manifest has {sha}')
            failed += 1
            continue
        with open(path, 'wb') as f:
            f.write(data)
        print(f'{name}: fetched')
    sys.exit(failed != 0)


if __name__ == '__main__':
    main()
