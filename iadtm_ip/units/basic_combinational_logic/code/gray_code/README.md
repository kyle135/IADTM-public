# Gray Code

**Unit path:** `iadtm_ip/units/basic_combinational_logic/code/gray_code`

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

## Overview

Parameterizable combinational Gray-code encoder and decoder. Both modules use pure
combinational logic and share the pointer-width parameter `P` (default: 11 bits).

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/gray_code_encode.sv` | `gray_code_encode` | Implemented |
| `hdl/gray_code_decode.sv` | `gray_code_decode` | Implemented |

The encoder computes `gray = binary ^ (binary >> 1)`. The decoder reconstructs each
binary bit with a prefix XOR from the Gray-code MSB.

## Verification

`hvl/gray_code_tb.sv` is a directed, self-checking round-trip regression for the encoder
and decoder. The reusable source list is `inc/gray_code_filelist.mk`.

## Integration Notes

Gray-coded pointers are used by [`fifo_asynchronous`](../../../fifo/fifo_asynchronous/README.md)
to transfer read and write positions safely between clock domains.

## Known Issues / TODO

No unit-specific open item is recorded. See the repository issue index for shared work.
