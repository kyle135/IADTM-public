# MIPS16e C program (exception bench T58)

`prog.c` is compiled for MIPS16e by GCC (`-mips16 -march=mips32r2 -O2`) and run by
`mips32_1_exception_tb` T58 (`make verilator_exception_check`) on a core built with
`MIPS16 = 1`. `start.S` (MIPS32) sets Status.BEV, puts the stack at the top of the bench's
stack RAM (kseg1 `0xA000_1000`-`0xA000_17FF`) and calls `test_main` (a JALX, since it is
MIPS16e); `test_main` writes its results to `0xA000_0100` (the bench's `dmem[0..13]`) and
calls the MIPS32 function `mix32` (a JALX the other way). GCC's code uses SAVE/RESTORE,
EXTEND, JRC and BTEQZ, and reads a constant table in the ROM through the data master.

The expected values are `prog.c` built for the host (`-DHOST`) and printed. To rebuild
the bench's `rom[]` lines and its `want` array after changing the program:

```sh
python3 mk_t58.py --cross /NAS/tools/mips-elf/bin/mips-elf-
```

The ROM now in the bench was built with GCC 15.3.0 (`/NAS/tools/mips-elf`).
