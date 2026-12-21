# Neo Geo — Software Setup

The tools and images the Neo Geo checks need, and how they were built on the
regression host. None of the outside images or toolchains is committed. See the
[README](../README.md) for the commands that use them.

The host is Ubuntu 26.04 (glibc 2.43, Python 3.14, GCC 15.2), without root. Everything
below was rebuilt there on 2026-12-13 under `/NAS/tools`, with sources in `/NAS/tools/src`.
Packages that are not installed were fetched with `apt-get download` and unpacked with
`dpkg -x`; each unpacked tool runs through a wrapper in its `bin/` that sets
`LD_LIBRARY_PATH` and any search paths.

## Assemblers and compilers

**68000:** use the `vasm` wrapper at `mot_68000/sw/bin/vasm`, which runs vasm 2.0f from
`mot_68000/sw/tools/vasm/` (ignored by git). The wrapper builds it from source on first
use, but since late November 2026 vasm's author no longer offers the source for public
download (it is sent by email on request), so the download in `mot_68000/sw/Makefile`
fails. On this host the ignored vasm 2.0f binary already in `mot_68000/sw/bin/` was copied
to `sw/tools/vasm/vasmm68k_mot`. See the [`mot_68000` README](../../../cpu/mot_68000/README.md).

**Z80:** SDCC 4.6.0 at `/NAS/tools/sdcc/4.6.0`, which `iadtm_ip/inc/tools.mk` puts on
`PATH` (`SDCC_HOME`). Built from `sdcc-src-4.6.0.tar.bz2` (SourceForge, sha256
`5fd6a93e…4973b6`) with Boost headers from Ubuntu's `libboost1.90-dev`, unpacked into
`/NAS/tools/boost`:

```bash
CPPFLAGS=-I/NAS/tools/boost/usr/include ../sdcc-4.6.0/configure --prefix=/NAS/tools/sdcc/4.6.0 \
    --disable-pic14-port --disable-pic16-port --disable-ucsim --disable-sdcdb --disable-non-free
make -j8 && make install
```

