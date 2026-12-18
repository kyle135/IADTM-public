//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        virtex5_prims_model.sv
//  Modules:     BUFG, IBUFDS, OBUFDS, IOBUF, IOBUFDS, ODDR, IDDR, IDELAYCTRL, IODELAY,
//               DCM_ADV, PLL_BASE (behavioural, simulation only)
//
//  Description:
//      Stand-ins for the Virtex-5 primitives that the ML505 fpga_top instantiates, for
//      benches in Verilator (VER-068). Same names, ports and the parameters fpga_top sets;
//      a parameter value the model does not implement stops the simulation ($fatal)
//      rather than being ignored. Timescale 1 ns.
//
//        BUFG, IBUFDS, OBUFDS     wires (IBUFDS ignores IB)
//        IOBUF, IOBUFDS           IO driven from I while T is 0, else released; O = IO
//        ODDR    OPPOSITE_EDGE: Q takes D1 at the rising edge, D2 at the falling edge.
//                SAME_EDGE: both taken at the rising edge, D1 shown for the high half,
//                D2 for the low half. R and S, SYNC or ASYNC (UG190).
//        IDDR    OPPOSITE_EDGE: Q1 the rising-edge sample (at the rising edge), Q2 the
//                falling-edge sample (at the falling edge). SAME_EDGE: at a rising edge
//                Q1 = that edge's sample, Q2 = the falling sample before it.
//                SAME_EDGE_PIPELINED: at a rising edge Q1 = the previous rising sample,
//                Q2 = the falling sample after it (UG190 figures 7-3 to 7-5).
//        IDELAYCTRL  RDY 16 REFCLK cycles after RST falls.
//        IODELAY DELAY_SRC "I", IDELAY_TYPE "FIXED" or "VARIABLE": DATAOUT is IDATAIN
//                delayed by tap x 78.125 ps (REFCLK_FREQUENCY 200: 5 ns / 64), a
//                transport delay. RST (sync to C) loads IDELAY_VALUE; CE with INC
//                steps the tap up or down at C, wrapping 63 <-> 0.
//        DCM_ADV CLK0 follows CLKIN (deskewed: no delay); CLKDV = CLKIN / CLKDV_DIVIDE
//                (even integers), rising with CLKIN; CLK180 the inverse of CLK0. The
//                other clock outputs are held low: fpga_top leaves them open. LOCKED
//                rises after 64 CLKIN cycles with RST low and CLKFB toggling (the
//                feedback loop must be closed); RST stops the outputs.
//        PLL_BASE VCO = CLKIN x CLKFBOUT_MULT / DIVCLK_DIVIDE; CLKOUTn = VCO /
//                CLKOUTn_DIVIDE at CLKOUTn_PHASE degrees, 50 % duty only; CLKFBOUT =
//                VCO / CLKFBOUT_MULT. Edges are placed at absolute times measured from
//                the first CLKIN rising edge after RST, so outputs do not drift from
//                one another. LOCKED rises after 32 CLKIN cycles with CLKFBIN toggling.
//
//      Not modelled: jitter, duty-cycle correction, dynamic reconfiguration, phase
//      shifting, IOB delays. Not for synthesis.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module BUFG (input wire I, output wire O);
    assign O = I;
endmodule : BUFG

module IBUFDS
#(  parameter string DIFF_TERM = "FALSE", parameter string IOSTANDARD = "DEFAULT")
(   input wire I, input wire IB, output wire O);
    assign O = I;
    wire unused = &{1'b0, IB};
endmodule : IBUFDS

module OBUFDS
#(  parameter string IOSTANDARD = "DEFAULT")
(   input wire I, output wire O, output wire OB);
    assign O  = I;
    assign OB = ~I;
endmodule : OBUFDS

module IOBUF
#(  parameter string IOSTANDARD = "DEFAULT")
(   input wire I, input wire T, output wire O, inout wire IO);
    assign IO = T ? 1'bz : I;
    assign O  = IO;
endmodule : IOBUF

module IOBUFDS
#(  parameter string IOSTANDARD = "DEFAULT")
(   input wire I, input wire T, output wire O, inout wire IO, inout wire IOB);
    assign IO  = T ? 1'bz : I;
    assign IOB = T ? 1'bz : ~I;
    assign O   = IO;
endmodule : IOBUFDS

module ODDR
#(  parameter string DDR_CLK_EDGE = "OPPOSITE_EDGE",
    parameter bit    INIT         = 1'b0,
    parameter string SRTYPE       = "SYNC")
