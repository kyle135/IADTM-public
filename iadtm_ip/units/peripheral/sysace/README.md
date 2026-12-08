# sysace

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

Xilinx SystemACE CompactFlash controller MPU-interface driver, used by the
ML505 board's Gate 5.

- Generic async MPU bus master: `hdl/sysace_mpu_controller.sv`
- Device-detection + read-path BIST: `hdl/sysace_bist.sv`

## Register map

`sysace_mpu_controller` only knows how to run one addressed async read/write
cycle (CEN#/OEN#/WEN# timing) - it has no SystemACE-specific knowledge and is
solid regardless of register semantics.

`sysace_bist`'s CONTROLREG/STATUSREG/MPULBA/SECCNTCMDREG/DATABUFFER/
VERSIONREG offsets and MPULOCKREQ/MPULOCK/CFDETECT/DATABUFRDY bit positions
were originally written from memory without the Xilinx DS080/UG080 datasheet
in hand, and were **wrong** (offsets for CONTROLREG/MPULBA/DATABUFFER, and
bit positions for MPULOCKREQ/CFDETECT/CFGDONE/DATABUFRDY, all didn't match
the real map). Since DS080/UG080 itself was unreachable, the register map is
now instead cross-derived from two real, locally-installed Xilinx EDK 14.7
sources (not memory, not guesswork - see `sysace_bist.sv`'s file header for
the full derivation): `sysace_v2_00_a`'s low-level driver header
(`xsysace_l.h`, which explicitly targets the real MPU port and gives byte
offsets/bit masks), cross-checked against `xps_sysace_v1_01_a`/
`sysace_common_v1_01_a`'s reference VHDL (whose address-generation logic
proves the 7-bit MPU address bus is a direct byte address, confirming those
offsets apply as-is). The read-sector sequence was also missing the
SECCNTCMDREG "issue read command" write that real hardware requires before
DATABUFRDY will ever assert - now added (`CMD_READDATA_1SECTOR`).

Still not verified: DS080/UG080 itself (in case the two EDK sources
themselves have drifted from the datasheet), and real hardware bring-up.
Until tested on the actual board, treat `o_device_detect` / `o_cf_present` /
`o_read_pass` as "the bus sequenced without a bus-level lockup", not as a
real pass/fail signal.

## Known Issues / TODO

- Get the actual DS080/UG080 register map to independently confirm the two
  EDK sources used above.
- Bench: `hvl/sysace_mpu_controller_tb.sv` (`make verilator_all`, passes in Verilator 5.48): MPU bus timing against a SystemACE model, and the BIST with four card states.
- No golden-data check on the sector-read path (the BIST drains
  `DATABUFFER_WORDS` words and discards them - it has no known-good CF card
  contents to compare against).
- `DATABUFFER_WORDS` must stay at its default of 16 (32 bytes/one buffer
  refill) - the real controller only guarantees `DATABUFRDY` covers one
  32-byte refill at a time (see `sysace_bist.sv`), so raising this parameter
  without adding a re-poll-every-32-bytes loop would read stale data on real
  hardware.
- `MPULBAREG`'s high word (bits 16-27 of the 28-bit LBA) isn't modeled -
  only sectors 0-65535 are reachable, which is fine for this BIST's sector-0
  test but would need fixing for general sector access.
