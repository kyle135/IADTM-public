#!/usr/bin/env python3
# Author: Kyle D. Gilsdorf
"""Run the repository's simulation regression and compare it with the baseline.

Every Makefile under iadtm_ip/units and iadtm_fpga whose `verilator_all` target has a
recipe runs it, and tools/regression_targets.txt adds the benches behind other targets
(CPU gates, software regressions, board checks). Each entry ends as one of

  PASS      make exited 0, and every Verilator simulation it ran printed a PASS line
  FAIL      make exited non-zero, or a simulation reported a failure or printed no PASS line
  TIMEOUT   the entry ran past --timeout and was killed
  NO_BENCH  the Makefile names no testbench (an empty TOPS, or no <top>_tb module)

and is compared with tools/regression_baseline.tsv. An entry that passed there and does
not pass now, or a failing entry the baseline does not list as failing, is a regression,
and the run exits 1. Known failures (tracked in ISSUES.md) do not fail the run.
--update-baseline rewrites the baseline from this run (with --only, just those rows, keeping
the header and adding an "# update" line for the run).

Entries in one directory run one after another; directories run in parallel (--jobs).
The compile threads of all of them together (VERILATOR_BUILD_JOBS each) fit in the memory
free at the start, at --gb-per-job each: 6 directories at 4 threads each (24 compilers of
1.1-1.6 GB) exhausted WSL's 31 GB on 2026-11-01. Other sessions can take that memory
later, so each entry also waits for free memory before it starts, and the run's processes
are the kernel's first choice to kill if memory still runs out.
"""
import argparse
import concurrent.futures
import datetime
import os
import re
import shutil
import signal
import socket
import subprocess
import sys
import threading
import time
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
TOOLS_DIR = REPO / 'iadtm_ip' / 'tools'
SEARCH_ROOTS = ('iadtm_ip/units', 'iadtm_fpga')
DEFAULT_TARGET = 'verilator_all'
DEFAULT_BASELINE = TOOLS_DIR / 'regression_baseline.tsv'
DEFAULT_MANIFEST = TOOLS_DIR / 'regression_targets.txt'
DEFAULT_LOG_ROOT = REPO / 'iadtm_ip' / '.regression-logs'
FAILING = ('FAIL', 'TIMEOUT')
# Peak memory of one compile thread: a bench's cc1plus reaches 1.1-1.6 GB, a UVM one 2 GB
GB_PER_COMPILE_JOB = 2
# Free memory the budget leaves for everything else. An entry waits only for its own share,
# so with --jobs 1 the first one does not wait for more than was free at the start
RESERVE_GB = 4
MEMORY_WAIT_S = 900        # the longest wait for it
START_GAP_S = 5            # between two entries' starts

NO_TOPS = '[verilator] TOPS is empty'
TOP_NOT_FOUND = re.compile(r"%Error: Specified --top-module '([^']+)' was not found")
BUILT = '- V e r i l a t i o n   R e p o r t'
# Echoed recipe lines and make's own messages are not evidence
NOISE = re.compile(r'^(make(\[\d+\])?: |\[run_regression\] |\s*failed=|\s*if \[|.*\$\$?failed|'
                   r'.*set -o pipefail|.*\\$|\s*\./obj_dir)')
FAILURE = re.compile(r'\[FAIL\]|\bFAIL(ED|URE)?\b|\bERROR\b|Error:|UVM_FATAL|UVM_ERROR\s+\S+\(\d+\)|'
                     r'Assertion failed|\$fatal|[Tt]ime ?out|TIMEOUT|[Mm]ismatch')