(   output logic Q = INIT,
    input  wire  C, CE, D1, D2, R, S);
    logic r_d2;                                 // SAME_EDGE: D2 taken at the rising edge
    initial if (DDR_CLK_EDGE != "OPPOSITE_EDGE" && DDR_CLK_EDGE != "SAME_EDGE")
        $fatal(1, "ODDR model: DDR_CLK_EDGE %s is not modelled", DDR_CLK_EDGE);
    initial if (SRTYPE != "SYNC" && SRTYPE != "ASYNC")
        $fatal(1, "ODDR model: SRTYPE %s", SRTYPE);
    always @(posedge C) begin
        if (R)       Q <= 1'b0;
        else if (S)  Q <= 1'b1;
        else if (CE) Q <= D1;
        if (CE) r_d2 <= D2;
    end
    always @(negedge C) begin
        if (R)       Q <= 1'b0;
        else if (S)  Q <= 1'b1;
        else if (CE) Q <= (DDR_CLK_EDGE == "SAME_EDGE") ? r_d2 : D2;
    end
    // Asynchronous set and reset act at once
    always @(posedge R or posedge S)
        if (SRTYPE == "ASYNC") Q <= R ? 1'b0 : 1'b1;
endmodule : ODDR

module IDDR
#(  parameter string DDR_CLK_EDGE = "OPPOSITE_EDGE",
    parameter bit    INIT_Q1      = 1'b0,
    parameter bit    INIT_Q2      = 1'b0,
    parameter string SRTYPE       = "SYNC")
(   output logic Q1 = INIT_Q1,
    output logic Q2 = INIT_Q2,
    input  wire  C, CE, D, R, S);
    logic r_rise = INIT_Q1;                     // Rising-edge sample
    logic r_fall = INIT_Q2;                     // Falling-edge sample
    initial if (DDR_CLK_EDGE != "OPPOSITE_EDGE" && DDR_CLK_EDGE != "SAME_EDGE" &&
                DDR_CLK_EDGE != "SAME_EDGE_PIPELINED")
        $fatal(1, "IDDR model: DDR_CLK_EDGE %s", DDR_CLK_EDGE);
    always @(posedge C) begin
        if (R) begin
            r_rise <= 1'b0; Q1 <= 1'b0; Q2 <= 1'b0;
        end
        else if (S) begin
            r_rise <= 1'b1; Q1 <= 1'b1; Q2 <= 1'b1;
        end
        else if (CE) begin
            r_rise <= D;
            case (DDR_CLK_EDGE)
                "OPPOSITE_EDGE":       Q1 <= D;
                "SAME_EDGE":           begin Q1 <= D;      Q2 <= r_fall; end
                default:               begin Q1 <= r_rise; Q2 <= r_fall; end // PIPELINED
            endcase
        end
    end
    always @(negedge C) begin
        if (R)       r_fall <= 1'b0;
        else if (S)  r_fall <= 1'b1;
        else if (CE) r_fall <= D;
        if (!R && !S && CE && DDR_CLK_EDGE == "OPPOSITE_EDGE") Q2 <= D;
    end
endmodule : IDDR

module IDELAYCTRL (input wire REFCLK, input wire RST, output logic RDY = 1'b0);
    int r_cnt = 0;
    always @(posedge REFCLK or posedge RST)
        if (RST)              begin r_cnt <= 0; RDY <= 1'b0; end
        else if (r_cnt < 16)  r_cnt <= r_cnt + 1;
        else                  RDY <= 1'b1;
endmodule : IDELAYCTRL

module IODELAY
#(  parameter string DELAY_SRC             = "I",
    parameter string IDELAY_TYPE           = "DEFAULT",
    parameter string HIGH_PERFORMANCE_MODE = "TRUE",
    parameter int    IDELAY_VALUE          = 0,
    parameter int    ODELAY_VALUE          = 0,
    parameter real   REFCLK_FREQUENCY      = 200.0,
    parameter string SIGNAL_PATTERN        = "DATA")
