//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        qk7_jtag_status.sv
//  Module:      qk7_jtag_status
//  Description:
//      A W-bit read-only register on the FPGA's JTAG port, instruction USER1 (IR 0x02),
//      through BSCANE2: tcl/ddr3_read.tcl reads it over the same cable that loads the
//      bitstream. The bits leave bit 0 first. i_status is copied while another
//      instruction is selected and held still from a few i_clk clocks after USER1 is
//      selected, so one scan is one moment; select another instruction (BYPASS) and
//      USER1 again for the next one. The copy must stop before Capture-DR loads it, two
//      and a half TCKs after USER1 is selected: true for any TCK up to half of i_clk.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module qk7_jtag_status
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     W = 288               // Register width in bits
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock of i_status
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [W-1:0]  i_status              // Loaded at Capture-DR
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [W-1:0]         r_shift;              // The shift register (DRCK domain)
    logic [W-1:0]         r_held;               // i_status, still while USER1 is selected
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_sel_sync;           // USER1 selected, in i_clk

    // Wire / connectivity signals (BSCANE2 outputs)
    wire                  w_capture;            // Capture-DR
    wire                  w_drck_unbuf;         // TCK during Capture-DR and Shift-DR
    wire                  w_drck;               // The same, on a global buffer
    wire                  w_sel;                // USER1 is the current instruction
    wire                  w_shift;              // Shift-DR
    wire                  w_tdi;                // TDI

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : HOLD
        if (!i_rst_n) begin
            r_sel_sync <= '0;
            r_held     <= '0;
        end
        else begin
            r_sel_sync <= {r_sel_sync[0], w_sel};
            if (!r_sel_sync[1]) r_held <= i_status;
        end
    end : HOLD

    // The JTAG side. No reset: DRCK runs only during a scan, and every scan starts with
    // Capture-DR, which loads the whole register.
    always_ff @(posedge w_drck) begin : SHIFT_REGISTER
        if (w_capture)    r_shift <= r_held;
        else if (w_shift) r_shift <= {w_tdi, r_shift[W-1:1]};
    end : SHIFT_REGISTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    BSCANE2 #(.JTAG_CHAIN(1)) u_bscan
    (   .CAPTURE ( w_capture  ),                // [O][1] Capture-DR
        .DRCK    ( w_drck_unbuf ),              // [O][1] Gated TCK
        .RESET   (            ),                // [O][1] Test-Logic-Reset (unused)
        .RUNTEST (            ),                // [O][1] Run-Test/Idle (unused)
        .SEL     ( w_sel      ),                // [O][1] Instruction selected
        .SHIFT   ( w_shift    ),                // [O][1] Shift-DR
        .TCK     (            ),                // [O][1] Free-running TCK (unused)
        .TDI     ( w_tdi      ),                // [O][1] TDI
        .TMS     (            ),                // [O][1] TMS (unused)
        .UPDATE  (            ),                // [O][1] Update-DR (unused)
        .TDO     ( r_shift[0] ));               // [I][1] TDO

`ifdef XILINX_VIVADO
    BUFG u_bufg_drck (.I(w_drck_unbuf), .O(w_drck));
`else
    assign w_drck = w_drck_unbuf;
`endif

endmodule : qk7_jtag_status
`default_nettype wire
