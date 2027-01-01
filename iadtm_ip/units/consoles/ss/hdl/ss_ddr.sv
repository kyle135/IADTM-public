//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_ddr.sv
//  Module:      ss_ddr
//  Description:
//      The Saturn's C-bus memories in an external DDR, over one AXI3 master of 64 bits
//      such as the Zynq's S_AXI_HP0 (zedboard_ps7_hp0). Saturn Gate 3 step 4
//      (doc/SS_GATE3.md). It answers ss's o_cmem_* port; all on i_clk.
//
//      The layout (byte address in the DDR = the region's base + the offset ss_map
//      gives; each memory keeps the Saturn's byte order, so a dump loads as it is):
//        BIOS     BIOS_BASE    512 KB   writes are dropped (ready at once)
//        WRAM-L   WRAML_BASE   1 MB
//        WRAM-H   WRAMH_BASE   1 MB
//        backup   BACKUP_BASE  64 KB    32 KB on odd bytes, as ss_map gives it
//        sound    SND_BASE     512 KB   sound RAM (SS_RGN_SNDRAM, from ss_ddr_arb)
//        VDP1     VDP1_BASE    1 MB     VRAM, then both framebuffers (SS_RGN_VDP1_VRAM,
//                                       from ss_ddr_arb, as ss_vdp1's o_mem_adr)
//        cart     CART_BASE    4 MB     the RAM cartridge (SS_RGN_CART, four regions of
//                                       1 MB, from ss_cart)
//      Any other region answers at once and reads 0. Sound, VDP1 and cart never come from ss's
//      C-bus port (ss_map sends them to the B-bus); ss_ddr_arb puts the 16-bit memory
//      ports of ss_scsp and ss_vdp1 on them.
//
//      The C-bus is big-endian (byte enable 3 = D31-D24 = the lowest address); AXI's
//      byte lanes are little-endian by address. A longword at offset o is the four
//      bytes at o..o+3 of the beat at o & ~7, lanes (o & 4) .. (o & 4) + 3, so each byte
//      keeps its address: D31-D24 goes to lane (o & 4), D7-D0 to lane (o & 4) + 3.
//
//      One AXI transaction at a time:
//        * A write is one beat with its byte strobes; ready with the B response.
//        * A read is one beat; ready with the R beat.
//        * A cache line fill (o_cmem_burst on four longword reads of one 16-byte line,
//          the first being any of them) reads the whole line as one INCR burst of two
//          beats on its first read; the other three answer from the line buffer on the
//          clock after their request. Any write or other read empties the buffer.
//      The device's ready is one clock (ss_cbus drops the request on the next).
//      Errors (o_err, sticky until reset): a response other than OKAY, or no handshake
//      for TIMEOUT clocks (the DDR is not up: ps7_init has not run). After a timeout the
//      transaction is dropped and the cycle ends with read data 0.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_ddr
#(  parameter logic [31:0] BIOS_BASE   = 32'h0200_0000,
    parameter logic [31:0] WRAML_BASE  = 32'h0210_0000,
    parameter logic [31:0] WRAMH_BASE  = 32'h0220_0000,
    parameter logic [31:0] BACKUP_BASE = 32'h0230_0000,
    parameter logic [31:0] SND_BASE    = 32'h0240_0000,
    parameter logic [31:0] VDP1_BASE   = 32'h0250_0000,
    parameter logic [31:0] CART_BASE   = 32'h0260_0000,
    parameter int          TIMEOUT     = 1 << 16        // clocks without a handshake
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock, also the AXI clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    output logic          o_err,                // AXI error or timeout (sticky)
    //------------------------------------------//---------------------------------------
    // ss C-bus memory port                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [4:0]    i_rgn,                // SS_RGN_BIOS/WRAML/WRAMH/BACKUP/
                                                //   SNDRAM/VDP1_VRAM
    input  wire  [19:0]   i_ofs,                // Byte offset in the memory
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_wdat,               // Write data
    input  wire           i_burst,              // Part of a line fill
    output logic          o_ready,              // Cycle done (one clock)
    output logic [31:0]   o_rdat,               // Read data, with o_ready
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64 bits                     // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic [5:0]    o_arid,
    output logic [3:0]    o_arlen,
    output logic [1:0]    o_arsize,
    output logic [1:0]    o_arburst,
    output logic          o_arvalid,
    input  wire           i_arready,
    input  wire  [63:0]   i_rdata,
    input  wire  [5:0]    i_rid,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic [5:0]    o_awid,
    output logic [3:0]    o_awlen,
    output logic [1:0]    o_awsize,
    output logic [1:0]    o_awburst,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [5:0]    o_wid,
    output logic [7:0]    o_wstrb,
    output logic          o_wlast,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [5:0]    i_bid,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);
    `include "ss_defs.svh"

    typedef enum logic [2:0] { S_IDLE, S_AR, S_R, S_AW, S_B, S_DONE } state_t;

    state_t      r_st;
    logic [31:0] r_tmo;
    logic        r_aw_done, r_w_done;
    logic        r_fill;                        // the read is a line fill
    logic        r_beat;                        // the fill's beat
    logic        r_hi;                          // the longword is the beat's lanes 7-4
    logic [1:0]  r_word;                        // the fill's wanted longword
    logic        r_lv;                          // the line buffer holds a line
    logic [4:0]  r_lrgn;
    logic [15:0] r_lline;                       // ofs[19:4]
    logic [31:0] r_line [4];                    // big-endian longwords 0-3

    // The DDR byte address of the cycle; the memory's size masks the offset.
    logic        w_mem;
    logic [31:0] w_addr;
    always_comb begin
        w_mem  = 1'b1;
        w_addr = '0;
        unique case (i_rgn)
            SS_RGN_BIOS:   w_addr = BIOS_BASE   + {13'd0, i_ofs[18:0]};
            SS_RGN_WRAML:  w_addr = WRAML_BASE  + {12'd0, i_ofs[19:0]};
            SS_RGN_WRAMH:  w_addr = WRAMH_BASE  + {12'd0, i_ofs[19:0]};
            SS_RGN_BACKUP: w_addr = BACKUP_BASE + {16'd0, i_ofs[15:0]};
            SS_RGN_SNDRAM: w_addr = SND_BASE    + {13'd0, i_ofs[18:0]};
            SS_RGN_VDP1_VRAM: w_addr = VDP1_BASE + {12'd0, i_ofs[19:0]};
            SS_RGN_CART, SS_RGN_CART + 5'd1, SS_RGN_CART + 5'd2, SS_RGN_CART + 5'd3:
                           w_addr = CART_BASE + {10'd0, 2'(i_rgn - SS_RGN_CART), i_ofs[19:0]};
            default:       w_mem  = 1'b0;
        endcase
    end

    // Big-endian longword <-> the four lanes of its half of the beat.
    function automatic logic [31:0] f_swap(input logic [31:0] d);
        return {d[7:0], d[15:8], d[23:16], d[31:24]};
    endfunction

    wire w_first = i_req && r_st == S_IDLE && !o_ready;
    wire w_hit   = r_lv && i_burst && !i_we && i_rgn == r_lrgn && i_ofs[19:4] == r_lline;
    wire w_tmo   = (r_st == S_AR || r_st == S_R || r_st == S_AW || r_st == S_B) &&
                   (r_tmo == TIMEOUT[31:0]);

    assign o_arid    = '0;
    assign o_arsize  = 2'b11;
    assign o_arburst = 2'b01;
    assign o_awid    = '0;
    assign o_awlen   = '0;
    assign o_awsize  = 2'b11;
    assign o_awburst = 2'b01;
    assign o_wid     = '0;
    assign o_wlast   = 1'b1;
    assign o_rready  = (r_st == S_R);
    assign o_bready  = (r_st == S_B);

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st <= S_IDLE; r_tmo <= '0; o_err <= 1'b0;
            r_aw_done <= 1'b0; r_w_done <= 1'b0;
            r_fill <= 1'b0; r_beat <= 1'b0; r_hi <= 1'b0; r_word <= '0;
            r_lv <= 1'b0; r_lrgn <= '0; r_lline <= '0;
            o_ready <= 1'b0; o_rdat <= '0;
            o_arvalid <= 1'b0; o_araddr <= '0; o_arlen <= '0;
            o_awvalid <= 1'b0; o_awaddr <= '0; o_wvalid <= 1'b0;
            o_wdata <= '0; o_wstrb <= '0;
        end else begin
            o_ready <= 1'b0;
            r_tmo   <= (r_st == S_IDLE || r_st == S_DONE) ? '0 : r_tmo + 32'd1;

            unique case (r_st)
                S_IDLE: if (w_first) begin
                    r_hi   <= i_ofs[2];
                    r_word <= i_ofs[3:2];
                    if (!w_mem || (i_we && i_rgn == SS_RGN_BIOS)) begin
                        // no memory, or a BIOS write: done at once
                        o_ready <= 1'b1;
                        o_rdat  <= '0;
                        r_st    <= S_DONE;
                    end else if (w_hit) begin
                        o_ready <= 1'b1;
                        o_rdat  <= r_line[i_ofs[3:2]];
                        r_st    <= S_DONE;
                    end else if (i_we) begin
                        r_lv      <= 1'b0;
                        o_awaddr  <= {w_addr[31:3], 3'b000};
                        o_awvalid <= 1'b1;
                        o_wdata   <= i_ofs[2] ? {f_swap(i_wdat), 32'd0}
                                              : {32'd0, f_swap(i_wdat)};
                        o_wstrb   <= i_ofs[2] ? {i_be[0], i_be[1], i_be[2], i_be[3], 4'd0}
                                              : {4'd0, i_be[0], i_be[1], i_be[2], i_be[3]};
                        o_wvalid  <= 1'b1;
                        r_aw_done <= 1'b0;
                        r_w_done  <= 1'b0;
                        r_st      <= S_AW;
                    end else begin
                        r_fill    <= i_burst;
                        r_lv      <= 1'b0;
                        r_lrgn    <= i_rgn;
                        r_lline   <= i_ofs[19:4];
                        r_beat    <= 1'b0;
                        o_araddr  <= i_burst ? {w_addr[31:4], 4'b0000}
                                             : {w_addr[31:3], 3'b000};
                        o_arlen   <= i_burst ? 4'd1 : 4'd0;
                        o_arvalid <= 1'b1;
                        r_st      <= S_AR;
                    end
                end
                S_AR: if (i_arready) begin
                    o_arvalid <= 1'b0;
                    r_st      <= S_R;
                end
                S_R: if (i_rvalid) begin
                    if (i_rresp != 2'b00) o_err <= 1'b1;
                    if (r_fill) begin
                        r_line[{r_beat, 1'b0}] <= f_swap(i_rdata[31:0]);
                        r_line[{r_beat, 1'b1}] <= f_swap(i_rdata[63:32]);
                        if (r_word[1] == r_beat)
                            o_rdat <= f_swap(r_word[0] ? i_rdata[63:32] : i_rdata[31:0]);
                        r_beat <= 1'b1;
                    end else
                        o_rdat <= f_swap(r_hi ? i_rdata[63:32] : i_rdata[31:0]);
                    if (i_rlast) begin
                        r_lv    <= r_fill;
                        o_ready <= 1'b1;
                        r_st    <= S_DONE;
                    end
                end
                S_AW: begin
                    if (i_awready && o_awvalid) begin o_awvalid <= 1'b0; r_aw_done <= 1'b1; end
                    if (i_wready && o_wvalid)   begin o_wvalid  <= 1'b0; r_w_done  <= 1'b1; end
                    if ((r_aw_done || (i_awready && o_awvalid)) &&
                        (r_w_done  || (i_wready  && o_wvalid))) r_st <= S_B;
                end
                S_B: if (i_bvalid) begin
                    if (i_bresp != 2'b00) o_err <= 1'b1;
                    o_ready <= 1'b1;
                    r_st    <= S_DONE;
                end
                S_DONE: r_st <= S_IDLE;         // the request drops on this clock
                default: r_st <= S_IDLE;
            endcase

            // No handshake for TIMEOUT clocks: give the transaction up
            if (w_tmo) begin
                o_err     <= 1'b1;
                o_arvalid <= 1'b0;
                o_awvalid <= 1'b0;
                o_wvalid  <= 1'b0;
                r_lv      <= 1'b0;
                o_rdat    <= '0;
                o_ready   <= 1'b1;
                r_st      <= S_DONE;
            end
        end
    end

    wire unused = &{1'b0, i_rid, i_bid, w_addr[2:0]};
endmodule
`default_nettype wire
