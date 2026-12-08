//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_apb_mailbox.sv
//  Module:      ml505_apb_mailbox
//  Description:
//      Sixteen 32-bit registers the CPU reads and writes over APB (offsets 0x00-0x3C),
//      all visible on o_words for the JTAG debug register, so firmware can report
//      progress and results with no serial cable. Word n is o_words[32n +: 32].
//      Every access completes in one cycle; there are no errors.
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_apb_mailbox
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer O = 8,                    // APB slave-select width
    parameter integer I = 0                     // This slave's index in i_pselx
)  (//------------------------------------------//---------------------------------------
    // APB                                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,              // APB clock
    input  wire            i_presetn,           // Active-low reset
    input  wire [5:0]      i_paddr,             // Register offset
    input  wire [O-1:0]    i_pselx,             // One-hot slave select
    input  wire            i_penable,           // Access phase
    input  wire            i_pwrite,            // 1 = write
    input  wire [31:0]     i_pwdata,            // Write data
    output wire            o_pready,            // Always ready
    output wire [31:0]     o_prdata,            // Read data
    output wire            o_pslverr,           // Never an error
    //------------------------------------------//---------------------------------------
    // Debug                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [511:0]    o_words              // All sixteen registers
);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // XST 14.7 rejects a variable part-select ("Variable index is not supported
    // in signal"), so both the read mux and the write decode loop over constant
    // indices. Each block has its own loop variable: one integer shared by two
    // always blocks synthesized to every word taking the first write only.
    wire [3:0] w_index = i_paddr[5:2];
    reg [31:0] r_rdata;
    integer    k_rd;                            // Read-mux loop index
    integer    k_wr;                            // Write-decode loop index

    assign o_pready  = 1'b1;
    assign o_pslverr = 1'b0;
    assign o_prdata  = r_rdata;

    always @(*) begin
        r_rdata = 32'd0;
        for (k_rd = 0; k_rd < 16; k_rd = k_rd + 1)
            if (w_index == k_rd[3:0])
                r_rdata = o_words[k_rd*32 +: 32];
    end

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_pclk or negedge i_presetn) begin
        if (!i_presetn)
            o_words <= {512{1'b0}};
        else if (i_pselx[I] && i_penable && i_pwrite) begin
            for (k_wr = 0; k_wr < 16; k_wr = k_wr + 1)
                if (w_index == k_wr[3:0])
                    o_words[k_wr*32 +: 32] <= i_pwdata;
        end
    end

endmodule : ml505_apb_mailbox
`default_nettype wire