(   output logic DATAOUT = 1'b0,
    input  wire  C, CE, DATAIN, IDATAIN, INC, ODATAIN, RST, T);
    localparam real TAP_NS = 1000.0 / REFCLK_FREQUENCY / 64.0; // 78.125 ps at 200 MHz
    int r_tap = IDELAY_VALUE;
    initial if (DELAY_SRC != "I" || (IDELAY_TYPE != "VARIABLE" && IDELAY_TYPE != "FIXED"))
        $fatal(1, "IODELAY model: DELAY_SRC %s, IDELAY_TYPE %s are not modelled",
               DELAY_SRC, IDELAY_TYPE);
    always @(posedge C)
        if (IDELAY_TYPE == "VARIABLE") begin
            if (RST)     r_tap <= IDELAY_VALUE;
            else if (CE) r_tap <= INC ? (r_tap + 1) % 64 : (r_tap + 63) % 64;
        end
    // Transport delay: every change of IDATAIN reaches DATAOUT r_tap taps later
    always @(IDATAIN) DATAOUT <= #(TAP_NS * r_tap) IDATAIN;
    wire unused = &{1'b0, DATAIN, ODATAIN, T};
endmodule : IODELAY

module DCM_ADV
#(  parameter real   CLKDV_DIVIDE          = 2.0,
    parameter int    CLKFX_DIVIDE          = 1,
    parameter int    CLKFX_MULTIPLY        = 4,
    parameter bit    CLKIN_DIVIDE_BY_2     = 1'b0,
    parameter real   CLKIN_PERIOD          = 10.0,
    parameter string CLKOUT_PHASE_SHIFT    = "NONE",
    parameter string CLK_FEEDBACK          = "1X",
    parameter string DCM_PERFORMANCE_MODE  = "MAX_SPEED",
    parameter string DESKEW_ADJUST         = "SYSTEM_SYNCHRONOUS",
    parameter string DFS_FREQUENCY_MODE    = "LOW",
    parameter string DLL_FREQUENCY_MODE    = "LOW",
    parameter bit    DUTY_CYCLE_CORRECTION = 1'b1,
    parameter int    PHASE_SHIFT           = 0,
    parameter bit    STARTUP_WAIT          = 1'b0)
(   input  wire        CLKIN, CLKFB, RST,
    output wire        CLK0, CLK90, CLK180, CLK270, CLK2X, CLK2X180,
    output logic       CLKDV = 1'b0,
    output wire        CLKFX, CLKFX180,
    output logic       LOCKED = 1'b0,
    output wire [15:0] DO,
    output wire        DRDY, PSDONE,
    input  wire [6:0]  DADDR,
    input  wire        DCLK, DEN, DWE, PSCLK, PSEN, PSINCDEC,
    input  wire [15:0] DI);
    localparam int DV = int'(CLKDV_DIVIDE);
    int   r_dv_cnt = 0;                         // CLKIN edges in the current CLKDV half
    int   r_lock_cnt = 0;                       // CLKIN cycles since RST fell, with feedback
    logic r_fb_seen = 1'b0;                     // CLKFB has risen since RST fell
    initial if (real'(DV) != CLKDV_DIVIDE || DV < 2 || DV % 2 != 0 || CLKIN_DIVIDE_BY_2 ||
                CLKOUT_PHASE_SHIFT != "NONE" || CLK_FEEDBACK != "1X")
        $fatal(1, "DCM_ADV model: CLKDV_DIVIDE %f (even integers only), CLKIN_DIVIDE_BY_2, phase shift and 2X feedback are not modelled",
               CLKDV_DIVIDE);
    assign CLK0     = RST ? 1'b0 : CLKIN;
    assign CLK180   = RST ? 1'b0 : ~CLKIN;
    assign CLK90    = 1'b0;                     // Not modelled (fpga_top leaves them open)
    assign CLK270   = 1'b0;
    assign CLK2X    = 1'b0;
    assign CLK2X180 = 1'b0;
    assign CLKFX    = 1'b0;
    assign CLKFX180 = 1'b0;
    assign DO       = 16'd0;
    assign DRDY     = 1'b0;
    assign PSDONE   = 1'b0;
    always @(posedge CLKFB or posedge RST)
        if (RST) r_fb_seen <= 1'b0;
        else     r_fb_seen <= 1'b1;
    // CLKDV: toggles every DV/2 CLKIN cycles, on CLKIN rising edges.
    always @(posedge CLKIN or posedge RST) begin
        if (RST) begin
            CLKDV <= 1'b0; r_dv_cnt <= 0; r_lock_cnt <= 0; LOCKED <= 1'b0;
        end
        else begin
            if (r_dv_cnt == DV / 2 - 1) begin
                CLKDV    <= ~CLKDV;
                r_dv_cnt <= 0;
            end
            else r_dv_cnt <= r_dv_cnt + 1;
            if (r_fb_seen && r_lock_cnt < 64) r_lock_cnt <= r_lock_cnt + 1;
            if (r_lock_cnt == 64)             LOCKED <= 1'b1;
        end
    end
    wire unused = &{1'b0, DADDR, DCLK, DEN, DWE, PSCLK, PSEN, PSINCDEC, DI};
endmodule : DCM_ADV

module PLL_BASE
#(  parameter string BANDWIDTH          = "OPTIMIZED",
    parameter real   CLKIN_PERIOD       = 10.0,
    parameter int    DIVCLK_DIVIDE      = 1,
    parameter int    CLKFBOUT_MULT      = 1,
    parameter real   CLKFBOUT_PHASE     = 0.0,
    parameter int    CLKOUT0_DIVIDE     = 1, parameter real CLKOUT0_PHASE = 0.0, parameter real CLKOUT0_DUTY_CYCLE = 0.5,
    parameter int    CLKOUT1_DIVIDE     = 1, parameter real CLKOUT1_PHASE = 0.0, parameter real CLKOUT1_DUTY_CYCLE = 0.5,
    parameter int    CLKOUT2_DIVIDE     = 1, parameter real CLKOUT2_PHASE = 0.0, parameter real CLKOUT2_DUTY_CYCLE = 0.5,
    parameter int    CLKOUT3_DIVIDE     = 1, parameter real CLKOUT3_PHASE = 0.0, parameter real CLKOUT3_DUTY_CYCLE = 0.5,
    parameter int    CLKOUT4_DIVIDE     = 1, parameter real CLKOUT4_PHASE = 0.0, parameter real CLKOUT4_DUTY_CYCLE = 0.5,
    parameter int    CLKOUT5_DIVIDE     = 1, parameter real CLKOUT5_PHASE = 0.0, parameter real CLKOUT5_DUTY_CYCLE = 0.5,
    parameter string COMPENSATION       = "SYSTEM_SYNCHRONOUS",
    parameter real   REF_JITTER         = 0.100)
(   input  wire  CLKIN, CLKFBIN, RST,
    output logic CLKFBOUT = 1'b0,
    output logic CLKOUT0 = 1'b0, CLKOUT1 = 1'b0, CLKOUT2 = 1'b0,
    output logic CLKOUT3 = 1'b0, CLKOUT4 = 1'b0, CLKOUT5 = 1'b0,
    output logic LOCKED = 1'b0);
    localparam real VCO_NS = CLKIN_PERIOD * DIVCLK_DIVIDE / CLKFBOUT_MULT;
    realtime r_t0;                              // First CLKIN rising edge after RST
    logic    r_run = 1'b0;                      // Outputs running
    int      r_lock_cnt = 0;
    logic    r_fb_seen = 1'b0;
    initial if (CLKOUT0_DUTY_CYCLE != 0.5 || CLKOUT1_DUTY_CYCLE != 0.5 || CLKOUT2_DUTY_CYCLE != 0.5 ||
                CLKFBOUT_PHASE != 0.0)
        $fatal(1, "PLL_BASE model: only 50 %% duty and CLKFBOUT_PHASE 0 are modelled");

    always @(posedge CLKIN or posedge RST)
        if (RST) begin
            r_run <= 1'b0; r_lock_cnt <= 0; LOCKED <= 1'b0;
        end
        else begin
            if (!r_run) begin r_t0 = $realtime; r_run <= 1'b1; end
            if (r_fb_seen && r_lock_cnt < 32) r_lock_cnt <= r_lock_cnt + 1;
            if (r_lock_cnt == 32)             LOCKED <= 1'b1;
        end
    always @(posedge CLKFBIN or posedge RST)
        if (RST) r_fb_seen <= 1'b0;
        else     r_fb_seen <= 1'b1;

    // One output: half period h = VCO x div / 2, first rising edge at t0 + phase.
    task automatic run_clock(input int div, input real phase, input int which);
        real     h = VCO_NS * div / 2.0;
        real     off = h * 2.0 * phase / 360.0;
        longint  n = 0;
        realtime t;
        forever begin
            wait (r_run);
            t = r_t0 + off + h * real'(n);
            if (t > $realtime) #(t - $realtime);
            if (!r_run) begin
                n = 0;
                case (which)
                    0: CLKOUT0 = 1'b0; 1: CLKOUT1 = 1'b0; 2: CLKOUT2 = 1'b0;
                    3: CLKOUT3 = 1'b0; 4: CLKOUT4 = 1'b0; 5: CLKOUT5 = 1'b0;
                    default: CLKFBOUT = 1'b0;
                endcase
                continue;
            end
            case (which)
                0: CLKOUT0 = (n % 2 == 0); 1: CLKOUT1 = (n % 2 == 0); 2: CLKOUT2 = (n % 2 == 0);
                3: CLKOUT3 = (n % 2 == 0); 4: CLKOUT4 = (n % 2 == 0); 5: CLKOUT5 = (n % 2 == 0);
                default: CLKFBOUT = (n % 2 == 0);
            endcase
            n++;
        end
    endtask
    initial fork
        run_clock(CLKOUT0_DIVIDE, CLKOUT0_PHASE, 0);
        run_clock(CLKOUT1_DIVIDE, CLKOUT1_PHASE, 1);
        run_clock(CLKOUT2_DIVIDE, CLKOUT2_PHASE, 2);
        run_clock(CLKFBOUT_MULT,  0.0,           6);
    join
endmodule : PLL_BASE

`default_nettype wire
