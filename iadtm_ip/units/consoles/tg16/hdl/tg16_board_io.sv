//---------------------------------------------------------------------------------------
// File Name: tg16_board_io.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Board I/O Module
//
// Controller protocol and VDC-facing raster/vblank strobes. Pixel data now
// comes from tg16_raster_engine + tg16_line_buffer instead of this module's
// former diagnostic counter-pattern generator.
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_board_io
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        i_clk,               // Clock
    input  wire        i_rst_n,              // Asynchronous Reset (Active Low)
    //--------------------------------------//-------------------------------------------
    // Board I/O Signals                    // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [10:0] i_h_count,           // Horizontal Pixel Count
    input  wire [10:0] i_v_count,           // Vertical Pixel Count
    input  wire [3:0]  i_keys_n,            // Board Keys (Active Low)
    input  wire [7:0]  i_gpio,              // GPIO Bus
    output wire [3:0]  o_controller_data_n, // Controller Port Data (Active Low)
    output wire        o_hsync_stb,         // HSync Strobe (Active High)
    output wire        o_vblank_stb         // VBlank Strobe (Active High)
);

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign o_hsync_stb = (i_h_count == 11'd0);
    assign o_vblank_stb = (i_h_count == 11'd0) && (i_v_count == 11'd480);

    //-----------------------------------------------------------------------------------
    // Module Instantiations
    //-----------------------------------------------------------------------------------
    tg16_controller_port u_controller (
        .i_clk(i_clk),
        .i_rst_n(i_rst_n),
        .i_sel(i_gpio[0]),
        .i_clr(i_gpio[1]),
        .i_mode(2'd0),
        .i_pad1_buttons({4'b0000, ~i_keys_n}),
        .i_pad1_six_buttons(12'd0),
        .i_tap1_buttons(8'd0),
        .i_tap2_buttons(8'd0),
        .i_tap3_buttons(8'd0),
        .i_tap4_buttons(8'd0),
        .i_tap5_buttons(8'd0),
        .o_data_n(o_controller_data_n)
    );

endmodule : tg16_board_io
`default_nettype wire
