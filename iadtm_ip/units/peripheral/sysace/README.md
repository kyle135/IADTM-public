# sysace

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../ISSUES.md).

Xilinx SystemACE CompactFlash controller MPU-interface driver, used by the
ML505 board's Gate 5.

- Generic async MPU bus master: `hdl/sysace_mpu_controller.sv`
- Device-detection + read-path BIST: `hdl/sysace_bist.sv`

## ⚠️ Register map is unverified

`sysace_mpu_controller` only knows how to run one addressed async read/write
cycle (CEN#/OEN#/WEN# timing) - it has no SystemACE-specific knowledge and is
solid regardless of register semantics.

`sysace_bist`, however, encodes the SystemACE CONTROLREG/STATUSREG/MPULBA/
DATABUFFER/VERSIONREG register offsets and the MPULOCKREQ/MPULOCK/CFDETECT/
DATABUFRDY bit positions **from memory, without the Xilinx DS080/UG080
datasheet in hand**. Every one of those constants is marked `UNVERIFIED` in
the source and must be checked against the real datasheet before this is
trusted against hardware. Until then, treat `o_device_detect` /
`o_cf_present` / `o_read_pass` as "the bus sequenced without a bus-level
lockup", not as a real pass/fail signal.

## Known Issues / TODO

- Get the actual DS080/UG080 register map and fix every `UNVERIFIED`
  constant in `sysace_bist.sv`.
- No HVL testbench yet (see `NO_HVL.md`).
- No golden-data check on the sector-read path (the BIST drains
  `DATABUFFER_WORDS` words and discards them - it has no known-good CF card
  contents to compare against).
