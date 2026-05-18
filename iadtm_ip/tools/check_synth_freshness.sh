#!/usr/bin/env bash
# Verify per-unit README §9.3 (ORFS-Mapped Synthesis) is present and
# numerically consistent with the live <top>_orfs_synth.log.
#
# Required by README_STANDARD.md §4.9: every unit that has an ORFS synth
# log must carry a §9.3 table whose `Total cells` and `Total FFs` match
# the post-`abc -liberty` stat block in the log.
#
# Known-violator baselines live in:
#   iadtm_ip/tools/unit_contract_baseline/missing_orfs_synth_section.txt
#   iadtm_ip/tools/unit_contract_baseline/orfs_ff_count_mismatch.txt
#   iadtm_ip/tools/unit_contract_baseline/orfs_cells_count_mismatch.txt

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$repo_root"

python3 - <<'PY'
from pathlib import Path
import json
import re
import sys

repo = Path('.')
root = repo / 'iadtm_ip'
units_root = root / 'units'
baseline_dir = root / 'tools' / 'unit_contract_baseline'

DFFLIB_RE   = re.compile(r'cell (sky130_[A-Za-z0-9_]+).*is a direct match for cell type')
CELL_ROW_RE = re.compile(r'^\s+(\d+)\s+\S+\s+(sky130_\S+)')
TOTAL_CELLS_RE = re.compile(r'^\s+(\d+)\s+[\d.eE+]*\s*cells\s*$')

def parse_orfs_log(log_path):
    lines = log_path.read_text(errors='replace').splitlines()
    ff_cells = set()
    last_start = 0
    for i, ln in enumerate(lines):
        m = DFFLIB_RE.search(ln)
        if m: ff_cells.add(m.group(1))
        if ln.startswith('=== '): last_start = i
    total_cells = None
    total_ffs = 0
    for ln in lines[last_start:]:
        if total_cells is None:
            m = TOTAL_CELLS_RE.match(ln)
            if m: total_cells = int(m.group(1))
        m = CELL_ROW_RE.match(ln)
        if m:
            cnt, cell = int(m.group(1)), m.group(2)
            if cell in ff_cells: total_ffs += cnt
    return total_cells, total_ffs

def parse_orfs_json(json_path):
    """Count $mem_v2 cells and sum WIDTH*SIZE bits across all modules."""
    if not json_path.exists(): return 0, 0
    try:
        d = json.loads(json_path.read_text(errors='replace'))
    except json.JSONDecodeError:
        return 0, 0
    blocks = 0
    bits = 0
    for _, mod in d.get('modules', {}).items():
        for _, cell in mod.get('cells', {}).items():
            if cell.get('type') == '$mem_v2':
                blocks += 1
                p = cell.get('parameters', {})
                try:
                    w = int(p.get('WIDTH', '0'), 2)
                    s = int(p.get('SIZE', '0'), 2)
                    bits += w * s
                except (ValueError, TypeError):
                    pass
    return blocks, bits

SECTION_93_RE = re.compile(r'^###\s*9\.3\b.*?(?=^##\s|\Z)', re.MULTILINE | re.DOTALL)
FF_RE        = re.compile(r'\|\s*\*\*Total FFs\*\*\s*\|\s*\*\*([\d,]+)\*\*')
CELLS_RE     = re.compile(r'\|\s*Total cells\s*\|\s*([\d,]+)')
RAM_BLK_RE   = re.compile(r'Inferred RAM blocks[^|]*\|\s*([\d,]+)')
RAM_BITS_RE  = re.compile(r'RAM bits stored[^|]*\|\s*([\d,]+)')

def parse_readme_93(readme_path):
    text = readme_path.read_text(errors='replace')
    m = SECTION_93_RE.search(text)
    if not m: return False, None, None, None, None
    section = m.group(0)
    def grab(rx):
        m = rx.search(section)
        return int(m.group(1).replace(',', '')) if m else None
    return True, grab(FF_RE), grab(CELLS_RE), grab(RAM_BLK_RE), grab(RAM_BITS_RE)

def load_allowlist(name):
    p = baseline_dir / f'{name}.txt'
    if not p.exists(): return set()
    return {line.strip() for line in p.read_text().splitlines() if line.strip() and not line.startswith('#')}

# Discover units (same shape as check_unit_contract.sh)
units = []
for category in sorted([p for p in units_root.iterdir() if p.is_dir()]):
    leaf_markers = {'hdl','hvl','inc','Makefile','README.md','readme.md','NO_HVL.md'}
    if {p.name for p in category.iterdir()} & leaf_markers:
        units.append(category)
    for child in sorted([p for p in category.iterdir() if p.is_dir()]):
        if {p.name for p in child.iterdir()} & leaf_markers:
            units.append(child)

violations = {
    'missing_orfs_synth_section': [],
    'orfs_ff_count_mismatch': [],
    'orfs_cells_count_mismatch': [],
    'orfs_ram_blocks_mismatch': [],
    'orfs_ram_bits_mismatch': [],
}

scanned = 0
for u in units:
    rel = u.relative_to(root).as_posix()
    logs = list(u.glob('*_orfs_synth.log'))
    readme = u / 'README.md'
    if not logs or not readme.exists():
        continue
    scanned += 1
    log = logs[0]
    top = log.name[:-len('_orfs_synth.log')]
    cells_log, ff_log = parse_orfs_log(log)
    ram_blocks_log, ram_bits_log = parse_orfs_json(u / f'{top}_orfs.json')
    has_sec, ff_md, cells_md, ram_blk_md, ram_bits_md = parse_readme_93(readme)
    if not has_sec:
        violations['missing_orfs_synth_section'].append(rel)
        continue
    if ff_md is None or ff_log != ff_md:
        violations['orfs_ff_count_mismatch'].append(f'{rel}  (log={ff_log}, README={ff_md})')
    if cells_md is None or cells_log != cells_md:
        violations['orfs_cells_count_mismatch'].append(f'{rel}  (log={cells_log}, README={cells_md})')
    # Only check RAM rows when the design HAS inferred memories. Units with
    # zero $mem_v2 cells should not carry the rows (README_STANDARD §4.9
    # explicitly says omit them); flag the inverse - having RAM rows but
    # zero memories - as a cells_mismatch indirectly via the cells count.
    if ram_blocks_log > 0:
        if ram_blk_md is None or ram_blocks_log != ram_blk_md:
            violations['orfs_ram_blocks_mismatch'].append(f'{rel}  (json={ram_blocks_log}, README={ram_blk_md})')
        if ram_bits_md is None or ram_bits_log != ram_bits_md:
            violations['orfs_ram_bits_mismatch'].append(f'{rel}  (json={ram_bits_log}, README={ram_bits_md})')

failed = False
print(f'[orfs-check] Units with orfs_synth.log: {scanned}')
for key, vlist in violations.items():
    allow = load_allowlist(key)
    actual_units = {v.split('  ')[0] for v in vlist}
    unexpected = [v for v in vlist if v.split('  ')[0] not in allow]
    stale = sorted(allow - actual_units)
    print(f'[orfs-check] {key}: actual={len(vlist)} allowlisted={len(allow)} unexpected={len(unexpected)} stale={len(stale)}')
    for v in unexpected:
        print(f'[FAIL] {key}: {v}')
    for s in stale:
        print(f'[FAIL] {key} stale allowlist entry (now fixed, remove from baseline): {s}')
    if unexpected or stale:
        failed = True

if failed:
    print('[orfs-check] FAILED')
    sys.exit(1)
print('[orfs-check] PASSED')
PY
