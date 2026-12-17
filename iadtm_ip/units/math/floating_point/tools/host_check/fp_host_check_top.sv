//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
//               Author: Kyle D. Gilsdorf
// Unit Name:    fp_host_check_top
// Description:  The floating_point sub-units at D = 32 and D = 64, side by side, for
//               fp_host_check.cpp (make host_check), which drives them from C++ and checks
//               them against the host's IEEE 754 arithmetic.
//---------------------------------------------------------------------------------------
`default_nettype none
module fp_host_check_top (
    input  wire  [1:0]  rm,
    input  wire         sub,
    input  wire  [31:0] a32, b32,
    output wire  [31:0] as32, mu32, dv32,
    output wire  [3:0]  fas32, fmu32,               // {inexact, invalid, underflow, overflow}
    output wire  [4:0]  fdv32,                      // {div_by_zero, inexact, invalid, underflow, overflow}
    output wire  [3:0]  c32,                        // {unordered, lt, eq, gt}
    input  wire  [63:0] a64, b64,
    output wire  [63:0] as64, mu64, dv64,
    output wire  [3:0]  fas64, fmu64,
    output wire  [4:0]  fdv64,
    output wire  [3:0]  c64
);
    floating_point_add_subtract #(.D(32)) u_as32 (.subtract(sub), .rm, .a(a32), .b(b32), .result(as32),
        .overflow(fas32[0]), .underflow(fas32[1]), .invalid(fas32[2]), .inexact(fas32[3]));
    floating_point_multiply     #(.D(32)) u_mu32 (.rm, .a(a32), .b(b32), .result(mu32),
        .overflow(fmu32[0]), .underflow(fmu32[1]), .invalid(fmu32[2]), .inexact(fmu32[3]));
    floating_point_divide       #(.D(32)) u_dv32 (.rm, .a(a32), .b(b32), .result(dv32),
        .overflow(fdv32[0]), .underflow(fdv32[1]), .invalid(fdv32[2]), .inexact(fdv32[3]),
        .div_by_zero(fdv32[4]));
    floating_point_compare      #(.D(32)) u_c32  (.a(a32), .b(b32),
        .gt(c32[0]), .eq(c32[1]), .lt(c32[2]), .unordered(c32[3]));
    floating_point_add_subtract #(.D(64)) u_as64 (.subtract(sub), .rm, .a(a64), .b(b64), .result(as64),
        .overflow(fas64[0]), .underflow(fas64[1]), .invalid(fas64[2]), .inexact(fas64[3]));
    floating_point_multiply     #(.D(64)) u_mu64 (.rm, .a(a64), .b(b64), .result(mu64),
        .overflow(fmu64[0]), .underflow(fmu64[1]), .invalid(fmu64[2]), .inexact(fmu64[3]));
    floating_point_divide       #(.D(64)) u_dv64 (.rm, .a(a64), .b(b64), .result(dv64),
        .overflow(fdv64[0]), .underflow(fdv64[1]), .invalid(fdv64[2]), .inexact(fdv64[3]),
        .div_by_zero(fdv64[4]));
    floating_point_compare      #(.D(64)) u_c64  (.a(a64), .b(b64),
        .gt(c64[0]), .eq(c64[1]), .lt(c64[2]), .unordered(c64[3]));
endmodule : fp_host_check_top
`default_nettype wire
