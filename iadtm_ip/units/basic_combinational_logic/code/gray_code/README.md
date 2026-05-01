# Gray Code

**Unit path:** `iadtm_ip/units/basic_combinational_logic/code/gray_code`

## Overview

Parameterised combinational Gray-code encoder and decoder. Both modules implement bitwise
Gray-code conversion as pure combinational logic with no registers.

---

## HDL Files

| File | Module | Status |
|------|--------|--------|
| `hdl/gray_code_encode.sv` | `gray_code_encode` | **Complete** |
| `hdl/gray_code_decode.sv` | `gray_code_decode` | **Complete** |

---

## Module: `gray_code_encode`

Converts a binary pointer to Gray code.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | — | Pointer width in bits |

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `binary_in[N-1:0]` | input | N | Binary input |
| `gray_out[N-1:0]` | output | N | Gray-coded output |

**Encoding:** `gray_out[i] = binary_in[i] ^ binary_in[i+1]` (MSB passthrough).

---

## Module: `gray_code_decode`

Converts a Gray-coded pointer back to binary.

| Parameter | Default | Description |
|-----------|---------|-------------|
| `N` | — | Pointer width in bits |

| Port | Direction | Width | Description |
|------|-----------|-------|-------------|
| `gray_in[N-1:0]` | input | N | Gray-coded input |
| `binary_out[N-1:0]` | output | N | Binary output |

**Decoding:** `binary_out[i] = XOR(gray_in[N-1:i])` (prefix XOR from MSB).

---

## Verification

No testbench found.

---

## Known Issues / TODO

- [ ] Write a directed testbench: verify `encode(decode(x)) == x` and `decode(encode(x)) == x` for all N-bit values.
- [ ] Confirm parameter name and default value are defined in the HDL source.
- [ ] These modules are used in `fifo_asynchronous` for CDC pointer comparison — link the cross-reference.
