# cordic_stage

## Overview

`cordic_stage` implements one circular CORDIC rotation iteration as a combinational primitive.
It accepts the current `(x, y, angle)` state and produces the next-stage state using shift-add updates.

## File

- RTL: `../hdl/cordic_stage.sv`

## Parameters

- `D` (default `18`): signed coordinate width.
- `STAGE` (default `0`): iteration index controlling both shift amount and elementary angle.

## Interface

- Inputs: `i_x`, `i_y`, `i_angle`
- Outputs: `o_x`, `o_y`, `o_angle`

## Notes

- Rotation direction follows the sign of `i_angle`.
- Arithmetic right shifts are performed through `shift_rotate`.
- Add/subtract operations are performed through the fixed-point `add` block.
