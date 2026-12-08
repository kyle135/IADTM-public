//---------------------------------------------------------------------------------------
// Licensing:   Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//              SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        dvi_demo_prims.sv
// Modules:     BUFG, DCM_SP, ODDR2 (behavioural, simulation only)
// Description: Just enough of the Spartan-3E primitives dvi_demo uses for dvi_demo_tb.
//              DCM_SP: CLK0 = CLKIN; CLKDV = CLKIN / 2 (CLKDV_DIVIDE 2.0 only); CLKFX =
//              CLKIN x 5 / 2 with CLKFX180 its inverse (CLKFX_MULTIPLY 5 / DIVIDE 2 only),
//              rising edges aligned with CLKIN every 2 CLKIN periods; LOCKED rises after 64
//              CLKIN cycles. The CLKIN period comes from CLKIN_PERIOD (ns, timescale 1 ns).
//              ODDR2 (DDR_ALIGNMENT "NONE"): Q takes D0 on C0 rising and D1 on C1 rising.
//              Not for synthesis; not a model of jitter, phase shift or reset.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module BUFG (input wire I, output wire O);
    assign O = I;
endmodule

module DCM_SP #(
    parameter real   CLKIN_PERIOD       = 20.0,
    parameter real   CLKDV_DIVIDE       = 2.0,
    parameter int    CLKFX_MULTIPLY     = 5,
    parameter int    CLKFX_DIVIDE       = 2,
    parameter string CLK_FEEDBACK       = "1X",
    parameter string CLKOUT_PHASE_SHIFT = "NONE",
    parameter string DFS_FREQUENCY_MODE = "LOW",
    parameter string DLL_FREQUENCY_MODE = "LOW",
    parameter string STARTUP_WAIT       = "FALSE"
)(
    input  wire  CLKIN, CLKFB, RST, PSEN, PSCLK, PSINCDEC, DSSEN,
    output wire  CLK0,
    output logic CLKDV = 1'b0,
    output logic CLKFX = 1'b0,
    output wire  CLKFX180,
    output logic LOCKED = 1'b0
);
    assign CLK0     = CLKIN;
    assign CLKFX180 = ~CLKFX;
    int n = 0;
    initial if (CLKDV_DIVIDE != 2.0 || CLKFX_MULTIPLY != 5 || CLKFX_DIVIDE != 2)
        $fatal(1, "DCM_SP model: only CLKDV_DIVIDE 2.0 and CLKFX 5/2 are modelled");
    always @(posedge CLKIN) begin
        CLKDV <= ~CLKDV;
        n++;
        if (n == 64) LOCKED <= 1'b1;
    end
    // CLKFX: 5 periods per 2 CLKIN periods, started on a CLKDV rising edge
    localparam real HALF_FX = CLKIN_PERIOD * 2.0 / 10.0;
    initial begin
        @(posedge CLKIN);
        forever begin
            CLKFX = 1'b1; #(HALF_FX);
            CLKFX = 1'b0; #(HALF_FX);
        end
    end
endmodule

module ODDR2 #(
    parameter string DDR_ALIGNMENT = "NONE",
    parameter bit    INIT          = 1'b0,
    parameter string SRTYPE        = "ASYNC"
)(
    output logic Q = INIT,
    input  wire  C0, C1, CE, D0, D1, R, S
);
    always @(posedge C0) if (CE) Q <= D0;
    always @(posedge C1) if (CE) Q <= D1;
endmodule

`default_nettype wire
