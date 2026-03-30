

`default_nettype none
module display_port
#(  //------------------------------------------//-----------------------------
    // Parameter                                // Descriptions
    //------------------------------------------//-----------------------------


)  (//------------------------------------------//-----------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//-----------------------------
    input  wire clk,                            // Clock
    input  wire rstn,                           // Reset (active low)
    //------------------------------------------//-----------------------------
    // display_port Interface                    // Descriptions
    //------------------------------------------//-----------------------------
    output wire link_lane_0_p,                  // Link Lane 0 Positive
    output wire link_lane_0_n,                  // Link Lane 0 Negative
    output wire link_lane_1_p,                  // Link Lane 1 Positive
    output wire link_lane_1_n,                  // Link Lane 1 Negative
    output wire link_lane_2_p,                  // Link Lane 2 Positive
    output wire link_lane_2_n,                  // Link Lane 2 Negative
    output wire link_lane_3_p,                  // Link Lane 3 Positive
    output wire link_lane_3_n,                  // Link Lane 3 Negative
    inout  wire aux_ch_p,                       // Auxiliary Channel
    inout  wire aux_ch_n,                       // Auxiliary Channel
    input  wire hpd,                            // Hot Plug Detect
    output wire cad,                            // Cable Adapter Detected
    output wire cec                             // Consumer Electronics Control
);


    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Local Net Declarations
    //-----------------------------------------------------------------------------------


endmodule : display_port
`default_nettype wire
