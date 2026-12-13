# Yaul-built programs on `hit_sh2` (Saturn Gate 1)

`make sh2_yaul` (in `consoles/ss`) builds [`yaul_smoke.c`](yaul_smoke.c) against
[Yaul](https://github.com/yaul-org/libyaul) (libyaul, MIT), and runs it on `hit_sh2` and
on `sw/tools/sh2_ref.py` in both the trace suite and the timing suite.

## What runs

| File | Role |
| --- | --- |
| [`yaul_smoke.c`](yaul_smoke.c) | Calls the parts of libyaul that need only the CPU: libc (`snprintf`, `strtol`, the string functions), the CRC-8 and xorshift PRNG, and fix16 (multiply with `DMULS.L`, square root, the sine table, 3 x 3 matrices). Each check has an answer known apart from Yaul; `main` returns 0 or the number of the first failed check |
| [`start.S`](start.S) | The startup: `sw/cpu/sh2_test.inc`'s vectors and handlers, `.bss` cleared, `main` called, its return value stored as the status |
| [`yaul_trace.ld`](yaul_trace.ld) | Links everything from address 0 in the bench's 1 MB (Yaul's own `yaul.x` links at H'06004000); `.uncached` runs from the cache-through area, as in `yaul.x` |

It is compiled as Yaul compiles a program (`-std=c11 -O2`, `yaul.specs`: `-m2 -mb
-ffreestanding -ffast-math -flto -ffunction-sections ...`) and linked with `libyaul.a`
and `libgcc.a`.

Yaul's own startup (`crt0.o`, `__sys_init` in `init.o`) is not used yet. It installs
handlers through the BIOS's function table at H'06000310 (Gate 3), clears VDP1's memory
with the on-chip DMAC (Gate 2) and waits for VDP2's vertical blank (Gate 6). Nor are
fix16 division and the trigonometry that divides, which use the on-chip DIVU (Gate 2).

## Installing libyaul

The `sh-elf` toolchain (`/NAS/tools/sh-elf`, built by `/NAS/tools/src/sh-elf/build.sh`)
needs C++ for libyaul: GCC is configured with `--enable-languages=c,c++` (the compiler
only; libyaul brings its own C++ support). Then, with the source in
`/NAS/tools/src/libyaul`:

```sh
cat > /NAS/tools/src/yaul.env <<'ENV'
export YAUL_INSTALL_ROOT=/NAS/tools/sh-elf      # the toolchain
export YAUL_PROG_SH_PREFIX=sh-elf
export YAUL_ARCH_SH_PREFIX=sh-elf
export YAUL_ARCH_M68K_PREFIX=m68keb-elf
export YAUL_PREFIX=/NAS/tools/yaul              # where libyaul installs
export YAUL_BUILD_ROOT=/NAS/tools/src/libyaul-build
export YAUL_BUILD=build
export YAUL_OPTION_MALLOC_IMPL=tlsf
export SILENT=1 NOCOLOR=1 DEBUG_RELEASE=1
ENV
source /NAS/tools/src/yaul.env
make -C /NAS/tools/src/libyaul install-release
```

That installs the headers, `libyaul.a` and the specs in `/NAS/tools/yaul/sh-elf`, the
Makefile's default `YAUL_ROOT`. Built and run on 2026-12-12 from libyaul `e509124`
(2026-12-09).
