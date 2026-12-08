//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_io.sv
//  Module:      ng_io
//  Description:
//      Neo Geo AES I/O registers ($300000-$39FFFF) and system latches ($3A0000-$3A001F),
//      behind ng_cpu_map's IO and SYS device selects. Reads are combinational from the
//      offset; writes act on the map's one-clock write pulse, by byte lane where the two
//      halves of a word are different registers.
//
//        Range              Read (D15-D8, D7-D0)          Write
//        $300000-$31FFFF    REG_P1CNT, $FF                D7-D0: REG_DIPSW, kicks the
//                                                         watchdog (o_wdog_kick)
//        $320000-$33FFFF    REG_SOUND, REG_STATUS_A       D15-D8: REG_SOUND, a command
//                                                         to the Z80 (o_snd_cmd_wr)
//        $340000-$35FFFF    REG_P2CNT, $FF                ignored
//        $360000-$37FFFF    $FF, $FF                      ignored
//        $380000-$39FFFF    REG_STATUS_B, $FF             D7-D0, register on A6-A4:
//                                                         0 REG_POUTPUT, 1 REG_CRDBANK,
//                                                         2-7 MVS only, ignored
//        $3A0000-$3A001F    $FFFF                         system latch (below)
//
//      Each register is mirrored through its whole range, every 2 bytes ($80 bytes for
//      the $380000 outputs). REG_P1CNT and REG_P2CNT are the joypads, active-low:
//      D, C, B, A, right, left, down, up from bit 7. The AES has no DIP switches, so
//      REG_DIPSW reads $FF. REG_STATUS_B is {AES (0), card write protect (1), card
//      inserted /CD2 /CD1 (1, 1: no card; memory cards are deferred), P2 select,
//      P2 start, P1 select, P1 start}. REG_STATUS_A and the Z80 reply are inputs.
//
//      The system latch is the 74HC259 of the board: a write to $3A0000-$3A001F, with
//      either byte lane, stores A4 in latch bit A3-A1, and reset clears all eight.
//
//        Bit  A4 = 0 ($3A00x1)    A4 = 1 ($3A00x1 + $10)
//        0    REG_NOSHADOW        REG_SHADOW
//        1    REG_SWPBIOS         REG_SWPROM      (ng_cpu_map holds the active copy)
//        2    REG_CRDUNLOCK1      REG_CRDLOCK1
//        3    REG_CRDLOCK2        REG_CRDUNLOCK2
//        4    REG_CRDREGSEL       REG_CRDNORMAL
//        5    REG_BRDFIX          REG_CRTFIX
//        6    REG_SRAMLOCK        REG_SRAMUNLOCK
//        7    REG_PALBANK1        REG_PALBANK0
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_io
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Device bus from ng_cpu_map               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_io_sel,             // The cycle is in $300000-$39FFFF
    input  wire           i_sys_sel,            // The cycle is in $3A0000-$3A001F
    input  wire           i_wr,                 // Write pulse
    input  wire  [19:1]   i_adr,                // Word offset within the device
    input  wire  [ 1:0]   i_be,                 // Byte enables {even, odd}
    input  wire  [15:0]   i_dat,                // Write data
    output logic [15:0]   o_io_dat,             // I/O read data
    output logic [15:0]   o_sys_dat,            // System latch read data
    //------------------------------------------//---------------------------------------
    // Joypads and status                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [ 7:0]   i_p1_n,               // P1 D, C, B, A, right, left, down, up
    input  wire  [ 7:0]   i_p2_n,               // P2, as P1
    input  wire  [ 1:0]   i_start_n,            // Start {P2, P1}
    input  wire  [ 1:0]   i_select_n,           // Select {P2, P1}
    input  wire  [ 7:0]   i_status_a,           // REG_STATUS_A
    output logic [ 2:0]   o_p1_out,             // REG_POUTPUT D2-D0, P1 port outputs
    output logic [ 2:0]   o_p2_out,             // REG_POUTPUT D5-D3, P2 port outputs
    output logic [ 2:0]   o_crdbank,            // REG_CRDBANK, memory card bank
    //------------------------------------------//---------------------------------------
    // Z80 command and reply                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_snd_cmd_wr,         // Write pulse to REG_SOUND
    output logic [ 7:0]   o_snd_cmd,            // The command byte (with o_snd_cmd_wr)
    input  wire  [ 7:0]   i_snd_reply,          // Z80 reply, read from REG_SOUND
    //------------------------------------------//---------------------------------------
    // System                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_wdog_kick,          // Write pulse to REG_DIPSW
    output logic [ 7:0]   o_sys_latch           // System latch bits (above)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // I/O ranges by A19-A17 of the I/O offset ($300000 + 128 KiB x n)
    localparam logic [2:0] IO_P1     = 3'd0;    // $300000
    localparam logic [2:0] IO_SOUND  = 3'd1;    // $320000
    localparam logic [2:0] IO_P2     = 3'd2;    // $340000
    localparam logic [2:0] IO_STATB  = 3'd4;    // $380000

    // $380000 outputs by A6-A4
    localparam logic [2:0] OUT_POUTPUT = 3'd0;  // $380001
    localparam logic [2:0] OUT_CRDBANK = 3'd1;  // $380011

    localparam logic [7:0]  OPEN_BYTE  = 8'hFF;
    localparam logic [15:0] OPEN_WORD  = 16'hFFFF;
    localparam logic [3:0]  STATB_AES  = 4'b0111;  // AES, protect, no card (/CD2 /CD1)

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic [ 5:0]  r_poutput;                    // REG_POUTPUT
    logic [ 2:0]  r_crdbank;                    // REG_CRDBANK
    logic [ 7:0]  r_latch;                      // System latch

    // Combinational signals
    logic [ 2:0]  c_range;                      // I/O range, A19-A17
    logic [ 7:0]  c_status_b;                   // REG_STATUS_B
    logic         c_io_wr_even;                 // I/O write with D15-D8
    logic         c_io_wr_odd;                  // I/O write with D7-D0
    logic         c_out_wr;                     // Write to the $380000 outputs
    wire          w_unused;                     // Offset and data bits no register uses

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_range      = i_adr[19:17];
    assign c_status_b   = {STATB_AES, i_select_n[1], i_start_n[1],
                           i_select_n[0], i_start_n[0]};
    assign c_io_wr_even = i_io_sel && i_wr && i_be[1];
    assign c_io_wr_odd  = i_io_sel && i_wr && i_be[0];
    assign c_out_wr     = c_io_wr_odd && (c_range == IO_STATB);

    always_comb begin : IO_READ
        case (c_range)
            IO_P1:    o_io_dat = {i_p1_n, OPEN_BYTE};
            IO_SOUND: o_io_dat = {i_snd_reply, i_status_a};
            IO_P2:    o_io_dat = {i_p2_n, OPEN_BYTE};
            IO_STATB: o_io_dat = {c_status_b, OPEN_BYTE};
            default:  o_io_dat = OPEN_WORD;
        endcase
    end : IO_READ

    assign o_sys_dat    = OPEN_WORD;
    assign o_wdog_kick  = c_io_wr_odd && (c_range == IO_P1);
    assign o_snd_cmd_wr = c_io_wr_even && (c_range == IO_SOUND);
    assign o_snd_cmd    = i_dat[15:8];
    assign o_p1_out     = r_poutput[2:0];
    assign o_p2_out     = r_poutput[5:3];
    assign o_crdbank    = r_crdbank;
    assign o_sys_latch  = r_latch;
    assign w_unused     = &{1'b0, i_adr[16:7], i_dat[7:6]};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : OUTPUTS
        if (!i_rst_n) begin
            r_poutput <= 6'd0;
            r_crdbank <= 3'd0;
        end
        else if (c_out_wr) begin
            if (i_adr[6:4] == OUT_POUTPUT)
                r_poutput <= i_dat[5:0];
            else if (i_adr[6:4] == OUT_CRDBANK)
                r_crdbank <= i_dat[2:0];
        end
    end : OUTPUTS

    always_ff @(posedge i_clk) begin : SYSTEM_LATCH
        if (!i_rst_n) begin
            r_latch <= 8'd0;
        end
        else if (i_sys_sel && i_wr) begin
            r_latch[i_adr[3:1]] <= i_adr[4];
        end
    end : SYSTEM_LATCH

endmodule : ng_io
`default_nettype wire
