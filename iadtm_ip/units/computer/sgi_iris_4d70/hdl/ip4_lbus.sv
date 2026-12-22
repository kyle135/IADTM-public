//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_lbus.sv
//  Module:      ip4_lbus
//  Description:
//      The SGI IP4 board's local bus: an AHB-Lite slave that turns the CPU's transfers into
//      the one-clock strobes the local I/O blocks take, picks the read data, and reads the
//      PROM. After the address map of the reference model, tools/ip4sim.py:
//
//        0x1F60_0000-1F           SAA1099 sound, lane 0, write only: A0 is address bit 4
//        0x1F80_0000-1FBF_FFFF    the window ip4_lio and ip4_scsi decode themselves
//        0x1FB4_0000-F            8254 timer, lane 0, a register a word
//        0x1FB8_0000-FF           DUARTs 0-2, lane 0: DUART d's register r at word 4r + d
//        0x1FBC_0000-1FFF         NVRAM and clock, lane 0, a byte a word
//        0x1FC0_0000-3_FFFF       PROM, 256 KB; writes are dropped
//      Anything else reads 0 and takes writes, without an error.
//
//      The SAA1099 is a stub: there is no sound chip behind o_snd_*. The PROM only writes
//      it, so an answer is all it needs.
//
//      The CPU side takes ip4_mem's conventions (big-endian HADDR, HWSTRB by lane). On the
//      local bus o_be[k] is byte offset k, bits 31-8k down. A strobe lasts one clock, so a
//      read's side effect happens once. Read data is combinational, but the NVRAM's comes
//      a clock later.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module ip4_lbus
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // System clock
    input  wire           i_rst_n,              // Reset, active low, synchronous
    //------------------------------------------//---------------------------------------
    // AHB-Lite slave (CPU)                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_HSEL,
    input  wire  [31:0]   i_HADDR,
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [1:0]    i_HTRANS,
    input  wire  [2:0]    i_HSIZE,
    /* verilator lint_on UNUSEDSIGNAL */
    input  wire           i_HWRITE,
    input  wire  [31:0]   i_HWDATA,
    input  wire  [3:0]    i_HWSTRB,
    input  wire           i_HREADY,
    output logic [31:0]   o_HRDATA,
    output logic          o_HREADYOUT,
    output logic          o_HRESP,              // Always 0
    //------------------------------------------//---------------------------------------
    // Local bus                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [21:2]   o_adr,                // Word address from 0x1F80_0000
    output logic [3:0]    o_be,                 // Byte offsets of the access
    output logic [31:0]   o_wdat,               // Write data
    output logic          o_lio_wr,             // ip4_lio and ip4_scsi
    output logic          o_lio_rd,
    input  wire  [31:0]   i_lio_rdat,
    input  wire  [31:0]   i_scsi_rdat,
    output logic          o_nv_wr,              // ip4_nvram
    output logic          o_nv_rd,
    input  wire  [31:0]   i_nv_rdat,            // The clock after o_nv_rd
    output logic          o_pit_wr,             // i8254: register o_adr[3:2]
    output logic          o_pit_rd,
    input  wire  [7:0]    i_pit_rdat,
    output logic [2:0]    o_duart_wr,           // scn2681 0-2: register o_adr[7:4]
    output logic [2:0]    o_duart_rd,
    input  wire  [23:0]   i_duart_rdat,         // DUART d in bits 8d+7:8d
    output logic          o_snd_wr,             // SAA1099: o_adr[4] is its A0
    //------------------------------------------//---------------------------------------
    // PROM                                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_rom_req,            // Held until i_rom_ack
    output logic [17:2]   o_rom_adr,            // Word address
    input  wire           i_rom_ack,
    input  wire  [31:0]   i_rom_dat             // The word, with i_rom_ack
);

    typedef enum logic [2:0] {S_IDLE, S_STROBE, S_NVRAM, S_ROM, S_DONE} state_t;
    state_t      r_state;
    logic        r_wr;
    logic [31:2] r_adr;
    logic [3:0]  r_lanes;                       // Bytes a read reads, by lane
    logic [31:0] r_rdat;
    logic [31:0] w_rdat;
    logic [3:0]  w_lanes;

    // Bytes read, by size and offset (offset k is lane 3-k)
    function automatic logic [3:0] lanes_of(input logic [1:0] size, input logic [1:0] off);
        case (size)
            2'd0:    lanes_of = 4'b1000 >> off;
            2'd1:    lanes_of = off[1] ? 4'b0011 : 4'b1100;
            default: lanes_of = 4'b1111;
        endcase
    endfunction

    wire w_accept = i_HSEL && i_HTRANS[1] && i_HREADY;
    wire w_win    = (r_adr[31:22] == 10'h07E);          // 0x1F80_0000-0x1FBF_FFFF
    wire w_snd    = (r_adr[31:5]  == 27'h0FB0000) && (r_adr[3:2] == 2'd0);
    wire w_pit    = (r_adr[31:4]  == 28'h1FB4000);
    wire w_duart  = (r_adr[31:8]  == 24'h1FB800);
    wire w_nv     = (r_adr[31:13] == 19'h0FDE0);
    wire w_rom    = (r_adr[31:18] == 14'h07F0);
    wire w_wr     = (r_state == S_STROBE) && r_wr;
    wire w_rd     = (r_state == S_STROBE) && !r_wr;

    assign w_lanes  = r_wr ? i_HWSTRB : r_lanes;
    assign o_adr    = r_adr[21:2];
    assign o_be     = {w_lanes[0], w_lanes[1], w_lanes[2], w_lanes[3]};
    assign o_wdat   = i_HWDATA;
    assign o_lio_wr = w_wr && w_win;
    assign o_lio_rd = w_rd && w_win;
    assign o_nv_wr  = w_wr && w_nv;
    assign o_nv_rd  = w_rd && w_nv;
    assign o_pit_wr = w_wr && w_pit && o_be[0];
    assign o_pit_rd = w_rd && w_pit && o_be[0];
    assign o_snd_wr = w_wr && w_snd && o_be[0];
    genvar d;
    generate for (d = 0; d < 3; d = d + 1) begin : g_duart
        assign o_duart_wr[d] = w_wr && w_duart && o_be[0] && (r_adr[3:2] == d);
        assign o_duart_rd[d] = w_rd && w_duart && o_be[0] && (r_adr[3:2] == d);
    end endgenerate

    always_comb begin : p_rdat
        w_rdat = 32'd0;
        if (w_pit)        w_rdat[31:24] = i_pit_rdat;
        else if (w_duart) begin
            case (r_adr[3:2])
                2'd0:    w_rdat[31:24] = i_duart_rdat[7:0];
                2'd1:    w_rdat[31:24] = i_duart_rdat[15:8];
                2'd2:    w_rdat[31:24] = i_duart_rdat[23:16];
                default: w_rdat[31:24] = 8'd0;
            endcase
        end
        else if (w_win)   w_rdat = i_lio_rdat | i_scsi_rdat;    // each gives 0 for the other's
    end : p_rdat

    always_ff @(posedge i_clk) begin : p_ctl
        if (!i_rst_n) begin
            r_state <= S_IDLE;
            r_wr    <= 1'b0;
            r_adr   <= '0;
            r_lanes <= '0;
            r_rdat  <= '0;
        end else begin
            case (r_state)
                S_STROBE: begin
                    r_rdat  <= w_rdat;
                    r_state <= r_wr ? S_DONE : w_rom ? S_ROM : w_nv ? S_NVRAM : S_DONE;
                end
                S_NVRAM: begin
                    r_rdat  <= i_nv_rdat;
                    r_state <= S_DONE;
                end
                S_ROM:
                    if (i_rom_ack) begin
                        r_rdat  <= i_rom_dat;
                        r_state <= S_DONE;
                    end
                default: begin                                  // S_IDLE, S_DONE
                    r_state <= w_accept ? S_STROBE : S_IDLE;
                    if (w_accept) begin
                        r_wr    <= i_HWRITE;
                        r_adr   <= i_HADDR[31:2];
                        r_lanes <= lanes_of(i_HSIZE[1:0], i_HADDR[1:0]);
                    end
                end
            endcase
        end
    end : p_ctl

    assign o_rom_req   = (r_state == S_ROM);
    assign o_rom_adr   = r_adr[17:2];
    assign o_HRDATA    = r_rdat;
    assign o_HREADYOUT = (r_state == S_IDLE) || (r_state == S_DONE);
    assign o_HRESP     = 1'b0;

endmodule : ip4_lbus
`default_nettype wire
