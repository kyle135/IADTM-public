

`default_nettype none
module vga_controller
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------
    parameter int H_ACTIVE  = 640,      // Horizontal active pixels
    parameter int H_FP      = 16,       // Horizontal front porch
    parameter int H_SYNC    = 96,       // Horizontal sync pulse width
    parameter int H_BP      = 48,       // Horizontal back porch
    parameter int V_ACTIVE  = 480,      // Vertical active lines
    parameter int V_FP      = 10,       // Vertical front porch
    parameter int V_SYNC    = 2,        // Vertical sync pulse width
    parameter int V_BP      = 33,       // Vertical back porch
    parameter bit H_POL     = 1'b0,     // HSync polarity (0=active-low)
    parameter bit V_POL     = 1'b0      // VSync polarity (0=active-low)
)  (//----------------------------------//-------------------------------------
    // Global Signals                   // Description(s)
    //----------------------------------//-------------------------------------
    input  wire clk,    
    input  wire rstn,
    //----------------------------------//-------------------------------------
    // Control Logic                    //
    //----------------------------------//-------------------------------------
    input  wire [9:0] iRed,
    input  wire [9:0] iGreen,
    input  wire [9:0] iBlue,
    output wire [9:0] oCoord_X,
    output wire [9:0] oCoord_Y,
    //----------------------------------//-------------------------------------
    // External vga Interface           // Description(s)
    //----------------------------------//-------------------------------------
    //	vga Side
    output wire [9:0] oVGA_R,
    output wire [9:0] oVGA_G,
    output wire [9:0] oVGA_B,
    output wire       HSync,            // Tells the monitor to refressh another row of pixes.
    output wire       VSync,            // Tell the monitor to start displaying a new image or frame.
    output wire oVGA_SYNC,
    output wire oVGA_BLANK,
    output wire oVGA_CLOCK
);

    //-----------------------------------------------------------------------------------
    // Internal signals
    //-----------------------------------------------------------------------------------
    wire [10:0] h_count;
    wire [10:0] v_count;
    wire        h_blank;
    wire        v_blank;
    wire        active_video;

    //-----------------------------------------------------------------------------------
    // Sync counter instance
    //-----------------------------------------------------------------------------------
    vga_syn_counters #(
        .H_ACTIVE (H_ACTIVE),
        .H_FP     (H_FP    ),
        .H_SYNC   (H_SYNC  ),
        .H_BP     (H_BP    ),
        .V_ACTIVE (V_ACTIVE),
        .V_FP     (V_FP    ),
        .V_SYNC   (V_SYNC  ),
        .V_BP     (V_BP    ),
        .H_POL    (H_POL   ),
        .V_POL    (V_POL   )
    ) u_vga_syn_counters (
        .clk         (clk        ),
        .rstn        (rstn       ),
        .h_count     (h_count    ),
        .v_count     (v_count    ),
        .h_sync      (HSync      ),
        .v_sync      (VSync      ),
        .h_blank     (h_blank    ),
        .v_blank     (v_blank    ),
        .active_video(active_video)
    );

    //-----------------------------------------------------------------------------------
    // Pixel coordinate outputs (truncated to 10-bit for downstream)
    //-----------------------------------------------------------------------------------
    assign oCoord_X = active_video ? h_count[9:0] : '0;
    assign oCoord_Y = active_video ? v_count[9:0] : '0;

    //-----------------------------------------------------------------------------------
    // Pixel data — pass through when in active region, blank otherwise
    //-----------------------------------------------------------------------------------
    assign oVGA_R = active_video ? iRed   : '0;
    assign oVGA_G = active_video ? iGreen : '0;
    assign oVGA_B = active_video ? iBlue  : '0;

    //-----------------------------------------------------------------------------------
    // Composite SYNC / BLANK / CLOCK (for ADV7123-style DAC)
    //-----------------------------------------------------------------------------------
    assign oVGA_SYNC  = HSync & VSync;  // composite sync
    assign oVGA_BLANK = active_video;   // asserted during active video
    assign oVGA_CLOCK = clk;            // pixel clock pass-through

endmodule : vga_controller