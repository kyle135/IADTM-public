# CRC

**Unit path:** `iadtm_ip/units/crypto/crc`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../ISSUES.md).

## Overview

Parameterizable streaming cyclic redundancy check generator. The core supports selectable
CRC width, input word width, polynomial, initial value, reflection behavior, and final
XOR value. The default configuration is reflected IEEE CRC-32.

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/crc.sv` | `crc` | Implemented |

`data_valid` advances the accumulator, `data_last` finalizes the current message, and
`crc_valid` marks the resulting `crc_out`. An `init` pulse restarts the accumulator without
resetting the whole unit.

## Verification

`hvl/crc_tb.sv` is a directed, self-checking regression covering the IEEE CRC-32
`"123456789"` vector, a one-byte vector, mid-stream initialization, back-to-back
messages, and result-valid timing. `inc/crc_filelist.mk` provides the reusable source
list.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
