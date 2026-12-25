# First board run: SGI IRIS 4D/70 on the QMTECH EP4CGX150

> Gate 9 of [`FEAT-088`](https://github.com/kyle135/IADTM-public/issues/257). The goal is the PROM's
> `>>` prompt on the board. This image has never been on a board. What it holds and how it is built:
> [README](README.md).

Part A gets to the prompt with three power-on tests, part B runs every test, and part C adds the disk. Parts A
and B need only the bare core board.

## What you need

- The QMTECH EP4CGX150 core board, **with nothing on its J4 and J5 headers**.
- A 5 V supply for the **DC5V POWER** barrel jack. The USB cable alone leaves the FPGA in reset.
- A USB-Blaster on the JTAG header.
- A USB-C cable to the connector marked **USB POWER & USART** (the console).
- A computer with Quartus 18.0 **and a licence valid for that computer**, `make` and Python 3, and a serial
  terminal.
- SGI's 4D1-3.0 PROM, `ip4prom.070-009x-009.bin`, 262,144 bytes, MD5
  `95ffd9674ec1047bbb6f6e625b3dc39f`. Use this version first: 2.1 also works, and 3.1 shows a menu instead of
  `>>`.

The board has two keys and no switches. **KEY0** (SW1) resets the machine. KEY1 does nothing here. From SW1's
end the LEDs are D3 (power), D2 (disk) and D1 (driven by the PROM).

## Part A: the prompt

### 1. Build the image

Take the latest `main`. It must include CHANGELOG 7.99: without 7.64 Quartus stops with errors, and 7.99
corrects the FPU.

Quartus Standard needs a licence that Altera issued for the computer it runs on. Tell it where the file is;
this Makefile does not:

```sh
export LM_LICENSE_FILE=/path/to/license.dat
```

Quartus checks the licence first, so a problem shows within seconds of starting the build:

- `Error (292025): License file is not specified.` `LM_LICENSE_FILE` is not set in this shell.
- `Error (292028): Specified license is not valid for this machine.` The licence is not for this
  computer. Get one from Altera's licensing centre for it.

Quartus Lite is free and needs no licence file. It has not been tried with this image: check first that its device
list has EP4CGX150DF27I7.

Then build, in the same shell:

```sh
git pull --ff-only
cd iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150/sgi_iris_4d70
make build PROM=/path/to/ip4prom.070-009x-009.bin \
     NVRAM_SET="--set console=d --set bootmode=m" QUARTUS=/path/to/quartus/bin
```

It must end without `TIMING NOT MET`, and leave `/tmp/sgi_iris_4d70_top/sgi_iris_4d70_top.sof`. That file holds a
copy of SGI's PROM: don't commit or share it.

### 2. Set up the board

1. Start with the board unpowered: barrel jack out, USB-C out, no key held, J4 and J5 empty.
2. Connect the USB-Blaster.
3. Connect the USB-C cable.
4. Plug in the 5 V barrel jack. D3 lights.
5. Run `jtagconfig`. It must list `028040DD EP4CGX150`. If the chain is reported broken, check the barrel jack.

### 3. Open the console

Open it before loading the image, so nothing is missed: **9600 baud, 8 data bits, no parity, 1 stop bit, no flow
control**. The port is the CH340 (`1a86:7523`): a COM port on Windows, `/dev/ttyUSB`*n* on Linux.

```sh
ls -l /dev/serial/by-id/        # find the CH340's port
screen /dev/ttyUSB0 9600        # leave with Ctrl-A, then K
```

If Linux refuses the port, add yourself to the `dialout` group and log in again.

### 4. Load the image

```sh
make program QUARTUS=/path/to/quartus/bin
```

The machine starts by itself as soon as the image is loaded. Over about 5 seconds the console should show:

```text
Starting power-on tests:
Console DUART                   PASSED.
Memory walking bit              PASSED.
Memory address uniqueness       PASSED.

Monitor Version 4D1-3.0 PROM IP4 OPT Mon Jan  4 12:19:34 PST 1988 SGI
Memory size: 8388608 (0x800000) bytes
Icache size: 65536 (0x10000) bytes
Dcache size: 32768 (0x8000) bytes
>>
```

At the prompt the PROM keeps switching D1 on and off. D2 stays dark.

**If the text appears and the prompt answers Return, the Gate 9 goal is met.**

### 5. Try the prompt

1. Type `help` and Return: a list of commands, from `auto` to `warm`.
2. Type `printenv` and Return: it must include `bootmode=m` and `console=d`.
3. Press KEY0 and let go. The text of step 4 must come again, the same.
4. Press KEY0 four more times, waiting for `>>` each time. Every run must pass.

## Part B: every power-on test

No second build is needed: the setting is changed at the prompt and survives KEY0, but not a power-off.

1. At `>>`, type `setenv bootmode d` and Return.
2. Type `printenv` and Return, and check for `bootmode=d`.
3. Press KEY0 and let go.
4. Wait for `>>`. It should take about 50 seconds (an estimate). The console stays quiet for several seconds at a
   time in the DUART and SCSI tests.

After `Starting power-on tests:` these twelve must say `PASSED.`:

```text
Console DUART                       VME interface
Memory walking bit                  Non-Volatile memory
Memory address uniqueness           Timer/Clock
Parity mechanism                    DUARTs 0, 1, and 2
Data and Instruction Caches         Local I/O Interrupt
CPU Address Translation (TLB)       Floating Point Unit
```

These lines after them are normal:

- `Controller: 0  No SCSI devices found`: there is no card.
- The ID PROM is all zeros, and the SYSTEM ID PROM has `0001` in it.
- `Test freq gen # 0 1 2 3 4 5`: the sound chip is not there, and the PROM cannot tell.

## If it goes wrong

Take the first line that fits. Copy the whole console text before pressing anything.

| What you see | Likely cause | Try |
| --- | --- | --- |
| `Error (292025)` or `Error (292028)` from the build | The Quartus licence | Part A, step 1 |
| `quartus_pgm` finds no device, or a broken chain | No 5 V on the barrel jack, or the cable | Check D3 and the jack, then `jtagconfig` |
| Nothing on the console, D1 never changes | The image is not running | Load it again; check that `quartus_pgm` says it succeeded; press KEY0 |
| Nothing on the console, D1 changes | The serial link | Check the port and 9600 8N1; close other programs using it |
| Wrong characters | Baud rate, or another image | Set 9600 8N1; load the image again |
| Stops after `Console DUART`, or a memory test says `FAILED.` | The SDRAM, never tried with this design | Note the `Address`, `Expected` and value lines; press KEY0 twice and see whether the address repeats |
| `Parity mechanism` or a cache test fails, memory passes | The parity flags or the caches | Note the text; run part B again |
| The same test fails every time | A design fault | Keep the text: that test can be run in simulation |
| A different test fails each time | Timing, power or the SDRAM | Build with `SEED=2`; try another 5 V supply |
| Output stops and Return does nothing | A hang | Note the last line and whether D1 still changes; press KEY0 |

After a failed test the PROM sets `bootmode` to `e`, and from then on KEY0 runs only the first three tests. For every
test again, type `setenv bootmode d`, or load the image again and repeat part B.

## Part C: the disk (needs the I/O board)

The microSD module sits on the [I/O board](../../../boards/cyclone_iv_ep4cgx150_io_board/README.md), which has not
been built. **Don't wire the module to J5 by hand from this page.** Once the I/O board is made and its 3.3 V has been
measured without modules:

1. Make the test disk: `make monitor_check PROM=/path/to/ip4prom.070-009x-009.bin` leaves
   `/tmp/sgi_iris_4d70_top/monitor/disk.img`. It needs Verilator and the MIPS toolchain.
2. Put a microSD card in the computer and find its name with `lsblk`. **The next command erases that whole device**,
   so check the size and name twice:
   `sudo dd if=disk.img of=/dev/sdX bs=1M conv=fsync`
3. Unplug the barrel jack and the USB-C cable. Fit the I/O board and the card.
4. Repeat steps 2 to 4 of part A. The image is lost at power-off, so it must be loaded again.
5. At `>>`, type `boot -f dksc(0,1,8)dkboot` and Return. D2 lights while blocks are read, and the console must show:

```text
12640+0+0 entry: 0x80100000

dkboot: loaded from SCSI disk by the WD33C93 and IP4 DMA
dkboot: 12 KB pattern read back from 25 blocks: good
exit(0) called
```

If D2 blinks quickly, the card is giving errors and the block is being tried again.

## What to write down

| Item | Result |
| --- | --- |
| Commit built (`git rev-parse --short HEAD`), and worst setup and hold slack | |
| Part A: prompt reached? Seconds from loading to `>>` | |
| Part A: KEY0 runs that passed, of 5 | |
| Part B: tests that passed, of 12. Seconds from KEY0 to `>>` | |
| Console text of the first run of each part, saved to a file | |
| Anything odd: LEDs, stray characters, heat | |

With those, Gate 9 can be marked in the [unit README](../../../../../iadtm_ip/units/computer/sgi_iris_4d70/README.md).
