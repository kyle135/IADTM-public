# Neo Geo — Software Setup

The tools and images the Neo Geo checks need, and how they were built on the
regression host. None of the outside images or toolchains is committed. See the
[README](../README.md) for the commands that use them.

Bench ROMs need a 68000 assembler and SDCC for the Z80. Use the `vasm` wrapper at
`mot_68000/sw/bin/vasm`, which builds vasm from source on first use; see the
[`mot_68000` README](../../../cpu/mot_68000/README.md). SDCC 4.6.0 is at `/NAS/tools/sdcc/4.6.0`,
which `iadtm_ip/inc/tools.mk` puts on `PATH` (`SDCC_HOME`). Its `bin/` wraps each tool to run
through a newer glibc, since `alm8compute` has 2.28 and SDCC needs 2.33; see its `README.txt`.

**ROM images:** benches take paths through Make variables, as `snes` does with `SNES_ROM`.
Repository tests use self-written ROMs and the open-source BIOS from
[ngdevkit](https://github.com/dciabrin/ngdevkit) (LGPL-3.0), built outside the repository
and never committed.

**ngdevkit:** building `nullbios` needs ngdevkit's `m68k-neogeo-elf` toolchain, built from
[ngdevkit-toolchain](https://github.com/dciabrin/ngdevkit-toolchain) (`5479fbf`; binutils
2.44, GCC 15.3.0, newlib 4.0.0) into `/NAS/tools/ngdevkit-toolchain` on 2026-12-06. It
needs no root: GCC builds GMP, MPFR and MPC in its tree, and `make ... MAKEINFO=true`
skips the manuals when texinfo is missing. Then, with the toolchain on `PATH`:

```bash
git clone -c core.autocrlf=false https://github.com/dciabrin/ngdevkit.git
cd ngdevkit && autoreconf -i
./configure --enable-external-toolchain --disable-examples
make -C include && make -C runtime libngdevkit.a libsyscalls.a
make -C nullbios rom/aes-bios.bin           # 128 KiB, byte-swapped
```

`core.autocrlf=false` matters where git converts line endings: CRLF breaks autoconf.
`nullbios` alone needs neither ngdevkit's SDCC nor gdb; the AES has no BIOS sound ROM.

**ngdevkit examples** (`make examples_check`) need the rest of ngdevkit, installed, and
its Z80 SDCC (SDCC 4.4.0 with ngdevkit's patches, `z80-neogeo-ihx-*`), built from the
same ngdevkit-toolchain tree into the same prefix (bison, flex, g++ and boost headers;
73 s with ccache). The examples' assets need ImageMagick's `convert`; without root,
Ubuntu 22.04's packages (`imagemagick-6.q16`, `libmagickcore-6.q16-6`,
`libmagickwand-6.q16-6`, `imagemagick-6-common`, `liblqr-1-0`, `libfftw3-double3`) were
fetched with `apt-get download`, unpacked with `dpkg -x` into `/NAS/tools/imagemagick`,
and run through a `bin/convert` wrapper that sets `LD_LIBRARY_PATH` and the
`MAGICK_*_PATH` variables. ngdevkit's `tiletool.py` imports `typing.Self` (Python 3.11);
with Python 3.10 the installed copy was patched to fall back to a string when it is
missing (it only annotates). On 2026-12-06:

```bash
cd ngdevkit-toolchain && make prefix=/NAS/tools/ngdevkit-toolchain MAKEINFO=true build/ngsdcc install-ngsdcc
cd ngdevkit && ./configure --prefix=/NAS/tools/ngdevkit --enable-external-toolchain --disable-examples
make build-tools && make install-tools install-pkgconfig   # not `make`: it builds emudbg for GnGeo
git clone -c core.autocrlf=false https://github.com/dciabrin/ngdevkit-examples.git
cd ngdevkit-examples && autoreconf -i && PKG_CONFIG_PATH=/NAS/tools/ngdevkit/share/pkgconfig ./configure
make -C 01-helloworld cart && make -C 02-sprite cart    # the ROMs in build/rom; the
                                                        # GnGeo zip after them fails, unneeded
```

with `/NAS/tools/ngdevkit/bin`, `/NAS/tools/ngdevkit-toolchain/bin` and the ImageMagick
wrapper's directory on `PATH`.

**The other examples** (03-18, Gate 9) build the same way (`make -C <example> cart`), with
two more fixes on 2026-12-06. ngdevkit's `paltool.py` imports `itertools.batched` (Python
3.12); the installed copy was patched to define it from `islice` when it is missing. The
sound examples convert their samples with SoX, including MP3 input; Ubuntu 22.04's
`sox`, `libsox3`, `libsox-fmt-base`, `libsox-fmt-mp3`, `libmad0`, `libid3tag0` and
`libopencore-amr*` packages were unpacked into `/NAS/tools/sox`, with a `bin/sox` wrapper
that sets `LD_LIBRARY_PATH`. SoX finds its format plugins through a directory compiled
into `libsox.so.3`, which `LTDL_LIBRARY_PATH` did not override, so that string was
patched in the unpacked copy to `/NAS/tools/sox/plugins`, a link to the plugins (the
original is kept as `.orig`). Every example then builds, 13 and 14 with a P2 ROM.

**MAME** (`make mame_check`, Gate 9) is MAME 0.242, Ubuntu 22.04's `mame` package with
`libportaudio2`, `libportmidi0`, `libpugixml1v5`, `libsdl2-ttf-2.0-0` and `libutf8proc2`,
unpacked with `dpkg -x` into `/NAS/tools/mame` and run through `bin/mame`, a wrapper that
sets `LD_LIBRARY_PATH` and SDL's dummy video and audio drivers, so it runs without a
display. `mame_check` runs its `aes` driver with `nullbios`'s `aes.zip` as the BIOS and
the `neogeo.xml` hash file ngdevkit writes beside each example's ROMs, and drives it with
`sw/ng_mame_dump.lua`. MAME warns that `neo-epo.bin` has the wrong checksum, which is
expected, as the image is `nullbios`, not the original BIOS. Two things about MAME 0.242
the scripts work around: in a `frame_done` callback, `screen:pixels()` gives the picture
drawn during the frame before, so the script numbers it that way, and `machine:exit()` from Lua crashes MAME while it shuts down, after the
files are written, so the recipe checks for the last frame's file rather than MAME's exit
status. `-wavwrite` records the sound with `-sound none` as well.

```bash
make -C 03-sprite-animation cart              # likewise 04-18
make mame_check NGDEVKIT=<ngdevkit> CART=<examples>/02-sprite/build/rom/02_sprite \
     MAME=/NAS/tools/mame/bin/mame JOY=08 JOY_FRAME=4
```

