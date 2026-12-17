//---------------------------------------------------------------------------------------
// File Name: ps1_irq.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 interrupt controller (I_STAT, I_MASK)
//      Eleven interrupt sources feed the CPU's single hardware interrupt (COP0
//      Cause.IP2). Following psx-spx and DuckStation:
//        0x1F801070  I_STAT  bit n is set on a rising edge of source n; writing a 0
//                            bit acknowledges it, writing a 1 leaves it as it is
//        0x1F801074  I_MASK  bit n enables source n
//      o_irq is high while any bit is set in both. Bits 0-10 are VBLANK, GPU, CD-ROM,
//      DMA, timers 0-2, controller/memory card, SIO, SPU and lightpen/PIO; bits 11-31
//      read as 0 and ignore writes. A write's disabled byte lanes leave their bits as
//      they are. An edge that arrives with an acknowledge of the same bit stays set.
//
//      Reference: https://psx-spx.consoledev.net/interrupts/
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_irq
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System bus clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (0x1F801070-0x1F801077)
    input  wire         i_adr,          // Address bit 2: 0 = I_STAT, 1 = I_MASK
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data (registered, 1-cycle latency)
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [10:0] i_irq_src,      // Source lines (bit n = I_STAT bit n)
    output wire         o_irq           // To the CPU (Cause.IP2)
);

    logic [10:0] r_stat;
    logic [10:0] r_mask;
    logic [10:0] r_src_last;

    wire         w_access  = i_sel && (i_we || i_re);
    // An access commits once, on its first cycle (the CPU leaves an idle cycle between
    // accesses): an I_STAT acknowledge must not also clear a source latched during its
    // second cycle
    wire         w_commit  = w_access && !o_ack;
    wire         w_write   = w_commit && i_we;
    wire  [31:0] w_lanes   = {{8{i_byte_en[3]}}, {8{i_byte_en[2]}}, {8{i_byte_en[1]}}, {8{i_byte_en[0]}}};
    wire  [10:0] w_rising  = i_irq_src & ~r_src_last;
    // I_STAT write: AND with the data in the enabled lanes, 1s elsewhere
    wire  [10:0] w_stat_and = (w_write && !i_adr) ? (i_wdat[10:0] | ~w_lanes[10:0]) : 11'h7FF;

    assign o_irq = |(r_stat & r_mask);

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_stat     <= 11'd0;
            r_mask     <= 11'd0;
            r_src_last <= 11'd0;
            o_ack      <= 1'b0;
            o_rdat     <= 32'd0;
        end else begin
            r_src_last <= i_irq_src;
            r_stat     <= (r_stat & w_stat_and) | w_rising;
            if (w_write && i_adr) begin
                r_mask <= (r_mask & ~w_lanes[10:0]) | (i_wdat[10:0] & w_lanes[10:0]);
            end
            o_ack <= w_access;
            if (w_commit && i_re) begin
                o_rdat <= {21'd0, i_adr ? r_mask : r_stat};
            end
        end
    end

endmodule : ps1_irq
`default_nettype wire
