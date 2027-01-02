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
//        H'2002004          player 1's sticks, one word, to be read only
//        H'2010000-201FFFF  the triangle engine: registers, and corners from H'2018000 on
//        H'3000000-301FFFF  work RAM (greek_ram)
//        H'4000000-7FFFFFF  DDR, 64 MB (greek_ddr)
//        elsewhere          nothing: reads 0, ignores writes, and sets o_fault
//
//      Registers stand on both sides of the SH-2, and they change only with i_ce: its cycle is
//      taken into r_*, and o_ready and o_rdat bring the answer. So every path from and to the
//      SH-2 has a whole SH-2 clock, and no other path is longer than one of i_clk. A word that is
//      read takes three SH-2 clocks, from memory and from the registers, but from the DDR about ten.
//
//      A write to the work RAM or the DDR takes the SH-2 one clock: o_ready is there before it asks
//      (r_free), and the write is made while the SH-2 goes on. There is room for one, and whatever
//      the SH-2 wants next waits until it is made. So all cycles are made in the SH-2's order, and
//      when it writes to an engine's register, what it wrote before is in the memory. Writes to
//      registers are waited for, or an interrupt that the SH-2 has just cleared would still be there.
//      So is the triangle engine's control, H'2010000 to H'201002F; what it is given to draw, from
//      H'2010030 on, is taken as a write to the memory is.
//
//      A line of the SH-2's cache (i_burst) is one cycle here. The SH-2 asks for its two halves one
//      after the other, and nothing comes between them; so the second is ready an SH-2 clock after
//      the first. Of each half the word at i_adr is on o_rdat and the other one on o_rdat_mate.
//      From the DDR both halves come at once.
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
    input  wire            i_burst,             // Half of a line, 8 bytes
    input  wire  [3:0]     i_be,                // Bit 3: bits 31:24
    input  wire  [31:0]    i_wdat,
    output logic           o_ready,             // It is done, or a write is taken
    output logic [31:0]    o_rdat,
    output logic [31:0]    o_rdat_mate,         // Of a line: the other word of the 8 bytes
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
    output logic           o_ram_pair,          // Read 8 bytes
    (* dont_touch = "true" *)                  // Its own copy of o_adr, since its block RAMs lie far apart
    output logic [16:2]    o_ram_adr,
    (* dont_touch = "true" *)                  // And of o_wdat
    output logic [31:0]    o_ram_wdat,
    input  wire  [31:0]    i_ram_rdat,          // From the next clock on
    input  wire  [31:0]    i_ram_rdat_mate,
    //------------------------------------------//---------------------------------------
    // DDR                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic           o_ddr_ena,           // Pulse: read or write
    output logic           o_ddr_line,          // Read the whole line
    input  wire            i_ddr_done,          // Pulse: it is done
    input  wire  [127:0]   i_ddr_line,          // From i_ddr_done on (greek_ddr)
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
    input  wire  [31:0]    i_sticks,            // Read at H'2002004, in the same way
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
    logic [31:0]     c_rdat, c_rdat_mate;
    logic            r_on;                      // A cycle is on
    logic            r_free;                    // None is, or it will be made by the next i_ce: the next one can be taken
    logic            r_post;                    // The SH-2 doesn't wait for it
    logic            r_ready;                   // The SH-2's wait is over
    logic            r_line;                    // It is a line
    logic            r_left;                    // and this is its first half
    logic            r_begun;                   // and this isn't its first clock
    logic            r_reg_done;                // The registers or the DDR have answered
    logic [31:0]     r_reg_dat;
    logic [31:0]     r_rom_dat, r_rom_mate;
    logic [31:0]     m_rom [0:4095];
    wire             w_go   = r_on && !r_begun;
    wire             w_post = i_we && ((c_region == R_RAM) || (c_region == R_DDR) ||
                                       ((c_region == R_TRI) && ((i_adr[15:6] != 10'd0) || (i_adr[5:4] == 2'b11))));  // Not its first 48 bytes
    wire             w_take = i_req && r_free && !r_ready;
    wire             w_more = r_line && r_left;
    wire             w_done = ((r_region == R_REGS) || (r_region == R_TRI) || (r_region == R_DDR)) ? r_reg_done : r_begun;
    wire             w_unused = &{1'b0, o_adr[1:0]};

    initial $readmemh(HEX_FILE, m_rom);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : DECODE
        if      (i_adr[26:14] == 13'h0000) c_region = R_ROM;
        else if (i_adr[26:13] == 14'h1000) c_region = R_REGS;
        else if (i_adr[26:3] == 24'h400400) c_region = R_PADS;
        else if (i_adr[26:16] == 11'h201)  c_region = R_TRI;
        else if (i_adr[26:17] == 10'h180)  c_region = R_RAM;
        else if (i_adr[26])                c_region = R_DDR;
        else                               c_region = R_NONE;
    end : DECODE

    always_comb begin : READ
        case (r_region)
            R_ROM:   c_rdat = r_rom_dat;
            R_REGS, R_TRI: c_rdat = r_reg_dat;
            R_DDR:   c_rdat = i_ddr_line[{o_adr[3] || !r_line, o_adr[2], 5'd0} +: 32];
            R_RAM:   c_rdat = i_ram_rdat;
            R_PADS:  c_rdat = o_adr[2] ? i_sticks : i_pads;
            default: c_rdat = 32'd0;
        endcase
        case (r_region)                         // Only of a line
            R_ROM:   c_rdat_mate = r_rom_mate;
            R_RAM:   c_rdat_mate = i_ram_rdat_mate;
            default: c_rdat_mate = i_ddr_line[{o_adr[3], !o_adr[2], 5'd0} +: 32];
        endcase
    end : READ

    assign o_ram_ena = w_go && (r_region == R_RAM);
    assign o_ram_pair = r_line;
    assign o_ddr_ena = w_go && (r_region == R_DDR) && !r_reg_done;
    assign o_ddr_line = r_line;
    assign o_ready   = r_ready || (r_free && w_post);
    assign o_psel    = r_on && (r_region == R_REGS) && !r_reg_done;
    assign o_tri_psel = r_on && (r_region == R_TRI) && !r_reg_done;
    assign o_penable = (o_psel || o_tri_psel) && r_begun;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SH2_SIDE
        if (!i_rst_n) begin
            r_on    <= 1'b0;
            r_free  <= 1'b1;
            r_ready <= 1'b0;
        end
        else if (i_ce) begin
            r_ready <= r_on && w_done && !r_post;
            if (w_take) begin
                r_on   <= 1'b1;
                r_free <= w_post && (c_region == R_RAM);
            end
            else if (r_on && w_done) begin
                r_on   <= w_more;
                r_free <= !w_more;
            end
        end
        if (i_ce && w_take) begin
            o_adr  <= i_adr;
            r_region <= c_region;
            o_ram_adr <= i_adr[16:2];
            o_ram_wdat <= i_wdat;
            o_we   <= i_we;
            o_be   <= i_be;
            o_wdat <= i_wdat;
            r_post <= w_post;
            r_line <= i_burst && ((c_region == R_ROM) || (c_region == R_RAM) || (c_region == R_DDR));
            r_left <= 1'b1;
        end
        else if (i_ce && r_on && w_done && w_more) begin
            o_adr[3]     <= !o_adr[3];
            o_ram_adr[3] <= !o_ram_adr[3];
            r_left       <= 1'b0;
        end
        if (i_ce) begin
            o_rdat      <= c_rdat;
            o_rdat_mate <= c_rdat_mate;
        end
    end : SH2_SIDE

    always_ff @(posedge i_clk) begin : CYCLE
        if (!i_rst_n) begin
            r_begun    <= 1'b0;
            r_reg_done <= 1'b0;
            o_fault    <= 1'b0;
        end
        else begin
            r_begun <= r_on && !(i_ce && w_done);   // The next cycle, or half of a line, begins anew
            if (!r_on)                      r_reg_done <= 1'b0;
            else if ((o_penable && i_pready) || i_ddr_done) r_reg_done <= 1'b1;
            if (w_go && ((r_region == R_NONE) || (o_we && ((r_region == R_ROM) || (r_region == R_PADS))))) o_fault <= 1'b1;
            if (o_penable && i_pready && i_pslverr) o_fault <= 1'b1;
        end
        if (w_go) begin
            r_rom_dat  <= m_rom[o_adr[13:2]];
            r_rom_mate <= m_rom[{o_adr[13:3], !o_adr[2]}];
        end
        if (o_penable && i_pready) r_reg_dat <= i_prdata;
    end : CYCLE

endmodule : greek_bus
`default_nettype wire