ZERO_FAILURES = re.compile(r'\b0 FAIL|\bFAIL(ED|S)?\s*[:=]\s*0\b|fail=0\b', re.I)
# A failure a bench reports while still exiting 0: a FAIL or error line, or a non-zero
# failure count in a summary ("3 FAILED", not the label in "PASS: 574  FAIL: 0"). As in
# tools.mk, a [FAIL] straight after another tag is not one: axim_master_bfm_tb checks that
# the BFM it tests reports "[AXI_BFM][FAIL]" for an unexpected SLVERR
REPORTED_FAILURE = re.compile(
    r'^\s*(\[[^\]]*\](?!\[FAIL)\s*)?(\[FAIL(ED)?\]|FAIL(ED)?\b|\*+\s*(FAIL|ERROR)|ERROR\b|%Error|Assertion failed)'
    r'|\b[1-9]\d*\s+(FAIL(ED|S|URES?)?|ERRORS?)\b(?!\s*[:=])'
    r'|\b(FAIL(ED|S|URES)?|ERRORS?|fail(ed|s|ures)?|errors?)\s*[:=]\s*[1-9]'
    r'|UVM_(ERROR|FATAL)\s*:\s*[1-9]')
SUMMARY = re.compile(r'summary|\bpass(ed)?\b|\bresult\b|UVM_ERROR\s*:\s*0\b|\bOK\b', re.I)
# The line Verilator prints as each simulation ends, and a bench's own word that it passed.
# A build can link stale objects and "finish" at time 0 with exit status 0 and no output.
SIM_END = re.compile(r'^- Verilator: \S+ at (\S+?);')
PASS_LINE = re.compile(r'\b(pass(ed|es)?|ok)\b', re.I)
# Build chatter between simulations, which may contain those words but is not bench output
BUILD_LINE = re.compile(r'^(ccache |g\+\+|c\+\+|gcc |rm |touch |perl |/NAS/|echo |%Warning|- V |- Verilator:|'
                        r'\s+\||\s+\^|\s*:|\s*\.\.\.)|\$\(|set -o pipefail')


class Entry:
    def __init__(self, path, target):
        self.path, self.target = path, target
        self.status, self.seconds, self.evidence, self.log = None, 0, '', None

    @property
    def key(self):
        return (self.path, self.target)

    @property
    def slug(self):
        return f"{self.path.replace('/', '__')}__{self.target}"


def read_manifest(path):
    """(extra (directory, target) pairs, {directory: reason to skip its verilator_all})"""
    extra, skip = [], {}
    if not path.exists():
        return extra, skip
    for number, line in enumerate(path.read_text().splitlines(), 1):
        fields = line.split('#', 1)[0].split()
        if not fields:
            continue
        if fields[0] == 'skip' and len(fields) >= 3:
            skip[fields[1]] = ' '.join(fields[2:])
        elif len(fields) == 2:
            extra.append((fields[0], fields[1]))
        else:
            sys.exit(f'{path}:{number}: expected "<directory> <target>" or "skip <directory> <reason>"')
    return extra, skip


