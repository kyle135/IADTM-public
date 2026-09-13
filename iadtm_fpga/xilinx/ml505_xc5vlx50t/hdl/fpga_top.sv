//---------------------------------------------------------------------------------------
// Top-level FPGA module for the ML505 board with XC5VLX50T FPGA
// Minimal I/O heartbeat demo; pins are bound in ml505.ucf (TODO: fill in locations).
//---------------------------------------------------------------------------------------
`default_nettype none
module fpga_top
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_clk,                // board clock input (net bound in ml505.ucf)
    //--------------------------------------//-------------------------------------------
    // Buttons                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [4:0] btn,                  // push-buttons (ML505 has 5)
    //--------------------------------------//-------------------------------------------
    // Switches                             // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0] sw,                   // DIP switches
    //--------------------------------------//-------------------------------------------
    // LEDs                                 // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire [7:0] led                   // LEDs
);

    //-----------------------------------------------------------------------------------
    // Heartbeat counter drives led[7] while led[6:0] mirror switches for a quick I/O check
    //-----------------------------------------------------------------------------------
    reg [25:0] r_heartbeat_cnt = 26'd0;

    always @(posedge i_clk) begin
        r_heartbeat_cnt <= r_heartbeat_cnt + 26'd1;
    end

    assign led[7]   = r_heartbeat_cnt[25];
    assign led[6:0] = sw[6:0] ^ {7{btn[0]}};

endmodule
`default_nettype wire
