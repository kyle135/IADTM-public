//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Author: Kyle D. Gilsdorf
//  File:        sms_ram_dp.sv
//  Module:      sms_ram_dp
//  Description:
//      Simple synchronous dual-port RAM wrapper used by SMS VDP paths.
//      Backed by repository-wide true_dual_port_memory for consistent
//      vendor memory inference.
//---------------------------------------------------------------------------------------
`default_nettype none
module sms_ram_dp
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int DATA_W = 8,               // Data width in bits
    parameter int ADDR_W = 14,              // Address width in bits
    parameter int DEPTH  = (1 << ADDR_W),   // Number of words in memory
    parameter      MEM_INIT_FILE = ""      // Optional simulation-only memory init file
) (//---------------------------------------//-------------------------------------------
    // Port A                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire               i_clk,        // Clock input
    input  wire               i_we_a,       // Write enable
    input  wire  [ADDR_W-1:0] i_addr_a,     // Address input
    input  wire  [DATA_W-1:0] i_wdata_a,    // Write data input
    output logic [DATA_W-1:0] o_rdata_a,    // Read data output
    //--------------------------------------//-------------------------------------------
    // Port B                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire               i_we_b,       // Write enable
    input  wire  [ADDR_W-1:0] i_addr_b,     // Address input
    input  wire  [DATA_W-1:0] i_wdata_b,    // Write data input
    output logic [DATA_W-1:0] o_rdata_b     // Read data output
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int STRB_W = (DATA_W + 7) / 8;

`ifdef XILINX_ISE
    //-----------------------------------------------------------------------------------
    // Sequential logic (XILINX_ISE)
    //-----------------------------------------------------------------------------------
    // XST 14.7 cannot read true_dual_port_memory (it uses $clog2 and localparams in
    // generate blocks), so the same RAM is inferred here: two ports, one clock,
    // registered reads (read-first).
    logic [DATA_W-1:0] r_mem [0:DEPTH-1];

    always_ff @(posedge i_clk) begin : PORT_A
        if (i_we_a) r_mem[i_addr_a] <= i_wdata_a;
        o_rdata_a <= r_mem[i_addr_a];
    end : PORT_A

    always_ff @(posedge i_clk) begin : PORT_B
        if (i_we_b) r_mem[i_addr_b] <= i_wdata_b;
        o_rdata_b <= r_mem[i_addr_b];
    end : PORT_B
`else
    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    true_dual_port_memory
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .D          ( DATA_W            ), // Data width in bits
        .N          ( DEPTH             ), // Number of words in memory
        .A          ( ADDR_W            ), // Address width in bits
        .REGISTERED ( 1                 ), // Registered output (1) or combinatorial output (0)
        .RESET_RDAT ( 0                 ), // Reset read data to zero (1) or leave as-is (0)
        .MEM_INIT_FILE ( MEM_INIT_FILE  )) // Optional simulation-only init file
    u_sms_ram_dp                           //--------------------------------------------
    (   //---------------------------------//-------------------------------------------
        // Port A                          // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .i_aclk     ( i_clk             ), // [1] Clock input
        .i_arst_n   ( 1'b1              ), // [1] Active-low asynchronous reset
        .i_aadr     ( i_addr_a          ), // [ADDR_W] Address input
        .i_aena     ( 1'b1              ), // [1] Port enable
        .i_awena    ( i_we_a            ), // [1] Write enable
        .i_awstrb   ( {STRB_W{1'b1}}    ), // [STRB_W] Write strobe
        .i_awdat    ( i_wdata_a         ), // [DATA_W] Write data input
        .o_ardat    ( o_rdata_a         ), // [DATA_W] Read data output
        //---------------------------------//--------------------------------------------
        // Port B                          // Size & Descriptions
        //---------------------------------//-------------------------------------------
        .i_bclk     ( i_clk             ), // [1] Clock input
        .i_brst_n   ( 1'b1              ), // [1] Active-low asynchronous reset
        .i_badr     ( i_addr_b          ), // [ADDR_W] Address input
        .i_bena     ( 1'b1              ), // [1] Port enable
        .i_bwena    ( i_we_b            ), // [1] Write enable
        .i_bwstrb   ( {STRB_W{1'b1} }   ), // [STRB_W] Write strobe
        .i_bwdat    ( i_wdata_b         ), // [DATA_W] Write data input
        .o_brdat    ( o_rdata_b         ));// [DATA_W] Read data output
`endif

endmodule : sms_ram_dp
`default_nettype wire
