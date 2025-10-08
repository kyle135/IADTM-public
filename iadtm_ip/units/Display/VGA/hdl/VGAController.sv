

`default_nettype none
module VGAController
#(  //----------------------------------//-------------------------------------
    // Parameter(s)                     // Description(s)
    //----------------------------------//-------------------------------------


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
    // External VGA Interface           // Description(s)
    //----------------------------------//-------------------------------------
    //	VGA Side
    output wire [9:0] oVGA_R,
    output wire [9:0] oVGA_G,
    output wire [9:0] oVGA_B,
    output wire       HSync,            // Tells the monitor to refressh another row of pixes.
    output wire       VSync,            // Tell the monitor to start displaying a new image or frame.
    output wire oVGA_SYNC,
    output wire oVGA_BLANK,
    output wire oVGA_CLOCK
);




endmodule : VGAController