def has_recipe(directory, target):
    try:
        result = subprocess.run(['make', '-n', '-C', str(REPO / directory), target],
                                capture_output=True, text=True, timeout=120,
                                stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired:
        return False
    if result.returncode:
        # A Makefile that make cannot read (a missing include, say) is broken, not without
        # a bench: run it, so it fails instead of dropping out of the regression unseen
        return f"No rule to make target '{target}'" not in result.stderr
    return f"Nothing to be done for '{target}'" not in result.stdout


def discover(manifest):
    extra, skip = read_manifest(manifest)
    makefiles = sorted(p for root in SEARCH_ROOTS for p in (REPO / root).rglob('Makefile')
                       if 'sw' not in p.relative_to(REPO).parts and p.stat().st_size)
    candidates = [str(p.parent.relative_to(REPO)) for p in makefiles]
    candidates = [d for d in candidates if d not in skip]
    with concurrent.futures.ThreadPoolExecutor(16) as pool:
        found = list(pool.map(lambda d: has_recipe(d, DEFAULT_TARGET), candidates))
    entries = [Entry(d, DEFAULT_TARGET) for d, ok in zip(candidates, found) if ok]
    for directory, target in extra:
        if not (REPO / directory / 'Makefile').exists():
            sys.exit(f'{manifest}: no Makefile in {directory}')
        entries.append(Entry(directory, target))
    return entries, skip


def clip(line, width=160):
    line = ' '.join(line.replace('\t', ' ').split())
    return line if len(line) <= width else line[:width - 3] + '...'


def silent_simulation(lines):
    """The end time of the first simulation that printed no PASS line, else None"""
    output = []
    for line in lines:
        ended = SIM_END.match(line)
        if ended:
            if not any(PASS_LINE.search(l) for l in output):
                return ended.group(1)
            output = []
        elif not BUILD_LINE.search(line):
            output.append(line)
    return None


def classify(returncode, text, timeout):
    lines = [l for l in text.splitlines() if l.strip() and not NOISE.match(l)]
    if returncode is None:
        return 'TIMEOUT', f'killed after {timeout} s'
    if returncode == 0:
        reported = [l for l in lines if REPORTED_FAILURE.search(l) and not l.startswith('%Warning')]
        if reported:
            return 'FAIL', clip('exit 0, but: ' + reported[0])
        silent = silent_simulation(lines)
        if silent is not None:
            return 'FAIL', f'exit 0, but a simulation ended at {silent} with no PASS line'
        summaries = [l for l in lines if SUMMARY.search(l)]
        return 'PASS', clip(summaries[-1] if summaries else (lines[-1] if lines else ''))
    if NO_TOPS in text:
        return 'NO_BENCH', 'TOPS is empty'
    errors = [l for l in lines if l.startswith('%Error') and not l.startswith('%Error: Exiting')]
    missing = sorted({m.group(1) for m in map(TOP_NOT_FOUND.match, errors) if m})
    if errors and len(missing) == len(errors) and BUILT not in text:
        return 'NO_BENCH', 'no module ' + ', '.join(missing)
    # The first Verilator error, else the first failure the bench or script reports
    failures = errors or [l for l in lines if FAILURE.search(l) and not l.startswith('%Warning')
                          and not ZERO_FAILURES.search(l)]
    return 'FAIL', clip(failures[0] if failures else (lines[-1] if lines else f'exit {returncode}'))


def run_entry(entry, log_dir, timeout, env):
    entry.log = log_dir / f'{entry.slug}.log'
    start = time.monotonic()
    with open(entry.log, 'w') as handle:
        process = subprocess.Popen(['make', '-C', str(REPO / entry.path), entry.target],
                                   stdout=handle, stderr=subprocess.STDOUT,
                                   stdin=subprocess.DEVNULL, env=env, start_new_session=True)
        try:
            returncode = process.wait(timeout=timeout or None)
        except subprocess.TimeoutExpired:
            returncode = None
            for sig, grace in ((signal.SIGTERM, 15), (signal.SIGKILL, None)):
                try:
                    os.killpg(process.pid, sig)
                    process.wait(timeout=grace)
                    break
                except (ProcessLookupError, subprocess.TimeoutExpired):
                    continue
        entry.seconds = round(time.monotonic() - start)
        handle.write(f'\n[run_regression] exit {"timeout" if returncode is None else returncode}'
                     f' after {entry.seconds} s\n')
    text = entry.log.read_text(errors='replace')
    entry.status, entry.evidence = classify(returncode, text, timeout)
    # A simulate stamp newer than its inputs makes make skip the run and exit 0
    if re.search(rf"^make: Nothing to be done for '{re.escape(entry.target)}'", text, re.M):
        entry.status = 'FAIL'
        entry.evidence = f'make ran nothing: {entry.target} is up to date (remove its .*.timestamp)'


def available_gb():
    """MemAvailable in GB (what other sessions leave free), or None off Linux"""
    try:
        with open('/proc/meminfo') as handle:
            for line in handle:
                if line.startswith('MemAvailable:'):
                    return int(line.split()[1]) / 1048576
    except OSError:
        pass
    return None


def wait_for_memory(need_gb):
    """Wait until need_gb is free, at most MEMORY_WAIT_S; returns the seconds waited"""
    start = time.monotonic()
    while (available_gb() or need_gb) < need_gb and time.monotonic() - start < MEMORY_WAIT_S:
        time.sleep(5)
    return round(time.monotonic() - start)


def prefer_oom_kill():
    """Make this run, and so every process it starts, the OOM killer's first choice"""
    try:
        Path('/proc/self/oom_score_adj').write_text('800')
    except OSError:
        pass


def read_baseline(path):
    rows = {}
    if path.exists():
        for line in path.read_text().splitlines():
            if not line or line.startswith('#'):
                continue
            fields = line.split('\t')
            entry = Entry(fields[2], fields[1])
            entry.status, entry.seconds = fields[0], int(fields[3])
            entry.evidence = fields[4] if len(fields) > 4 else ''
            rows[entry.key] = entry
    return rows


def git(*args):
    try:
        return subprocess.run(['git', '-C', str(REPO), *args], capture_output=True,
                              text=True, timeout=60).stdout.rstrip()
    except (OSError, subprocess.TimeoutExpired):
        return ''


def probe(command, pattern=r'\d+\.\d+'):
    executable = command[0] if os.path.isabs(command[0]) else shutil.which(command[0])
    if not executable or not os.access(executable, os.X_OK):
        return 'not installed'
    try:
        result = subprocess.run([executable, *command[1:]], capture_output=True, text=True,
                                timeout=120, stdin=subprocess.DEVNULL)
    except (OSError, subprocess.TimeoutExpired):
        return f'{executable} (no version reply)'
    for line in (result.stdout + result.stderr).splitlines():
        if re.search(pattern, line):
            return f'{clip(line.split(" (git")[0], 70)} ({executable})'
    return executable


def tool_inventory():
    verilator_home = os.environ.get('VERILATOR_HOME', '/NAS/tools/verilator/5.052')
    # The same default as iadtm_ip/inc/tools.mk: the Windows Questa 2021.1 when WSL sees it
    questa_home = os.environ.get('QUESTA_HOME') or next(
        (h for h in ('/mnt/c/questasim64_2021.1',) if os.path.exists(f'{h}/win64/vsim.exe')),
        '/mnt/c/Microchip/Libero_SoC_2025.1/QuestaSim_Pro')
    vcs_home = os.environ.get('VCS_HOME', '/tools/synopsys/vcs/X-2025.06-SP2-1')
    questa = next((v for v in (f'{questa_home}/linux_x86_64/vsim', f'{questa_home}/win64/vsim.exe')
                   if os.path.exists(v)), 'vsim')
    return [
        ('Verilator', probe([f'{verilator_home}/bin/verilator', '--version'])),
        ('Icarus Verilog', probe(['iverilog', '-V'])),
        ('Yosys', probe(['yosys', '-V'])),
        ('Vivado', probe(['vivado', '-version'], r'v\d{4}\.\d')),
        ('Quartus', probe(['quartus_sh', '--version'], r'^Version')),
        ('Questa', probe([questa, '-version'])),
        ('VCS', probe([f'{vcs_home}/bin/vcs', '-ID'])),
    ]


def write_baseline(path, entries, old, only, args, skip):
    # A directory the manifest now skips drops its verilator_all row
    rows = {k: r for k, r in old.items()
            if not (k[1] == DEFAULT_TARGET and k[0] in skip)} if only else {}
    rows.update((e.key, e) for e in entries)
    dirty = [l[3:] for l in git('status', '--porcelain', '--untracked-files=no').splitlines()]
    today = datetime.date.today().isoformat()
    commit = (git('rev-parse', '--short=8', 'HEAD')
              + (f' plus uncommitted changes to {", ".join(dirty)}' if dirty else ''))
    host = (f'{socket.gethostname()}, {os.cpu_count()} cores, --jobs {args.jobs},'
            f' --timeout {args.timeout}')
    tools = [f'{name}: {version}' for name, version in tool_inventory()]
    kept = [l for l in path.read_text().splitlines() if l.startswith('#')] \
        if only and path.exists() else []
    if kept:
        # The date, commit, host and tool lines still describe every row this run did not
        # touch, so a partial update keeps them and records itself on an update line
        header = [l for l in kept if not l.startswith(('# totals', '# status'))]
        recorded = {l[len('# tool'):].strip() for l in header if l.startswith('# tool ')}
        changed = [t for t in tools if t not in recorded]
        header.append(f'# update    {today}: --only {only}, {len(entries)} row{"s" * (len(entries) != 1)}, at {commit}'
                      f' on {host}' + (f'; tools: {"; ".join(changed)}' if changed else ''))
    else:
        header = [
            '# Simulation regression baseline: make -C iadtm_ip regression',
            '# Rewrite with: python3 iadtm_ip/tools/run_regression.py --update-baseline',
            f'# date      {today}',
            f'# commit    {commit}',
            f'# host      {host}' + (f', --only {only}' if only else ''),
        ]
        header += [f'# tool      {t}' for t in tools]
    counts = {s: sum(r.status == s for r in rows.values()) for s in ('PASS', 'FAIL', 'TIMEOUT', 'NO_BENCH')}
    header.append('# totals    ' + ', '.join(f'{n} {s}' for s, n in counts.items()))
    header.append('# status\ttarget\tpath\tseconds\tevidence')
    body = [f'{r.status}\t{r.target}\t{r.path}\t{r.seconds}\t{r.evidence}'
            for _, r in sorted(rows.items())]
    path.write_text('\n'.join(header + body) + '\n')


def main():
    cores = os.cpu_count() or 4
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--list', action='store_true', help='list the entries and exit')
    parser.add_argument('--only', metavar='REGEX', help='run entries whose "path target" matches')
    parser.add_argument('-j', '--jobs', type=int,
                        help='directories run in parallel (default: up to 8, within the '
                             'compile-thread budget)')
    parser.add_argument('--gb-per-job', type=float, default=GB_PER_COMPILE_JOB,
                        help='memory budgeted per compile thread (default: %(default)s GB)')
    parser.add_argument('--timeout', type=int, default=1800,
                        help='seconds per entry, 0 for none (default: %(default)s)')
    parser.add_argument('--baseline', type=Path, default=DEFAULT_BASELINE)
    parser.add_argument('--manifest', type=Path, default=DEFAULT_MANIFEST)
    parser.add_argument('--log-dir', type=Path, default=DEFAULT_LOG_ROOT)
    parser.add_argument('--update-baseline', action='store_true',
                        help='rewrite the baseline from this run')
    parser.add_argument('--tools', action='store_true', help='print the tool inventory and exit')
    args = parser.parse_args()

    if args.tools:
        for name, version in tool_inventory():
            print(f'{name:<15} {version}')
        return 0

    entries, skip = discover(args.manifest)
    if args.only:
        entries = [e for e in entries if re.search(args.only, f'{e.path} {e.target}')]
    if args.list:
        for e in entries:
            print(f'{e.path} {e.target}')
        for directory, reason in sorted(skip.items()):
            print(f'{directory} (skipped: {reason})')
        print(f'{len(entries)} entries, {len(skip)} directories skipped')
        return 0
    if not entries:
        sys.exit('no entries to run')

    baseline = read_baseline(args.baseline)
    groups = {}
    for e in entries:
        groups.setdefault(e.path, []).append(e)
    # Longest directories first (from the baseline's times), so the tail of the run is short
    order = sorted(groups.values(), key=lambda g: -sum(
        baseline[e.key].seconds if e.key in baseline else args.timeout for e in g))

    prefer_oom_kill()
    run_dir = args.log_dir / datetime.datetime.now().strftime('run_%Y%m%d_%H%M%S')
    run_dir.mkdir(parents=True)
    free = available_gb()
    budget = cores if free is None else max(1, min(cores, int((free - RESERVE_GB) / args.gb_per_job)))
    if args.jobs is None:
        args.jobs = max(1, min(8, cores // 4, budget))
    build_jobs = max(1, budget // args.jobs)
    # CCACHE_DISABLE also covers Makefiles that do not include a shared tools.mk
    env = dict(os.environ, VERILATOR_BUILD_JOBS=str(build_jobs), CCACHE_DISABLE='1')
    print(f'{len(entries)} entries in {len(groups)} directories, --jobs {args.jobs} x '
          f'{build_jobs} compile threads'
          + (f' ({free:.0f} GB free at {args.gb_per_job:g} GB each)' if free is not None else '')
          + f', --timeout {args.timeout}; logs in {run_dir}')
    lock, done = threading.Lock(), [0]
    gate, last_start = threading.Lock(), [0.0]      # entries start one at a time

    def run_group(group):
        for e in group:
            with gate:
                # Let the last entry's compilers show in the free memory before looking
                time.sleep(max(0, last_start[0] + START_GAP_S - time.monotonic()))
                waited = wait_for_memory(build_jobs * args.gb_per_job)
                if waited:
                    print(f'waited {waited} s for free memory before {e.path} {e.target}', flush=True)
                last_start[0] = time.monotonic()
            run_entry(e, run_dir, args.timeout, env)
            with lock:
                done[0] += 1
                print(f'[{done[0]:>3}/{len(entries)}] {e.status:<8} {e.seconds:>5}s  '
                      f'{e.path} {e.target}', flush=True)

    with concurrent.futures.ThreadPoolExecutor(args.jobs) as pool:
        list(pool.map(run_group, order))

    regressions, fixed, known = [], [], []
    for e in sorted(entries, key=lambda e: e.key):
        old = baseline.get(e.key)
        if e.status == 'PASS':
            if old and old.status != 'PASS':
                fixed.append((e, old))
        elif e.status in FAILING:
            (known if old and old.status in FAILING else regressions).append((e, old))
        elif old and old.status == 'PASS':
            regressions.append((e, old))
    missing = [] if args.only else sorted(set(baseline) - {e.key for e in entries}
                                          - {(d, DEFAULT_TARGET) for d in skip})

    print()
    for e in sorted(entries, key=lambda e: e.key):
        if e.status != 'PASS':
            print(f'{e.status:<8} {e.path} {e.target}: {e.evidence}')
    print()
    totals = {s: sum(e.status == s for e in entries) for s in ('PASS', 'FAIL', 'TIMEOUT', 'NO_BENCH')}
    print('totals: ' + ', '.join(f'{n} {s}' for s, n in totals.items()))
    if baseline:
        print(f'against {args.baseline.relative_to(REPO) if args.baseline.is_relative_to(REPO) else args.baseline}: '
              f'{len(regressions)} regressions, {len(fixed)} fixed, {len(known)} known failures')
        for e, old in regressions:
            print(f'  REGRESSION {e.path} {e.target}: {old.status if old else "new"} -> {e.status} ({e.evidence})')
        for e, old in fixed:
            print(f'  fixed      {e.path} {e.target}: {old.status} -> PASS')
        for path, target in missing:
            print(f'  not run    {path} {target}: in the baseline, not discovered')
    print(f'logs: {run_dir}')

    if args.update_baseline:
        write_baseline(args.baseline, entries, baseline, args.only, args, skip)
        print(f'baseline written: {args.baseline}')
        return 0
    return 1 if regressions else 0


if __name__ == '__main__':
    sys.exit(main())
