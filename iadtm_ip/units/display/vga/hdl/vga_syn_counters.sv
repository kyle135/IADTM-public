
//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        vga_syn_counters.sv
//  Module:      vga_syn_counters
//  Description:
//      VGA horizontal and vertical sync counter generator. Produces HSync, VSync, and
//      active-video blanking signals. Timing parameters are passed in to support
//      multiple resolutions.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_syn_counters
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int H_ACTIVE = 640,               // Horizontal active pixels
    parameter int H_FP = 16,                    // Horizontal front porch
    parameter int H_SYNC = 96,                  // Horizontal sync pulse width
    parameter int H_BP = 48,                    // Horizontal back porch
    parameter int V_ACTIVE = 480,               // Vertical active lines
    parameter int V_FP = 10,                    // Vertical front porch
    parameter int V_SYNC = 2,                   // Vertical sync pulse width
    parameter int V_BP = 33,                    // Vertical back porch
    parameter bit H_POL = 1'b0,                 // HSync polarity (0=active-low)
    parameter bit V_POL = 1'b0                  // VSync polarity (0=active-low)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire              i_clk,             // Pixel clock
    input  wire              i_rst_n,            // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [10:0]       o_h_count,         // Horizontal pixel counter
    output wire [10:0]       o_v_count,         // Vertical line counter
    output wire              o_h_sync,          // Horizontal sync
    output wire              o_v_sync,          // Vertical sync
    output wire              o_h_blank,         // Horizontal blanking
    output wire              o_v_blank,         // Vertical blanking
    output wire              o_active_video     // Active display area indicator
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP;  // Pixels per line
    localparam int V_TOTAL = V_ACTIVE + V_FP + V_SYNC + V_BP;  // Lines per frame
    localparam int H_SYNC_START = H_ACTIVE + H_FP;              // Sync start (counters at 0)
    localparam int H_SYNC_END = H_SYNC_START + H_SYNC;          // Sync end
    localparam int V_SYNC_START = V_ACTIVE + V_FP;              // Sync start (counters at 0)
    localparam int V_SYNC_END = V_SYNC_START + V_SYNC;          // Sync end

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [10:0] r_h_count;
    logic [10:0] r_v_count;
    logic        r_startup_hold;
    logic        w_h_sync_raw;
    logic        w_v_sync_raw;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : STARTUP_HOLD
        if (!i_rst_n) r_startup_hold <= 1'b1;
        else         r_startup_hold <= 1'b0;
    end : STARTUP_HOLD

    always_ff @(posedge i_clk, negedge i_rst_n) begin : H_COUNT
        if (!i_rst_n) begin
            r_h_count <= '0;
        end
        else if (r_startup_hold) begin
            r_h_count <= '0;
        end
        else if (r_h_count == 11'(H_TOTAL - 1)) begin
            r_h_count <= '0;
        end
        else begin
            r_h_count <= r_h_count + 1'b1;
        end
    end : H_COUNT

    always_ff @(posedge i_clk, negedge i_rst_n) begin : V_COUNT
        if (!i_rst_n) begin
            r_v_count <= '0;
        end
        else if (r_startup_hold) begin
            r_v_count <= '0;
        end
        else if (r_h_count == 11'(H_TOTAL - 1)) begin
            if (r_v_count == 11'(V_TOTAL - 1)) begin
                r_v_count <= '0;
            end
            else begin
                r_v_count <= r_v_count + 1'b1;
            end
        end
    end : V_COUNT

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_h_sync_raw = (r_h_count >= 11'(H_SYNC_START)) && (r_h_count < 11'(H_SYNC_END));
    assign w_v_sync_raw = (r_v_count >= 11'(V_SYNC_START)) && (r_v_count < 11'(V_SYNC_END));

    assign o_h_sync = H_POL ? w_h_sync_raw : ~w_h_sync_raw;
    assign o_v_sync = V_POL ? w_v_sync_raw : ~w_v_sync_raw;
    assign o_h_blank = (r_h_count >= 11'(H_ACTIVE));
    assign o_v_blank = (r_v_count >= 11'(V_ACTIVE));
    assign o_active_video = ~o_h_blank & ~o_v_blank;

    assign o_h_count = r_h_count;
    assign o_v_count = r_v_count;

endmodule : vga_syn_counters
`default_nettype wire
