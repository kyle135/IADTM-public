Verilator 5.052 + fix for verilator#8346 (installed 2026-11-01)

Stock v5.052 (tag commit ea338be98e1e) with verilator-8346-chooseScheme.patch
applied to src/V3Delayed.cpp. In a process with timing controls (initial or
always with @/#/wait, or a fork branch), 5.052 commits two NBAs to one variable
in the same time step in source order, so `x <= 1; @(posedge clk); x <= 0;` in a
loop leaves x at 1. The patch picks a scheme that commits in execution order:
ShadowVarMasked for integral/packed variables, the dynamic commit queue for
unpacked arrays of integral, real or string elements. Other types keep
FlagUnique. Not upstream. Upstream fixed #8346 differently on master in bad936a
(2026-11-05); no release has it as of 2026-11-29 (latest tag v5.054). See VER-022
in ISSUES.md.

This folder (iadtm_ip/tools/verilator_nba8346/) is the repository copy of the
patch, this README and the reproducer. The installed build lives at
/NAS/tools/verilator/5.052-nba8346. Build it on the machine that runs it: a build
made on a newer distribution does not run on alm8compute (AlmaLinux 8, glibc 2.28).

Check:  verilator --binary --timing -Wno-fatal -Wno-lint --top-module t t_nba8346.sv
        obj_dir/Vt     -> "*-* All Finished *-*" here, 18 mismatches on stock 5.052

Verilator's vlt suite: every failure also fails on stock 5.052 (no lz4.h for FST,
no wavediff for VCD compares) except t_nba_hier, whose expected NBA scheme counts
change (simulation passes).

Rebuild:
  git -c core.autocrlf=false clone --depth 1 --branch v5.052 \
      https://github.com/verilator/verilator.git && cd verilator
  git apply <IADTM>/iadtm_ip/tools/verilator_nba8346/verilator-8346-chooseScheme.patch
  autoconf && ./configure --prefix=/NAS/tools/verilator/5.052-nba8346 \
      --with-solver="z3 --in"
  make -j8 && make install
  (z3 --in matches stock 5.052 on alm8compute, which finds z3 on PATH from
  oss-cad-suite. The original WSL build used /NAS/tools/z3/4.14.1/bin/z3.)

Use from the IADTM make flows:  make VERILATOR_HOME=/NAS/tools/verilator/5.052-nba8346 ...

upstream/ (2026-11-01, only under /NAS/tools/verilator/5.052-nba8346, not in this
repository): a fuller fix drafted against Verilator master ff86017, not posted, and
superseded by upstream's bad936a.
It also covers real, string, unpacked struct, whole-array and struct-array NBAs in
suspendable processes, which this 5.052 build still commits in source order.
PR.md is the draft text; Verilator requires a human to edit and post it.
