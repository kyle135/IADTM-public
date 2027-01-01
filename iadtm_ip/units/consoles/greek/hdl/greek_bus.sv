//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        greek_bus.sv
//  Module:      greek_bus
//  Description:
//      What the SH-2 sees outside its chip (A26-A0; add H'20000000 to go past its cache):
//
//        H'0000000-0003FFF  boot ROM, 16 KB: the program, from HEX_FILE
//        H'2000000-2000FFF  the sprite engine's registers (APB), 32 bits at a time or less
//        H'2001000-2001FFF  the sample engine's registers, 32 bits at a time
//        H'2002000          the game pads, one word, to be read only
//        H'2010000-201FFFF  the triangle engine: registers, and corners from H'2018000 on
//        H'3000000-301FFFF  work RAM (greek_ram)
//        H'4000000-7FFFFFF  DDR, 64 MB (greek_ddr)
//        elsewhere          nothing: reads 0, ignores writes, and sets o_fault
//
//      Registers stand on both sides of the SH-2, and they change only with i_ce: its cycle is
//      taken into r_*, and o_ready and o_rdat bring the answer. So every path from and to the
//      SH-2 has a whole SH-2 clock, and no other path is longer than one of i_clk. A word takes
//      three SH-2 clocks, from memory and from the registers, but from the DDR about ten.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module greek_bus
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter              HEX_FILE = "greek_demo.hex" // The program, 32-bit words for $readmemh
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_ce,                // The SH-2's clocks, never two in a row
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // SH-2                                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_req,               // A cycle, until o_ready
    input  wire  [26:0]    i_adr,
    input  wire            i_we,
    input  wire  [3:0]     i_be,                // Bit 3: bits 31:24
    input  wire  [31:0]    i_wdat,
    output logic           o_ready,             // It is done; held until a clock with i_ce
    output logic [31:0]    o_rdat,
    //------------------------------------------//---------------------------------------
    // The cycle, for the RAM and the registers // Descriptions
    //------------------------------------------//---------------------------------------
    (* dont_touch = "true" *)                  // Or Vivado takes it into the ROM's block RAM, where
    output logic [26:0]    o_adr,               // the constraints for the SH-2's paths don't find it
    output logic           o_we,
    output logic [3:0]     o_be,
    output logic [31:0]    o_wdat,
    //------------------------------------------//---------------------------------------
    // Work RAM                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_ram_ena,           // Read or write in this clock
    (* dont_touch = "true" *)                  // Its own copy of o_adr, since its block RAMs lie far apart
    output logic [16:2]    o_ram_adr,
    (* dont_touch = "true" *)                  // And of o_wdat
    output logic [31:0]    o_ram_wdat,
    input  wire  [31:0]    i_ram_rdat,          // From the next clock on
    //------------------------------------------//---------------------------------------
    // DDR                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_ddr_ena,           // Pulse: read or write
    input  wire            i_ddr_done,          // Pulse: it is done
    input  wire  [31:0]    i_ddr_rdat,          // with i_ddr_done
    //------------------------------------------//---------------------------------------
    // Engines, APB                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_psel,              // Sprites, or with A12 sound
    output logic           o_tri_psel,          // Triangles
    output logic           o_penable,
    input  wire            i_pready,
    input  wire  [31:0]    i_prdata,
    input  wire            i_pslverr,
    //------------------------------------------//---------------------------------------
    // Game pads                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [31:0]    i_pads,              // Read at H'2002000; synchronous to i_clk
    //------------------------------------------//---------------------------------------
    // Monitor                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_fault              // Stays 1: a cycle to where nothing is
);
    //-----------------------------------------------------------------------------------
    // Types and local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] { R_ROM, R_REGS, R_RAM, R_DDR, R_PADS, R_TRI, R_NONE } region_t;

    region_t         c_region;                  // Of the SH-2's address, for which there are three clocks
    (* dont_touch = "true" *)                   // Not coded anew: the constraints look for it by its name
    region_t         r_region;                  // Of the cycle that is on: always that of o_adr
    logic [31:0]     c_rdat;
    logic            r_on;                      // A cycle is on
    logic            r_begun;                   // and this isn't its first clock
    logic            r_reg_done;                // The registers or the DDR have answered
    logic [31:0]     r_reg_dat;
    logic [31:0]     r_rom_dat;
    logic [31:0]     m_rom [0:4095];
    wire             w_go   = r_on && !r_begun;
    wire             w_done = ((r_region == R_REGS) || (r_region == R_TRI) || (r_region == R_DDR)) ? r_reg_done : r_begun;
    wire             w_unused = &{1'b0, o_adr[1:0]};

    initial $readmemh(HEX_FILE, m_rom);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : DECODE
        if      (i_adr[26:14] == 13'h0000) c_region = R_ROM;
        else if (i_adr[26:13] == 14'h1000) c_region = R_REGS;
        else if (i_adr[26:2] == 25'h0800800) c_region = R_PADS;
        else if (i_adr[26:16] == 11'h201)  c_region = R_TRI;
        else if (i_adr[26:17] == 10'h180)  c_region = R_RAM;
        else if (i_adr[26])                c_region = R_DDR;
        else                               c_region = R_NONE;
    end : DECODE

    always_comb begin : READ
        case (r_region)
            R_ROM:   c_rdat = r_rom_dat;
            R_REGS, R_TRI,
            R_DDR:   c_rdat = r_reg_dat;
            R_RAM:   c_rdat = i_ram_rdat;
            R_PADS:  c_rdat = i_pads;
            default: c_rdat = 32'd0;
        endcase
    end : READ

    assign o_ram_ena = w_go && (r_region == R_RAM);
    assign o_ddr_ena = w_go && (r_region == R_DDR);
    assign o_psel    = r_on && (r_region == R_REGS) && !r_reg_done;
    assign o_tri_psel = r_on && (r_region == R_TRI) && !r_reg_done;
    assign o_penable = (o_psel || o_tri_psel) && r_begun;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SH2_SIDE
        if (!i_rst_n) begin
            r_on    <= 1'b0;
            o_ready <= 1'b0;
        end
        else if (i_ce) begin
            o_ready <= r_on && w_done;
            r_on    <= r_on ? !w_done : (i_req && !o_ready);
        end
        if (i_ce) begin                         // The SH-2 holds these until o_ready
            o_adr  <= i_adr;
            r_region <= c_region;
            o_ram_adr <= i_adr[16:2];
            o_ram_wdat <= i_wdat;
            o_we   <= i_we;
            o_be   <= i_be;
            o_wdat <= i_wdat;
            o_rdat <= c_rdat;
        end
    end : SH2_SIDE

    always_ff @(posedge i_clk) begin : CYCLE
        if (!i_rst_n) begin
            r_begun    <= 1'b0;
            r_reg_done <= 1'b0;
            o_fault    <= 1'b0;
        end
        else begin
            r_begun <= r_on;
            if (!r_on)                      r_reg_done <= 1'b0;
            else if ((o_penable && i_pready) || i_ddr_done) r_reg_done <= 1'b1;
            if (w_go && ((r_region == R_NONE) || (o_we && ((r_region == R_ROM) || (r_region == R_PADS))))) o_fault <= 1'b1;
            if (o_penable && i_pready && i_pslverr) o_fault <= 1'b1;
        end
        if (w_go) r_rom_dat <= m_rom[o_adr[13:2]];
        if (i_ddr_done)                 r_reg_dat <= i_ddr_rdat;
        else if (o_penable && i_pready) r_reg_dat <= i_prdata;
    end : CYCLE

endmodule : greek_bus
`default_nettype wire
