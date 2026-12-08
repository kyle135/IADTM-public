//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        md_io.sv
//  Module:      md_io
//  Description:
//      Mega Drive I/O registers at $A10000-$A1001F (the I/O chip's 68000 side), and the
//      controllers on its three ports. Sixteen byte registers sit at the odd addresses,
//      selected by A4-A1 (i_adr):
//
//        0  $A10001  version          R   VERSION parameter
//        1  $A10003  data, port 1     RW  reset $00
//        2  $A10005  data, port 2     RW  reset $00
//        3  $A10007  data, port 3     RW  reset $00 (expansion port; nothing attached)
//        4  $A10009  control, port 1  RW  reset $00
//        5  $A1000B  control, port 2  RW  reset $00
//        6  $A1000D  control, port 3  RW  reset $00
//        7  $A1000F  serial TxData 1  RW  reset $FF   (registers only: no serial link)
//        8  $A10011  serial RxData 1  R   $00
//        9  $A10013  serial S-Ctrl 1  RW  reset $00, bits 7-3 (bits 2-0 status, read 0)
//        A-C         port 2 serial    as 7-9
//        D-F         port 3 serial    as 7-9
//
//      A read returns the register on both byte lanes. A write takes the odd byte
//      (D7-D0) when /LDS is asserted, else the even byte, so a byte write to either
//      address of a register, or a word write, loads it.
//
//      Data port: bit 7 reads back the data register. Bits 6-0 are the port's pins
//      (TH, TR, TL, RIGHT, LEFT, DOWN, UP): a pin whose control bit is 1 is an output
//      and reads the data register's bit; a pin whose control bit is 0 reads the
//      controller. Control bit 7 enables the TH interrupt: when TH is an input and its
//      pin falls, o_ext_int pulses for one clock (the external interrupt, level 2,
//      through the VDP's IE2).
//
//      Controllers (active-low pins; buttons are active-high inputs, ordered
//      {MODE, X, Y, Z, START, A, C, B, RIGHT, LEFT, DOWN, UP}):
//
//        TH  phase  3-button          6-button
//        1   any    C B R L D U       C B R L D U, except phase 3: C B MODE X Y Z
//        0   any    START A 0 0 D U   START A 0 0 D U, except phase 3: START A 0 0 0 0
//                                                      and phase 4: START A 1 1 1 1
//
//      The 6-button pad counts TH falling edges: phase 0 out of reset or timeout, 1 to
//      4 after each fall, and a fall in phase 4 goes back to phase 1. TIMEOUT_MCLK
//      clocks with TH steady return it to phase 0 (about 1.5 ms on the pad). A port with
//      no controller reads its pins high (pull-ups). TH reaches the controller as the
//      data register's bit 6 when it is an output, else as i_th (pulled high; a light
//      gun drives it), so a port whose TH is an input never advances a 6-button pad.
//      The phase follows a TH edge one clock later; the 68000's next read is at least
//      four bus states (14 clocks) after the write that moved TH.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module md_io
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [7:0] VERSION      = 8'hA0, // Export, NTSC, no expansion unit, v0
    parameter integer     TIMEOUT_MCLK = 80540  // 6-button phase timeout (1.5 ms)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 side (from md_cpu_map)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr,                 // Write pulse (one clock)
    input  wire  [ 3:0]   i_adr,                // Register, A4-A1
    input  wire  [ 1:0]   i_be,                 // Byte enables {even, odd}
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_dat,                // Read data (the register on both lanes)
    //------------------------------------------//---------------------------------------
    // Controllers                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 1:0]   i_pad1_type,          // Port 1: 0 none, 1 3-button, 2 6-button
    input  wire  [11:0]   i_pad1,               // Port 1 buttons, active-high
    input  wire  [ 1:0]   i_pad2_type,          // Port 2: as port 1
    input  wire  [11:0]   i_pad2,               // Port 2 buttons, active-high
    input  wire  [ 2:0]   i_th,                 // TH pins driven by a device, per port
    output logic          o_ext_int             // TH interrupt (one-clock pulse)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] PAD_3    = 2'd1;
    localparam logic [1:0] PAD_6    = 2'd2;
    localparam integer     TW       = $clog2(TIMEOUT_MCLK + 1);

    // Button indices
    localparam integer UP = 0, DOWN = 1, LEFT = 2, RIGHT = 3, BB = 4, BC = 5, BA = 6,
                       START = 7, BZ = 8, BY = 9, BX = 10, MODE = 11;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [7:0]    r_data [3];                  // Data registers
    logic [7:0]    r_ctrl [3];                  // Control registers
    logic [7:0]    r_tx   [3];                  // Serial TxData
    logic [7:3]    r_sctl [3];                  // Serial S-Ctrl, writable bits
    logic [2:0]    r_th_q;                      // TH as the controllers saw it last clock
    logic [2:0]    r_phase [2];                 // 6-button phase, ports 1 and 2
    logic [TW-1:0] r_quiet [2];                 // Clocks since TH last changed

    logic [2:0]    c_th;                        // TH at each port
    logic [6:0]    c_pin [3];                   // Pin levels each port reads
    logic [7:0]    c_port [3];                  // Data port read value
    logic [7:0]    c_rd;                        // Selected register
    logic [7:0]    c_wdat;                      // Write byte

    //-----------------------------------------------------------------------------------
    // Controllers
    //-----------------------------------------------------------------------------------
    function automatic logic [5:0] pad_pins(input logic [1:0] kind, input logic [11:0] b,
                                            input logic th, input logic [2:0] phase);
        if (kind != PAD_3 && kind != PAD_6)     // None (0), or the unused code 3
            return 6'b111111;
        if (th) begin
            if (kind == PAD_6 && phase == 3'd3)
                return ~{b[BC], b[BB], b[MODE], b[BX], b[BY], b[BZ]};
            return ~{b[BC], b[BB], b[RIGHT], b[LEFT], b[DOWN], b[UP]};
        end
        if (kind == PAD_6 && phase == 3'd3) return {~b[START], ~b[BA], 4'b0000};
        if (kind == PAD_6 && phase == 3'd4) return {~b[START], ~b[BA], 4'b1111};
        return {~b[START], ~b[BA], 2'b00, ~b[DOWN], ~b[UP]};
    endfunction

    always_comb begin : PORTS
        for (int p = 0; p < 3; p++)
            c_th[p] = r_ctrl[p][6] ? r_data[p][6] : i_th[p];
        c_pin[0] = {c_th[0], pad_pins(i_pad1_type, i_pad1, c_th[0], r_phase[0])};
        c_pin[1] = {c_th[1], pad_pins(i_pad2_type, i_pad2, c_th[1], r_phase[1])};
        c_pin[2] = {c_th[2], 6'b111111};
        for (int p = 0; p < 3; p++)
            c_port[p] = {r_data[p][7], (r_ctrl[p][6:0] & r_data[p][6:0]) |
                                       (~r_ctrl[p][6:0] & c_pin[p])};
    end : PORTS

    //-----------------------------------------------------------------------------------
    // Register reads and writes
    //-----------------------------------------------------------------------------------
    always_comb begin : READ_MUX
        case (i_adr)
            4'h0:    c_rd = VERSION;
            4'h1:    c_rd = c_port[0];
            4'h2:    c_rd = c_port[1];
            4'h3:    c_rd = c_port[2];
            4'h4:    c_rd = r_ctrl[0];
            4'h5:    c_rd = r_ctrl[1];
            4'h6:    c_rd = r_ctrl[2];
            4'h7:    c_rd = r_tx[0];
            4'h9:    c_rd = {r_sctl[0], 3'b000};
            4'hA:    c_rd = r_tx[1];
            4'hC:    c_rd = {r_sctl[1], 3'b000};
            4'hD:    c_rd = r_tx[2];
            4'hF:    c_rd = {r_sctl[2], 3'b000};
            default: c_rd = 8'h00;              // RxData
        endcase
    end : READ_MUX

    assign o_dat  = {c_rd, c_rd};
    assign c_wdat = i_be[0] ? i_dat[7:0] : i_dat[15:8];

    always_ff @(posedge i_clk) begin : REGISTERS
        if (!i_rst_n) begin
            for (int p = 0; p < 3; p++) begin
                r_data[p] <= 8'h00;
                r_ctrl[p] <= 8'h00;
                r_tx[p]   <= 8'hFF;
                r_sctl[p] <= 5'd0;
            end
        end
        else if (i_wr && (i_be != 2'b00)) begin
            case (i_adr)
                4'h1:    r_data[0] <= c_wdat;
                4'h2:    r_data[1] <= c_wdat;
                4'h3:    r_data[2] <= c_wdat;
                4'h4:    r_ctrl[0] <= c_wdat;
                4'h5:    r_ctrl[1] <= c_wdat;
                4'h6:    r_ctrl[2] <= c_wdat;
                4'h7:    r_tx[0]   <= c_wdat;
                4'h9:    r_sctl[0] <= c_wdat[7:3];
                4'hA:    r_tx[1]   <= c_wdat;
                4'hC:    r_sctl[1] <= c_wdat[7:3];
                4'hD:    r_tx[2]   <= c_wdat;
                4'hF:    r_sctl[2] <= c_wdat[7:3];
                default: ;                      // Version and RxData are read-only
            endcase
        end
    end : REGISTERS

    //-----------------------------------------------------------------------------------
    // TH edges: the 6-button phase, its timeout, and the TH interrupt
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : TH_EDGES
        if (!i_rst_n) begin
            r_th_q    <= 3'b111;
            o_ext_int <= 1'b0;
            for (int p = 0; p < 2; p++) begin
                r_phase[p] <= 3'd0;
                r_quiet[p] <= '0;
            end
        end
        else begin
            r_th_q    <= c_th;
            o_ext_int <= 1'b0;
            for (int p = 0; p < 3; p++)
                if (r_ctrl[p][7] && !r_ctrl[p][6] && r_th_q[p] && !c_th[p])
                    o_ext_int <= 1'b1;
            for (int p = 0; p < 2; p++) begin
                if (r_th_q[p] != c_th[p]) begin
                    r_quiet[p] <= '0;
                    if (!c_th[p])
                        r_phase[p] <= (r_phase[p] == 3'd4) ? 3'd1 : r_phase[p] + 3'd1;
                end
                else if (r_quiet[p] == TW'(TIMEOUT_MCLK - 1))
                    r_phase[p] <= 3'd0;
                else
                    r_quiet[p] <= r_quiet[p] + 1'b1;
            end
        end
    end : TH_EDGES

endmodule : md_io
`default_nettype wire
