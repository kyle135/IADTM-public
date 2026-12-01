# ML505 — Sega Master System Console Image

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

A separate ML505 bitstream that runs the repository's Sega Master System console
([`iadtm_ip/units/consoles/sms`](../../../../iadtm_ip/units/consoles/sms/README.md))
instead of the MIPS design. The picture goes out on the DVI connector (the supplied
DVI-to-VGA adapter gives analog VGA as well) at 640x480 59.5 Hz: the SMS's 256x192
picture doubled to 512x384 and centred, with the border colour around it.

## Build and load

```bash
cd iadtm_fpga/xilinx/ml505_xc5vlx50t/sms
make bit                                   # about 15 minutes; ISE 14.7 and sv2v 0.0.13
make program-hs2                           # load over JTAG through a Digilent JTAG-HS2
make load                                  # the ball test (build/ball_bounce_vsync.sms)
make load SMS_ROM=/path/to/game.sms        # a cartridge (Sega mapper, up to 256 KB)
```

The bitstream does not depend on the cartridge. The cartridge ROM is kept in the
board's ZBT SRAM; after configuration the console waits in reset, and `make load`
converts the ROM (`scripts/sms_rom_to_sram_hex.py`), writes it into the SRAM over
JTAG with the NES image's loader (`../nes/scripts/nes_load_prg.py --sig 0x53`), reads
every block back and compares, and only then starts the console. To change games,
run `make load` again with another `SMS_ROM` (no new bitstream). The SRAM survives
the CPU RESET button but not a power cycle. Cartridge ROMs are the user's own files
and are never committed.

`scripts/sms_rom_to_sram_hex.py` removes a 512-byte copier header if there is one,
pads the ROM to a power of two and repeats it to fill the 256 KB, so mapper pages
past the end of a smaller cartridge read mirrors of it, as on a real cartridge.
ROMs over 256 KB do not fit (the SRAM holds one byte per word).

The default cartridge is the core's `sw/ball_bounce.c` built with `VBLANK_SYNC=1`
(`make rom`, SDCC 4.6.0): it polls the VDP status port for vblank and moves a 16x8
ball one pixel per frame. The core's own `ball_bounce_sprite.sms` moves the ball on
every main-loop pass, so that simulation captures stay short; on a monitor it is a
blur.

## Controls

| SMS | ML505 |
| --- | --- |
| D-pad | User buttons N, S, W, E |
| Button 1 | User button C (centre), or SW8 position 1 |
| Button 2 | SW8 position 2 |
| Pause | SW8 position 3 (on, then off: the console's NMI is on each press) |
| Reset | CPU RESET button (then `make load` is not needed again) |

LEDs 0-5 show the pad (Up, Down, Left, Right, Button 1, Button 2), LED 6 Pause and
LED 7 that the console is running. Player 2 is idle. There is no sound yet (the core's
1-bit PSG output is not connected).

## How it is put together

- `hdl/ml505_sms_top.sv`: a DCM makes 50 MHz from the 100 MHz oscillator and a
  flip-flop divides it by 2 for a 25 MHz BUFG that clocks the whole console. The
  core's VGA counters and Mode-4 renderer take one clock per pixel, so the 640x480
  frame is a real 59.5 Hz monitor timing, and the core divides the same clock by 7
  for the Z80 (3.571 MHz, the rate of the core's default 50 MHz / 14). The VDP's
  frame interrupt comes from the VGA frame, so the game runs locked to the picture
  and there is nothing to tear; no frame buffer is needed. The core's RGB and syncs
  come from the same counters in the same clock, so DE is counted from the syncs and
  all four are registered together into `../ip/ch7301c`.
- Cartridge ROM: the core is built with `SMS_EXTERNAL_ROM` and puts out the Sega
  mapper's byte address; `../nes/hdl/ml505_nes_prg_sram.sv` reads the SRAM at that
  address every 25 MHz clock (the byte is ready in 3 clocks; the Z80 takes it at
  least 7 later). The loader uses `../hdl/ml505_jtag_debug.sv` on USER1 (1064 bits,
  signature 0x53).
- `ml505_sms.ucf`: pins as the NES image's, and PERIOD constraints on the 25 MHz clock
  (40 ns) and the core's CPU clock (280 ns); paths between the two are not analyzed,
  as in the core's Quartus SDC.
- `Makefile`: sv2v over the core's own file list (`inc/sms_filelist.mk`) without the
  shared `true_dual_port_memory`, which XST cannot read.

## The SMS core under XST

These changes in the core keep the Quartus and Verilator builds unchanged (all
`verilator_check_all` checks pass):

- `CPU_DIV` parameter (default 14): the core's clock cycles per CPU clock. The
  default is the same 7-low, 7-high waveform as before.
- `SMS_EXTERNAL_ROM`: `sms_cpu_map` puts out the mapped ROM byte address
  (`o_ext_rom_adr`) and returns the board's byte (`i_ext_rom_rdat`) instead of its
  ROM array.
- `SMS_EXTERNAL_PAD`: the `$DC` port byte (`i_pad1_n`) and Pause (`i_pause_n`, the
  Z80's NMI) come from the board instead of the EP4CE6's two keys.
- `SMS_FULL_RENDER`: under `XILINX_ISE` the core used the Basys 2's 1-bit stub
  renderer (`sms_vdp_render_ise`); this define keeps the Mode-4 renderer.
- `sms_ram_dp` (the CRAM) infers its RAM under `XILINX_ISE`, as `sms_wram` and
  `sms_vram` already used block RAM primitives there.

## Status

| Cartridge | Result (2026-12-01) |
| --- | --- |
| `build/ball_bounce_vsync.sms` (the default) | Runs on the board: the ball moves smoothly, one pixel per 59.5 Hz frame, and bounces off the edges; the picture matches the simulated frames |
| `ball_bounce_sprite.sms` (the core's test ROM) | Runs on the board, the ball moving many pixels per frame, as the ROM is built to |
| Alex Kidd in Miracle World (128 KB, the user's cartridge) | Runs on the board: the game's picture comes up and a button press scrolls it. In simulation (the core's bench with the ROM inside) it services the frame interrupt every frame through about 10 s of title and demo. Not played further: with the board in a PCIe slot most of its buttons cannot be reached. No sound |

Bring-up found that a CPU read of the VDP status port always returned 0: the read
cleared the flags a clock before the Z80 took the byte, so a vblank poll never ended
(the ball froze). `sms_vdp_regs` now latches the byte a port read returns in the
clock of its side effect (status clear, or VRAM address increment), which fixes the
same early-increment fault on data-port VRAM reads. The ball test's two sprites also
showed the same right half twice: 8x16 sprites take only even tiles, so the left half
moved to tile 6.
