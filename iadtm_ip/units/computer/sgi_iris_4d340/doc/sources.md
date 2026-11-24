# Source Material (Gate 0)

The images and media below are SGI's copyrighted firmware and software. They are not
stored in this repository; benches and board builds take their paths as parameters.

## CPU PROM

Downloaded on 2026-11-24 from
[`IP15_4D420/`](https://www.vdheijden-messerli.net/sgistuff/nekochan/prom/IP15_4D420/).

| File | Bytes | SHA-256 |
| --- | --- | --- |
| `ip15prom.070-040x-008.bin` | 131,072 | `49036d7d12b022494721b2666a6443306e4610946794043b2b35037d1df84010` |
| `ip15-capture.txt.gz` | 395,254 | `e20493e5d7e143fb99cf5164d3ab94eda214350d6e7c008137c98b7b3bf7b621` |
| `version.txt` | 318 | `316197320c6041b131bbeb64ef0a556606e25ac58cd3aa108bdde3214c5b2e26` |

- Part number 070-040x, revision **-008**. One image serves IP5, IP7 and IP9 boards; it
  holds three version strings and picks one from the board-type register (see
  [prom_analysis.md](prom_analysis.md#board-type)):
  `Version 4.0 IP7 OPT Fri Apr 26 17:12:22 PDT 1991 SGI`. The command monitor reports
  itself as `PROM Monitor SGI Version 4.0 PROM IP5 OPT Apr 22, 1991`.
- Despite the folder name, the strings name no IP15. Owners report that IP15 boards run
  the same PROM family; a later revision (-010, Version 4.0.1, Aug 1992) exists but has
  not been found as a file.
- CRC-32 `7290eb66`, SHA-1 `af4285e8db2a9b44fd0fb8a1df4f92faffe87e45`: the same image
  MAME's `iris_power.cpp` (4D/410) lists.
- The `.bin` is a flat big-endian image of the CPU's view at `0xBFC0_0000`: no byte swap
  or EPROM de-interleave is needed. The first word, `0x0BF00080`, is `j 0xBFC00200`.
- `ip15-capture.txt` is a serial console log from a two-CPU, 64 MB IP7 system: the
  power-on banner and diagnostics, the System Maintenance Menu, the command monitor's
  `version`, and `dump -w -x 0xbfc00000:0xbfd00000`. `tools/cmpdump.py` checks the dump
  against the `.bin`: every word of the 128 KB matches, and the board repeats the image
  every 128 KB through `0xBFC7_FFFF`, where the dump stops. Its first 30 lines are the
  reference output for Gates 10-12.

## IO board PROM

Not obtained; it is now the blocker. The command monitor (System Maintenance Menu,
`>>`) is in this image: the CPU PROM copies it into memory at `0x1060_0000` and checks
that it starts with a jump table ([prom_analysis.md](prom_analysis.md#how-far-the-prom-runs-in-the-model)).

What is known, from a search on 2026-11-24:

- A dump exists. In [irixnet thread 318](https://forums.irixnet.org/thread-318.html)
  (2018) a member posted, as forum attachments, images of the EPROMs pulled from an
  IO3B, containing `SGI Version 4.0.1 PROM IP5 OPT Aug 28, 1992`. The attachments are
  hidden from visitors who are not logged in, so they could not be fetched here.
- Per the same thread, one IO PROM image works on IO2, IO3 and IO3B boards; the IO3B
  always carries the last revision (EPROM part numbers ending -010); the board has four
  IO PROM chips; and the IO and CPU PROMs "must match". The matching CPU PROM is
  070-040x-**010** (Version 4.0.1, Aug 28 1992); this repository's analysis uses
  **-008** (Version 4.0, Apr 26 1991). Whether -008 accepts a 4.0.1 monitor is
  untested: the load check in `fn_BFC053EC` tests only the jump table, not a version.
- Not found: the [PROM archive](https://www.vdheijden-messerli.net/sgistuff/nekochan/prom/)
  (CPU PROMs only), archive.org, bitsavers, and MAME, whose skeleton PowerSeries
  driver (`src/mame/sgi/iris_power.cpp`, a 4D/410) lists only the -008 CPU PROM
  (`CRC(7290eb66) SHA1(af4285e8db2a9b44fd0fb8a1df4f92faffe87e45)`).
- The [sgistuff.net IO3B page](http://www.sgistuff.net/mirrors/sgi/io3b.html) covers
  the R3000/R4000 jumper only.

To get it: log in to the irixnet forum and download the thread's attachments, or ask
the owners in that thread (the IO3B poster, or the archive's owner, who has dumped
"several revisions of the PowerSeries PROMs"). A -010 CPU PROM from the same source
would remove the version question.

## IRIX

Not obtained.
