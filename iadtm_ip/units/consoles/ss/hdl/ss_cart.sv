//---------------------------------------------------------------------------------------
//  Copyright (c) 2027 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_cart.sv
//  Module:      ss_cart
//  Description:
//      The cartridge in the Saturn's slot (Saturn Gate 12, doc/SS_GATE12.md): none, or one of
//      Sega's expansion RAM cartridges, as Sega's bulletin STN-47 ("Expansion Ram Cartridge
//      Manual Ver1.02") describes them. It answers ss's o_cart_* port.
//
//        i_kind  0 none; 1 the 8 Mbit cartridge, 1 MB; 2 the 32 Mbit cartridge, 4 MB
//        H'2240_0000-H'2247_FFFF, H'2260_0000-H'2267_FFFF   8 Mbit: DRAM0 and DRAM1
//        H'2240_0000-H'227F_FFFF                            32 Mbit
//        H'257E_FFFE  write the word 1 before the RAM is used
//        H'24FF_FFFF  the cartridge's ID: H'5A for 8 Mbit, H'5C for 32 Mbit
//
//      Everything else reads H'FF, as does a slot without a cartridge, and drops writes.
//      Ours where the bulletin is silent (VERIFY): before the word 1 is written, or after
//      another word is, the RAM reads H'FF and drops writes, its contents kept; so do the
//      8 Mbit cartridge's gaps. Reset closes the RAM again. The bulletin's access times
//      (about four times WRAM-L's) are Gate 13's.
//
//      The RAM is in the DDR, 4 MB through ss_ddr's port as four regions of 1 MB
//      (SS_RGN_CART + address bits 21-20), at the Saturn's own addresses. A cartridge cycle
//      occupies the C-bus, so its memory cycle can share the C-bus's port: the two never
//      ask at once.
//
//      The port: i_req with its address and data is held until o_ready (one clock) and
//      drops or changes on the next. Towards the memory the same.
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_cart
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Fabric clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire  [1:0]    i_kind,               // 0 none, 1 8 Mbit, 2 32 Mbit
    //------------------------------------------//---------------------------------------
    // ss's cartridge port                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_req,                // Cycle request
    input  wire  [4:0]    i_rgn,                // SS_RGN_CS0/CS1/DUMMY
    input  wire  [24:0]   i_ofs,                // Offset in the region
    input  wire           i_we,                 // Write
    input  wire  [3:0]    i_be,                 // Byte enables, bit 3 = D31-D24
    input  wire  [31:0]   i_wdat,               // Write data
    output logic          o_ready,              // Cycle done (one clock)
    output logic [31:0]   o_rdat,               // Read data, with o_ready
    //------------------------------------------//---------------------------------------
    // The DDR, through ss_ddr's port           // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_m_req,
    output logic [4:0]    o_m_rgn,              // SS_RGN_CART0-3
    output logic [19:0]   o_m_ofs,
    output logic          o_m_we,
    output logic [3:0]    o_m_be,
    output logic [31:0]   o_m_wdat,
    input  wire           i_m_ready,
    input  wire  [31:0]   i_m_rdat
);
    `include "ss_defs.svh"

    localparam logic [1:0] K_8M = 2'd1, K_32M = 2'd2;

    logic        r_open;                        // The word 1 was written

    wire         w_take = i_req && !o_m_req && !o_ready;
    wire         w_in   = i_rgn == SS_RGN_CS0 && i_ofs[24:22] == 3'b001 &&
                          (i_kind == K_32M || (i_kind == K_8M && i_ofs[20:19] == 2'b00));
    wire         w_ram  = w_in && r_open;
    wire         w_id   = i_rgn == SS_RGN_CS1 && i_ofs[23:2] == 22'h3F_FFFF;
    wire         w_init = i_rgn == SS_RGN_DUMMY && i_ofs[22:2] == 21'h1F_BFFF && i_we &&
                          i_be[1:0] == 2'b11;

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_open <= 1'b0; o_ready <= 1'b0; o_rdat <= '1;
            o_m_req <= 1'b0; o_m_rgn <= '0; o_m_ofs <= '0; o_m_we <= 1'b0;
            o_m_be <= '0; o_m_wdat <= '0;
        end else begin
            o_ready <= 1'b0;
            if (o_m_req && i_m_ready) begin
                o_m_req <= 1'b0;
                o_ready <= 1'b1;
                o_rdat  <= i_m_rdat;
            end
            if (w_take) begin
                o_m_rgn  <= SS_RGN_CART + 5'(i_ofs[21:20]);
                o_m_ofs  <= i_ofs[19:0];
                o_m_we   <= i_we;
                o_m_be   <= i_be;
                o_m_wdat <= i_wdat;
                if (w_ram) o_m_req <= 1'b1;
                else begin
                    o_ready <= 1'b1;
                    o_rdat  <= {24'hFF_FFFF, (w_id && i_kind == K_8M)  ? 8'h5A :
                                             (w_id && i_kind == K_32M) ? 8'h5C : 8'hFF};
                end
                if (w_init) r_open <= i_wdat[15:0] == 16'd1;
            end
        end
    end
endmodule
`default_nettype wire
