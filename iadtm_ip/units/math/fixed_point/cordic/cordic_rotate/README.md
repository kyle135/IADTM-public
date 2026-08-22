# cordic_rotate

## Overview

`cordic_rotate` is a compatibility wrapper for the iterative circular rotation core.
It exposes the same request/response handshake as `cordic_rotation`.

## File

- RTL: `../hdl/cordic_rotate.sv`
- Wrapped core: `../hdl/cordic_rotation.sv`

## Parameters

- `D` (default `18`): signed coordinate width.
- `ITERATIONS` (default `16`): number of CORDIC iterations.

## Interface

- Control: `i_clk`, `i_rst_n`, `i_start`, `o_busy`, `o_valid`
- Data: `i_x`, `i_y`, `i_angle`, `o_x`, `o_y`

## Notes

- This module exists to provide the expected `cordic_rotate` symbol while reusing the proven `cordic_rotation` implementation.
