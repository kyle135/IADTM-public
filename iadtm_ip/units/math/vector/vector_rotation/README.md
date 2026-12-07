# vector_rotation

> **Repository tracker:** Task status, category, and priority are maintained in the
> [central issue index](../../../../../ISSUES.md).

Despite the name, this is not a geometric vector rotation (see
[cordic](../../fixed_point/cordic/README.md) for that). The RTL rotates the bits of a
`WIDTH`-bit word: left when `direction` is 0, right for any other value, by
`shift_amount` (3 bits, so 0 to 7) modulo `WIDTH`. The fixed point `shift_rotate` unit
does the same with a full-width amount. Nothing in the repository instantiates it
(`FEAT-056`).

## Interface

| Name | Direction | Width | Description |
|---|---|---:|---|
| `vector_in` | Input | `WIDTH` | Word to rotate |
| `direction` | Input | 2 | 0 = rotate left, otherwise rotate right |
| `shift_amount` | Input | 3 | Rotate distance, taken modulo `WIDTH` |
| `vector_out` | Output | `WIDTH` | Rotated word |

`WIDTH` defaults to 8.

## Verification

`hvl/vector_rotation_tb.sv` rotates `0x00` and checks for `0x00`, which any rotation
gives, so the bench checks nothing about the rotation (`FEAT-056`).

## Files

- `hdl/vector_rotation.sv`
- `hvl/vector_rotation_tb.sv`
- `inc/vector_rotation_filelist.mk`
