//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (kyle.gilsdorf@e-space.com)
//  File:        apb_io_decoder.sv
//  Module:      apb_io_decoder
//  Description:
//      APB address decoder/response mux for the board I/O peripheral set (7-seg
//      display, PS/2 controller, VGA). Sits between a single APB master port and
//      three named APB slave ports: decodes the master address into a per-slave
//      select, forwards a locally-based (base-subtracted) address plus the rest
//      of the control/write-data phase to whichever slave is selected, and muxes
//      the selected slave's PRDATA/PREADY/PSLVERR back to the master. Purely
//      combinational (APB address and data phases coincide, so no data-phase
//      latch is needed).
//
//      Default memory map (byte addresses, 256 B windows, reachable by a
//      16-bit CPU address bus):
//          $2000-$20FF  seven_segment
//          $2100-$21FF  ps2_controller
//          $2200-$22FF  vga
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_io_decoder
#(  //-------------------------------------------//--------------------------------------
    // Parameters                                // Descriptions
    //-------------------------------------------//--------------------------------------
    parameter integer  A        = 16,            // Shared APB address bus width (bits)
    parameter integer  D        = 32,            // Shared APB data bus width (bits)
    parameter [A-1:0]  SEG_BASE = 16'h2000,      // seven_segment base address
    parameter [A-1:0]  SEG_MASK = 16'hFF00,      // seven_segment decode mask (256 B window)
    parameter [A-1:0]  PS2_BASE = 16'h2100,      // ps2_controller base address
    parameter [A-1:0]  PS2_MASK = 16'hFF00,      // ps2_controller decode mask (256 B window)
    parameter [A-1:0]  VGA_BASE = 16'h2200,      // vga base address
    parameter [A-1:0]  VGA_MASK = 16'hFF00       // vga decode mask (256 B window)
)  (//-------------------------------------------//--------------------------------------
    // Master-facing APB port                    // Descriptions
    //-------------------------------------------//--------------------------------------
    input  wire             i_psel,              // Master select (this decoder's bus segment)
    input  wire             i_penable,           // APB enable
    input  wire             i_pwrite,            // APB direction (1=write)
    input  wire [A-1:0]     i_paddr,             // APB address bus
    input  wire [2:0]       i_pprot,             // APB protection type (ignored)
    input  wire [D-1:0]     i_pwdata,            // APB write data bus
    input  wire [(D/8)-1:0] i_pstrb,             // APB write strobes
    output reg              o_pready,            // APB ready (muxed from selected slave)
    output reg  [D-1:0]     o_prdata,            // APB read data (muxed from selected slave)
    output reg              o_pslverr,           // APB slave error (muxed, or set if unmapped)
    //-------------------------------------------//--------------------------------------
    // Forwarded address/control (identical to all slaves)  // Descriptions
    //-------------------------------------------//--------------------------------------
    output wire [A-1:0]     o_paddr,             // Forwarded APB address bus
    output wire [2:0]       o_pprot,             // Forwarded APB protection type
    output wire             o_penable,           // Forwarded APB enable
    output wire             o_pwrite,            // Forwarded APB direction
    output wire [D-1:0]     o_pwdata,            // Forwarded APB write data bus
    output wire [(D/8)-1:0] o_pstrb,             // Forwarded APB write strobes
    //-------------------------------------------//--------------------------------------
    // Slave 0: seven_segment                    // Descriptions
    //-------------------------------------------//--------------------------------------
    output wire             s0_psel,             // Slave select
    input  wire [D-1:0]     s0_prdata,           // Slave read data
    input  wire             s0_pready,           // Slave ready
    input  wire             s0_pslverr,          // Slave error
    //-------------------------------------------//--------------------------------------
    // Slave 1: ps2_controller                    // Descriptions
    //-------------------------------------------//--------------------------------------
    output wire             s1_psel,             // Slave select
    input  wire [D-1:0]     s1_prdata,           // Slave read data
    input  wire             s1_pready,           // Slave ready
    input  wire             s1_pslverr,          // Slave error
    //-------------------------------------------//--------------------------------------
    // Slave 2: vga                               // Descriptions
    //-------------------------------------------//--------------------------------------
    output wire             s2_psel,             // Slave select
    input  wire [D-1:0]     s2_prdata,           // Slave read data
    input  wire             s2_pready,           // Slave ready
    input  wire             s2_pslverr           // Slave error
);
    //-----------------------------------------------------------------------------------
    // Address decode
    //-----------------------------------------------------------------------------------
    wire w_sel_seg = i_psel && ((i_paddr & SEG_MASK) == SEG_BASE);
    wire w_sel_ps2 = i_psel && ((i_paddr & PS2_MASK) == PS2_BASE);
    wire w_sel_vga = i_psel && ((i_paddr & VGA_MASK) == VGA_BASE);

    assign s0_psel = w_sel_seg;
    assign s1_psel = w_sel_ps2;
    assign s2_psel = w_sel_vga;

    //-----------------------------------------------------------------------------------
    // Forward control phase identically to all slaves, and a locally-based
    // (base-subtracted) address for whichever one is currently selected. A
    // deselected slave ignores paddr, so broadcasting one mux output is safe.
    //-----------------------------------------------------------------------------------
    assign o_paddr   = w_sel_seg ? (i_paddr - SEG_BASE) :
                       w_sel_ps2 ? (i_paddr - PS2_BASE) :
                       w_sel_vga ? (i_paddr - VGA_BASE) :
                       i_paddr;
    assign o_pprot   = i_pprot;
    assign o_penable = i_penable;
    assign o_pwrite  = i_pwrite;
    assign o_pwdata  = i_pwdata;
    assign o_pstrb   = i_pstrb;

    //-----------------------------------------------------------------------------------
    // Response mux (APB has no address/data-phase split, so this is combinational)
    //-----------------------------------------------------------------------------------
    always @(*) begin
        if (w_sel_seg) begin
            o_prdata  = s0_prdata;
            o_pready  = s0_pready;
            o_pslverr = s0_pslverr;
        end
        else if (w_sel_ps2) begin
            o_prdata  = s1_prdata;
            o_pready  = s1_pready;
            o_pslverr = s1_pslverr;
        end
        else if (w_sel_vga) begin
            o_prdata  = s2_prdata;
            o_pready  = s2_pready;
            o_pslverr = s2_pslverr;
        end
        else begin
            o_prdata  = '0;
            o_pready  = 1'b1;      // unmapped access completes immediately
            o_pslverr = i_psel;    // ...but flags an error if actually selected
        end
    end

endmodule
`default_nettype wire