**ROM images:** benches take paths through Make variables, as `snes` does with `SNES_ROM`.
Repository tests use self-written ROMs and the open-source BIOS from
[ngdevkit](https://github.com/dciabrin/ngdevkit) (LGPL-3.0), built outside the repository
and never committed.

## ngdevkit

ngdevkit needs its `m68k-neogeo-elf` toolchain, built from
[ngdevkit-toolchain](https://github.com/dciabrin/ngdevkit-toolchain) (`5479fbf`; binutils
2.44, GCC 15.3.0, newlib 4.0.0) into `/NAS/tools/ngdevkit-toolchain` on 2026-12-06, and its
Z80 SDCC (SDCC 4.4.0 with ngdevkit's patches, `z80-neogeo-ihx-*`), built into the same
prefix from the same tree on 2026-12-13. Neither needs root: GCC builds GMP, MPFR and MPC
in its tree, `MAKEINFO=true` skips the manuals, and SDCC takes Boost from `CPPFLAGS`:

```bash
cd /NAS/tools/src/ngdevkit-toolchain
CPPFLAGS=-I/NAS/tools/boost/usr/include \
    make -j4 prefix=/NAS/tools/ngdevkit-toolchain MAKEINFO=true build/ngsdcc install-ngsdcc
```

ngdevkit itself (`6962480`) is installed into `/NAS/tools/ngdevkit`. Its source tree,
`/NAS/tools/src/ngdevkit`, is what the checks take as `NGDEVKIT`, since they read
`nullbios/rom/aes-bios.bin` and `aes.zip` from it. `autoreconf` needs `pkg.m4`, which the
unpacked pkgconf below provides:

```bash
export PATH=/NAS/tools/ngdevkit-toolchain/bin:/NAS/tools/pkgconf/bin:$PATH
export ACLOCAL_PATH=/NAS/tools/pkgconf/usr/share/aclocal
git clone -c core.autocrlf=false https://github.com/dciabrin/ngdevkit.git
cd ngdevkit && autoreconf -i
./configure --prefix=/NAS/tools/ngdevkit --enable-external-toolchain --disable-examples
make build-tools && make install-tools install-pkgconfig   # not `make`: it builds emudbg for GnGeo
```

`build-tools` also builds `nullbios/rom/aes-bios.bin` (128 KiB, byte-swapped) and
`aes.zip`. `core.autocrlf=false` matters where git converts line endings: CRLF breaks
autoconf. The AES has no BIOS sound ROM. With Python 3.14, ngdevkit's `tiletool.py` and
`paltool.py` run unpatched (on the old Python 3.10 host they needed `typing.Self` and
`itertools.batched` fallbacks).

## Asset tools

The examples' assets need `pkg-config`, ImageMagick's `convert` and SoX. From Ubuntu
26.04's packages, with only the dependencies not already installed:

| Prefix | Packages | Wrapper |
| --- | --- | --- |
| `/NAS/tools/pkgconf` | `pkgconf`, `pkgconf-bin`, `libpkgconf7` (2.5.1) | `bin/pkg-config` |
| `/NAS/tools/imagemagick` | `imagemagick`, `imagemagick-7.q16`, `imagemagick-7-common`, `libmagickcore-7.q16-10`, `libmagickwand-7.q16-10`, `liblqr-1-0`, `libraw23t64` (7.1.2) | `bin/magick`, and `convert`, `identify`, `mogrify`, `composite`, `montage` as links to it; sets the `MAGICK_*_PATH` variables |
| `/NAS/tools/sox` | `sox`, `libsox-ng3`, `libsox-fmt-base`, `libsox-fmt-mp3`, `libmad0`, `libid3tag0`, `libopencore-amrnb0`, `libopencore-amrwb0` (`sox_ng` 14.7.0.9) | `bin/sox` |

SoX finds its format plugins through a directory compiled into `libsox_ng.so.3`, which
`LTDL_LIBRARY_PATH` does not override, so that string was patched in the unpacked copy to
`/NAS/tools/sox/plugins`, a link to the plugins (the original is kept as `.orig`).

## ngdevkit examples

[ngdevkit-examples](https://github.com/dciabrin/ngdevkit-examples) (`0c64698`) is in
`/NAS/tools/src/ngdevkit-examples`, which the checks take as `NGEX`. `PKG_CONFIG_PATH` must
be exported for `make` as well as for `configure`: without it the Z80 include path comes
out empty and the sound driver fails to assemble (`.include file error`).

```bash
export PATH=/NAS/tools/ngdevkit/bin:/NAS/tools/ngdevkit-toolchain/bin:/NAS/tools/pkgconf/bin:/NAS/tools/imagemagick/bin:/NAS/tools/sox/bin:$PATH
export PKG_CONFIG_PATH=/NAS/tools/ngdevkit/share/pkgconfig ACLOCAL_PATH=/NAS/tools/pkgconf/usr/share/aclocal
git clone -c core.autocrlf=false https://github.com/dciabrin/ngdevkit-examples.git
cd ngdevkit-examples && autoreconf -i && ./configure
for e in 0[1-9]-* 1[0-8]-*; do make -C $e cart; done   # the ROMs in <example>/build/rom
```

Every example builds, 13 and 14 with a P2 ROM; `04-palette`'s ROMs are named
`03_palette`. Each `make` still exits 2 afterwards, at the GnGeo zip
(`original GnGeo hash file not found`), which the checks do not use.

## ymfm

`fm_ref_check` takes [ymfm](https://github.com/aaronsgiles/ymfm)'s source as `YMFM`:
`/NAS/tools/src/ymfm` (`7c14828`), a plain clone.

## MAME

`make mame_check` (Gate 9) uses MAME 0.242: Ubuntu 22.04's `mame_0.242+dfsg.1-1` package,
with 22.04's `libflac8`, `liblua5.3-0`, `libportmidi0` and `libutf8proc2` (the rest come
from the host), unpacked into `/NAS/tools/mame` and run through `bin/mame`, a wrapper that
sets `LD_LIBRARY_PATH` and SDL's dummy video and audio drivers, so it runs without a
display. The host's own `mame` (`/usr/games/mame`) is 0.285, not the version the scripts
were written for.

`mame_check` runs MAME's `aes` driver with `nullbios`'s `aes.zip` as the BIOS and the
`neogeo.xml` hash file ngdevkit writes beside each example's ROMs, and drives it with
`sw/ng_mame_dump.lua`, which also logs the Z80's YM2610 writes (`ym.txt`) for
`ng_snd_replay_tb` to play. MAME warns that `neo-epo.bin` has the wrong checksum, which is
expected, as the image is `nullbios`, not the original BIOS. Two things about MAME 0.242
the scripts work around: in a `frame_done` callback, `screen:pixels()` gives the picture
drawn during the frame before, so the script numbers it that way, and `machine:exit()`
from Lua crashes MAME while it shuts down, after the files are written, so the recipe
checks for the last frame's file rather than MAME's exit status. `-wavwrite` records the
sound with `-sound none` as well.

`make game_check` (commercial games) also runs the `aes` driver, with the original AES system
ROM (`neo-epo.bin`), `sw/ng_mame_game.lua` and the host MAME's `neogeo.xml`, from a ROM path
the user fills with the game's set. MAME needs a set as dumped; for a `.neo` file that means
splitting it into the files `neogeo.xml` names, which the checksums then confirm.

`sw/ng_mame_roms.lua` has MAME write out the decrypted ROMs of an encrypted set, for the
board's image tool. It needs the game's own driver (`mame garou`), where MAME decrypts in its
memory regions; with `aes -cart1` they stay encrypted. That driver wants an arcade system
ROM, but does not run it for this, so `nullbios`'s directory will do.

## Simulator

`bios_boot_check`, `cart_check`, `examples_check` and `mame_check` run on `NG_SIM`:
Questa when `QUESTA_HOME` holds it, otherwise Verilator 5.052. Questa was installed on the
Windows side of the old WSL host (`/mnt/c`) and is not on this one, so these checks run on
Verilator here.

```bash
N=/NAS/tools/src/ngdevkit; X=/NAS/tools/src/ngdevkit-examples
make bios_boot_check NGDEVKIT=$N
make examples_check NGDEVKIT=$N NGEX=$X
make mame_check NGDEVKIT=$N CART=$X/02-sprite/build/rom/02_sprite \
     MAME=/NAS/tools/mame/bin/mame JOY=08 JOY_FRAME=4
make fm_ref_check YMFM=/NAS/tools/src/ymfm
```
