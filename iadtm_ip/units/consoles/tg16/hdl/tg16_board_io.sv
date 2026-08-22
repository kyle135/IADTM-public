//---------------------------------------------------------------------------------------
// File Name: tg16_board_io.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   TurboGrafx-16 FPGA
// Description: Board I/O Module
// 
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
    input  wire        i_active_video,      // Active Video Signal
    input  wire [3:0]  i_keys_n,            // Board Keys (Active Low)
    input  wire [7:0]  i_gpio,              // GPIO Bus
    output wire [3:0]  o_controller_data_n, // Controller Port Data (Active Low)
    output wire        o_hsync_stb,         // HSync Strobe (Active High)
    output wire        o_vblank_stb,        // VBlank Strobe (Active High)
    output logic [8:0] o_pixel              // Pixel Index Bus
);

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    logic [9:0] r_scroll;
    logic r_vblank_q;
    wire [9:0] scene_x;
    wire [9:0] scene_y;

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    assign o_hsync_stb = (i_h_count == 11'd0);
    assign o_vblank_stb = (i_h_count == 11'd0) && (i_v_count == 11'd480);
    assign scene_x = i_h_count[10:1] + r_scroll;
    assign scene_y = i_v_count[10:1];

    always_comb begin
        if ((scene_x >= 10'd120) && (scene_x < 10'd160) &&
            (scene_y >= 10'd80) && (scene_y < 10'd120))
            o_pixel = 9'h1B3;
        else if (scene_x[5] ^ scene_y[5])
            o_pixel = 9'h0A2;
        else
            o_pixel = 9'h035;
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_scroll <= 10'd0;
            r_vblank_q <= 1'b0;
        end
        else begin
            r_vblank_q <= o_vblank_stb;
            if (o_vblank_stb && !r_vblank_q)
                r_scroll <= r_scroll + 1'b1;
        end
    end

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
