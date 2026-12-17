#!/usr/bin/env bash
# Author: Kyle D. Gilsdorf
set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$repo_root"

python3 - <<'PY'
from pathlib import Path
import sys

repo = Path('.')
root = repo / 'iadtm_ip'
units_root = root / 'units'
baseline_dir = root / 'tools' / 'unit_contract_baseline'

required = {
    'makefile': ('Makefile', 'makefile'),
    'readme': ('README.md', 'readme.md'),
    'hdl_or_marker': ('hdl', 'NO_HDL.md'),
    'inc': ('inc',),
    'hvl_or_marker': ('hvl', 'NO_HVL.md'),
}

unit_markers = {
    'hdl', 'hvl', 'inc', 'Makefile', 'makefile', 'README.md', 'readme.md',
    'NO_HDL.md', 'NO_HVL.md',
}

def discover_units(units_path: Path):
    out = []
    for category in sorted([p for p in units_path.iterdir() if p.is_dir()]):
        cent = {p.name for p in category.iterdir()}
        # CATEGORY.md marks an organizational/aggregate directory. Its child
        # units are checked individually, but the category itself is not a
        # synthesizable or verification unit.
        if 'CATEGORY.md' not in cent and any(x in cent for x in unit_markers):
            out.append(category)
        for child in sorted([p for p in category.iterdir() if p.is_dir()]):
            ent = {p.name for p in child.iterdir()}
            if 'CATEGORY.md' not in ent and any(x in ent for x in unit_markers):
                out.append(child)
    return out

def has_any(path: Path, names):
    present = {p.name for p in path.iterdir()}
    return any(n in present for n in names)

def load_allowlist(name):
    p = baseline_dir / f'{name}.txt'
    if not p.exists():
        return set()
    return {
        line.strip()
        for line in p.read_text().splitlines()
        if line.strip() and not line.lstrip().startswith('#')
    }

units = discover_units(units_root)

violations = {
    'missing_makefile': [],
    'missing_readme': [],
    'missing_hdl': [],
    'missing_inc': [],
    'missing_hvl_marker': [],
}

for u in units:
    rel = u.relative_to(root).as_posix()
    if not has_any(u, required['makefile']):
        violations['missing_makefile'].append(rel)
    if not has_any(u, required['readme']):
        violations['missing_readme'].append(rel)
    if not has_any(u, required['hdl_or_marker']):
        violations['missing_hdl'].append(rel)
    if not has_any(u, required['inc']):
        violations['missing_inc'].append(rel)
    if not has_any(u, required['hvl_or_marker']):
        violations['missing_hvl_marker'].append(rel)

failed = False
print('[contract] Units discovered:', len(units))

for key in ['missing_makefile', 'missing_readme', 'missing_hdl', 'missing_inc', 'missing_hvl_marker']:
    allow = load_allowlist(key)
    actual = set(violations[key])
    unexpected = sorted(actual - allow)
    stale = sorted(allow - actual)

    print(f'[contract] {key}: actual={len(actual)} allowlisted={len(allow)} unexpected={len(unexpected)} stale={len(stale)}')

    for p in unexpected:
        print(f'[FAIL] {key} unexpected: {p}')
    for p in stale:
        print(f'[FAIL] {key} stale allowlist entry (now fixed, remove from baseline): {p}')

    if unexpected or stale:
        failed = True

if failed:
    print('[contract] FAILED')
    sys.exit(1)

print('[contract] PASSED')
PY
