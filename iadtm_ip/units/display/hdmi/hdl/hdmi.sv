//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        hdmi.sv
// Module:      hdmi
// Description: HDMI transmitter — TMDS encoder + 10:1 serialiser stub.
//              The TMDS encoding logic is implemented behaviorally (suitable
//              for simulation and technology-independent synthesis).
//              The 10:1 serialiser is a technology stub — replace with
//              vendor OSERDESE2 / ALTLVDS_TX primitives for real hardware.
//
//              Supports: 640x480@60 Hz, 1280x720@60 Hz (parameterizable).
//
// References:  DVI 1.0 specification, section 3.3 — TMDS encoding algorithm
//---------------------------------------------------------------------------------------
`default_nettype none
module hdmi
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter int H_ACTIVE = 640,       // Horizontal active pixels
    parameter int H_FP     = 16,        // Horizontal front porch
    parameter int H_SYNC   = 96,        // Horizontal sync pulse width (active-low)
    parameter int H_BP     = 48,        // Horizontal back porch
    parameter int V_ACTIVE = 480,       // Vertical active lines
    parameter int V_FP     = 10,        // Vertical front porch
    parameter int V_SYNC   = 2,         // Vertical sync pulse width (active-low)
    parameter int V_BP     = 33         // Vertical back porch
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        clk_pixel,       // Pixel clock (e.g. 25.175 MHz for 640x480)
    input  wire        clk_5x,          // 5x pixel clock for TMDS serialisation
    input  wire        rst_n,            // Reset (active-low)
    //----------------------------------//-----------------------------------------------
    // Pixel input                      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [7:0]  red_i,           // Red channel (8-bit)
    input  wire [7:0]  green_i,         // Green channel (8-bit)
    input  wire [7:0]  blue_i,          // Blue channel (8-bit)
    //----------------------------------//-----------------------------------------------
    // HDMI TMDS differential output    // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        tmds_clk_p,      // TMDS clock+ (pixel clock encoded)
    output wire        tmds_clk_n,      // TMDS clock-
    output wire [2:0]  tmds_data_p,     // TMDS data+  [2]=R [1]=G [0]=B
    output wire [2:0]  tmds_data_n      // TMDS data-
);

    //-----------------------------------------------------------------------------------
    // Sync counter
    //-----------------------------------------------------------------------------------
    wire [10:0] h_count, v_count;
    wire        h_sync, v_sync, h_blank, v_blank, active_video;

    vga_syn_counters #(
        .H_ACTIVE(H_ACTIVE), .H_FP(H_FP), .H_SYNC(H_SYNC), .H_BP(H_BP),
        .V_ACTIVE(V_ACTIVE), .V_FP(V_FP), .V_SYNC(V_SYNC), .V_BP(V_BP),
        .H_POL(1'b0), .V_POL(1'b0)
    ) u_counters (
        .clk(clk_pixel), .rst_n(rst_n),
        .h_count(h_count), .v_count(v_count),
        .h_sync(h_sync),   .v_sync(v_sync),
        .h_blank(h_blank), .v_blank(v_blank),
        .active_video(active_video)
    );

    //-----------------------------------------------------------------------------------
    // TMDS encode function (DVI 1.0 s3.3)
    //   in  : 8-bit pixel data
    //   c0,c1: control bits (used during blanking)
    //   de   : data enable (= active_video)
    //   out : 10-bit TMDS word
    //-----------------------------------------------------------------------------------
    function automatic [9:0] tmds_encode;
        input [7:0] data_in;
        input       c0, c1, de;
        // Persistent DC bias tracking is not supported in a pure function;
        // this returns only the XOR-encoded token without bias correction
        // (sufficient for simulation connectivity checks).
        reg [8:0] q_m;
        reg [9:0] q_out;
        integer ones_data;
        integer i;
        begin
            if (!de) begin
                // Control period: send one of four control tokens
                case ({c1, c0})
                    2'b00: q_out = 10'b1101010100;
                    2'b01: q_out = 10'b0010101011;
                    2'b10: q_out = 10'b0101010100;
                    2'b11: q_out = 10'b1010101011;
                endcase
            end else begin
                // Data period — XOR encode
                ones_data = 0;
                for (i = 0; i < 8; i = i + 1)
                    ones_data = ones_data + data_in[i];
                q_m[0] = data_in[0];
                if (ones_data > 4 || (ones_data == 4 && !data_in[0])) begin
                    for (i = 1; i < 8; i = i + 1)
                        q_m[i] = ~(q_m[i-1] ^ data_in[i]);
                    q_m[8] = 1'b0;
                end else begin
                    for (i = 1; i < 8; i = i + 1)
                        q_m[i] = q_m[i-1] ^ data_in[i];
                    q_m[8] = 1'b1;
                end
                // No DC bias correction in this stub
                q_out = {~q_m[8], q_m[8], q_m[7:0]};
            end
            tmds_encode = q_out;
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Encode all three channels
    //-----------------------------------------------------------------------------------
    wire [9:0] tmds_red, tmds_green, tmds_blue;

    assign tmds_red   = tmds_encode(active_video ? red_i   : 8'h0, v_sync, h_sync, active_video);
    assign tmds_green = tmds_encode(active_video ? green_i : 8'h0, v_sync, h_sync, active_video);
    assign tmds_blue  = tmds_encode(active_video ? blue_i  : 8'h0, v_sync, h_sync, active_video);

    //-----------------------------------------------------------------------------------
    // 10:1 Serialiser — STUB (replace with OSERDESE2 / ALTLVDS_TX for synthesis)
    //-----------------------------------------------------------------------------------
    // In simulation, drive parallel data directly as pseudo-serial.
    // Bit 0 of the TMDS word drives p; complement drives n.
    assign tmds_clk_p  =  clk_pixel;
    assign tmds_clk_n  = ~clk_pixel;
    assign tmds_data_p = {tmds_red[0], tmds_green[0], tmds_blue[0]};
    assign tmds_data_n = ~tmds_data_p;

endmodule : hdmi
`default_nettype wire
