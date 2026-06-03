
//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        vga_syn_counters.sv
// Module:      vga_syn_counters
// Description: VGA horizontal and vertical sync counter generator.
//              Produces HSync, VSync, and active-video blanking signals.
//              Timing parameters are passed in to support multiple resolutions.
//---------------------------------------------------------------------------------------
`default_nettype none
module vga_syn_counters
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int H_ACTIVE  = 640,      // Horizontal active pixels
    parameter int H_FP      = 16,       // Horizontal front porch
    parameter int H_SYNC    = 96,       // Horizontal sync pulse width
    parameter int H_BP      = 48,       // Horizontal back porch
    parameter int V_ACTIVE  = 480,      // Vertical active lines
    parameter int V_FP      = 10,       // Vertical front porch
    parameter int V_SYNC    = 2,        // Vertical sync pulse width
    parameter int V_BP      = 33,       // Vertical back porch
    parameter bit H_POL     = 1'b0,     // HSync polarity: 0=active-low, 1=active-high
    parameter bit V_POL     = 1'b0      // VSync polarity: 0=active-low, 1=active-high
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        clk,             // Pixel clock
    input  wire        rstn,            // Reset (active-low)
    //----------------------------------//-----------------------------------------------
    // Outputs                          // Descriptions
    //----------------------------------//-----------------------------------------------
    output reg  [10:0] h_count,         // Horizontal pixel counter
    output reg  [10:0] v_count,         // Vertical line counter
    output wire        h_sync,          // Horizontal sync
    output wire        v_sync,          // Vertical sync
    output wire        h_blank,         // Horizontal blanking (outside active area)
    output wire        v_blank,         // Vertical blanking (outside active area)
    output wire        active_video     // High when pixel is in active display area
);

    //-----------------------------------------------------------------------------------
    // Derived line/frame totals
    //-----------------------------------------------------------------------------------
    localparam int H_TOTAL = H_ACTIVE + H_FP + H_SYNC + H_BP;  // pixels per line
    localparam int V_TOTAL = V_ACTIVE + V_FP + V_SYNC + V_BP;  // lines per frame

    // Region boundaries (counters start at 0)
    localparam int H_SYNC_START  = H_ACTIVE + H_FP;
    localparam int H_SYNC_END    = H_SYNC_START + H_SYNC;
    localparam int V_SYNC_START  = V_ACTIVE + V_FP;
    localparam int V_SYNC_END    = V_SYNC_START + V_SYNC;

    // Hold counters for one clock after reset deassertion so the first visible
    // cycle is deterministic at (h_count,v_count)=(0,0).
    reg startup_hold;

    always_ff @(posedge clk, negedge rstn) begin : STARTUP_HOLD_BLOCK
        if (!rstn) startup_hold <= 1'b1;
        else       startup_hold <= 1'b0;
    end : STARTUP_HOLD_BLOCK

    //-----------------------------------------------------------------------------------
    // Horizontal counter
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk, negedge rstn) begin : H_COUNT_BLOCK
        if      (!rstn                      ) h_count <= '0;
        else if (startup_hold               ) h_count <= '0;
        else if (h_count == H_TOTAL - 1     ) h_count <= '0;
        else                                  h_count <= h_count + 1'b1;
    end : H_COUNT_BLOCK

    //-----------------------------------------------------------------------------------
    // Vertical counter (increments once per complete horizontal line)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk, negedge rstn) begin : V_COUNT_BLOCK
        if (!rstn) begin
            v_count <= '0;
        end else if (startup_hold) begin
            v_count <= '0;
        end else if (h_count == H_TOTAL - 1) begin
            if (v_count == V_TOTAL - 1) v_count <= '0;
            else                        v_count <= v_count + 1'b1;
        end
    end : V_COUNT_BLOCK

    //-----------------------------------------------------------------------------------
    // Sync and blank outputs
    //-----------------------------------------------------------------------------------
    wire h_sync_raw = (h_count >= H_SYNC_START) && (h_count < H_SYNC_END);
    wire v_sync_raw = (v_count >= V_SYNC_START) && (v_count < V_SYNC_END);

    assign h_sync       = H_POL ? h_sync_raw : ~h_sync_raw;
    assign v_sync       = V_POL ? v_sync_raw : ~v_sync_raw;
    assign h_blank      = (h_count >= H_ACTIVE);
    assign v_blank      = (v_count >= V_ACTIVE);
    assign active_video = ~h_blank & ~v_blank;

endmodule : vga_syn_counters
`default_nettype wire
