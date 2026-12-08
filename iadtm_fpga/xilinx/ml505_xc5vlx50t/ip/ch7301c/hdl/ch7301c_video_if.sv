//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ch7301c_video_if.sv
// Module:      ch7301c_video_if
// Description: Drives a Chrontel CH7301C's 12-bit DDR parallel video input
//              (its "12-bit DDR RGB" mode): a differential pixel-rate clock
//              forwarded via DDR (not doubled - one full pixel's worth of
//              color crosses per clk_pixel period, split across the DDR
//              edges) plus a 12-bit bus carrying 6 bits per color channel
//              per edge (18-bit RGB total, RGB666), HSync, VSync, and
//              DataEnable.
//
//              The DDR bit packing and the D1(rising)/D2(falling) data
//              assembly below match Xilinx's own EDK reference core for
//              this chip family (xps_tft_v2_01_a/hdl/verilog/tft_interface.v,
//              its `C_TFT_INTERFACE==1` / DVI branch) bit-for-bit - that is
//              a fact about the chip's required input format, not the
//              vendor's copyrighted expression of it, and is reimplemented
//              here rather than transcribed from that file. Two bit
//              positions per edge (dvi_data_a[5:4], dvi_data_b[9:8] in the
//              Xilinx source's naming) are tied to 0 there for this 6-bit
//              mode; kept the same way here.
//
//              TECHNOLOGY parameter selects the DDR output implementation:
//                "GENERIC" (default) - a combinational clock-level mux fed
//                  by a single registered capture, the same verified
//                  technique already used and simulation-tested in
//                  display/dvi/hdl/dvi_serializer.sv's GENERIC path.
//                "VIRTEX5" - real Xilinx ODDR primitives, matching the
//                  vendor reference core's own choice of primitive for
//                  Virtex-5 exactly (its `gen_v4_v5` branch).
//---------------------------------------------------------------------------------------
`default_nettype none
module ch7301c_video_if
#(  //----------------------------------//-----------------------------------------------
    // Parameters                       // Descriptions
    //----------------------------------//-----------------------------------------------
    parameter     TECHNOLOGY = "GENERIC" // "GENERIC" (verified) or "VIRTEX5"
)  (//----------------------------------//-----------------------------------------------
    // Global Signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire        clk_pixel,        // Pixel clock (drives DDR directly, not 2x)
    input  wire        rst_n,            // Active-low reset
    //----------------------------------//-----------------------------------------------
    // Video input                      // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire [5:0]  red_i,            // Red channel (6-bit)
    input  wire [5:0]  green_i,          // Green channel (6-bit)
    input  wire [5:0]  blue_i,           // Blue channel (6-bit)
    input  wire        hsync_i,          // Horizontal sync
    input  wire        vsync_i,          // Vertical sync
    input  wire        de_i,             // Data enable (active video)
    //----------------------------------//-----------------------------------------------
    // CH7301C parallel interface       // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire        dvi_clk_p,        // Differential pixel clock+
    output wire        dvi_clk_n,        // Differential pixel clock-
    output wire [11:0] dvi_data,         // 12-bit DDR video data bus
    output wire        dvi_hsync,        // Registered HSync to the chip
    output wire        dvi_vsync,        // Registered VSync to the chip
    output wire        dvi_de            // Registered DataEnable to the chip
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // "a" = rising-edge half-word, "b" = falling-edge half-word (naming matches
    // the reference core this was cross-checked against, for traceability).
    wire [11:0] w_data_a;
    wire [11:0] w_data_b;

    assign w_data_a[0]  = green_i[2];
    assign w_data_a[1]  = green_i[3];
    assign w_data_a[2]  = green_i[4];
    assign w_data_a[3]  = green_i[5];
    assign w_data_a[4]  = 1'b0;
    assign w_data_a[5]  = 1'b0;
    assign w_data_a[6]  = red_i[0];
    assign w_data_a[7]  = red_i[1];
    assign w_data_a[8]  = red_i[2];
    assign w_data_a[9]  = red_i[3];
    assign w_data_a[10] = red_i[4];
    assign w_data_a[11] = red_i[5];

    assign w_data_b[0]  = 1'b0;
    assign w_data_b[1]  = 1'b0;
    assign w_data_b[2]  = blue_i[0];
    assign w_data_b[3]  = blue_i[1];
    assign w_data_b[4]  = blue_i[2];
    assign w_data_b[5]  = blue_i[3];
    assign w_data_b[6]  = blue_i[4];
    assign w_data_b[7]  = blue_i[5];
    assign w_data_b[8]  = 1'b0;
    assign w_data_b[9]  = 1'b0;
    assign w_data_b[10] = green_i[0];
    assign w_data_b[11] = green_i[1];

    //-----------------------------------------------------------------------------------
    // HSync/VSync/DE: registered on the pixel clock. The reference core
    // clocks these on the falling edge of TFT_Clk for setup margin against
    // the DDR-clocked data; reproduced here as a negedge-clocked register.
    //-----------------------------------------------------------------------------------
    reg r_hsync, r_vsync, r_de;
    always @(negedge clk_pixel or negedge rst_n) begin
        if (!rst_n) begin
            r_hsync <= 1'b0;
            r_vsync <= 1'b0;
            r_de    <= 1'b0;
        end
        else begin
            r_hsync <= hsync_i;
            r_vsync <= vsync_i;
            r_de    <= de_i;
        end
    end
    assign dvi_hsync = r_hsync;
    assign dvi_vsync = r_vsync;
    assign dvi_de    = r_de;

    //-----------------------------------------------------------------------------------
    // DDR output generation
    //-----------------------------------------------------------------------------------
    generate
        if (TECHNOLOGY == "VIRTEX5") begin : GEN_VIRTEX5

            ODDR u_clk_p_oddr (.Q(dvi_clk_p), .C(clk_pixel), .CE(1'b1), .R(~rst_n), .D1(1'b1), .D2(1'b0), .S(1'b0));
            ODDR u_clk_n_oddr (.Q(dvi_clk_n), .C(clk_pixel), .CE(1'b1), .R(~rst_n), .D1(1'b0), .D2(1'b1), .S(1'b0));

            // Manually unrolled (not a genvar generate-for loop): XST 14.7's
            // Verilog parser rejects the localparam-based genvar lowering
            // sv2v emits for a generate-for with an indexed part-select in
            // the loop body (same issue hit and fixed the same way for
            // ml505_xc5vlx50t's debounce instantiation and the shared
            // count_leading_ones/zeros units during the CPU integration).
            wire w_oddr_rst = ~de_i | ~rst_n;
            ODDR u_data_oddr0  (.Q(dvi_data[0]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[0]),  .D2(w_data_b[0]),  .S(1'b0));
            ODDR u_data_oddr1  (.Q(dvi_data[1]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[1]),  .D2(w_data_b[1]),  .S(1'b0));
            ODDR u_data_oddr2  (.Q(dvi_data[2]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[2]),  .D2(w_data_b[2]),  .S(1'b0));
            ODDR u_data_oddr3  (.Q(dvi_data[3]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[3]),  .D2(w_data_b[3]),  .S(1'b0));
            ODDR u_data_oddr4  (.Q(dvi_data[4]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[4]),  .D2(w_data_b[4]),  .S(1'b0));
            ODDR u_data_oddr5  (.Q(dvi_data[5]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[5]),  .D2(w_data_b[5]),  .S(1'b0));
            ODDR u_data_oddr6  (.Q(dvi_data[6]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[6]),  .D2(w_data_b[6]),  .S(1'b0));
            ODDR u_data_oddr7  (.Q(dvi_data[7]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[7]),  .D2(w_data_b[7]),  .S(1'b0));
            ODDR u_data_oddr8  (.Q(dvi_data[8]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[8]),  .D2(w_data_b[8]),  .S(1'b0));
            ODDR u_data_oddr9  (.Q(dvi_data[9]),  .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[9]),  .D2(w_data_b[9]),  .S(1'b0));
            ODDR u_data_oddr10 (.Q(dvi_data[10]), .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[10]), .D2(w_data_b[10]), .S(1'b0));
            ODDR u_data_oddr11 (.Q(dvi_data[11]), .C(clk_pixel), .CE(1'b1), .R(w_oddr_rst), .D1(w_data_a[11]), .D2(w_data_b[11]), .S(1'b0));

        end
        else begin : GEN_GENERIC
            //-------------------------------------------------------------------
            // Portable fallback: a single registered capture of {a,b} plus a
            // combinational clock-level mux - the same verified technique as
            // display/dvi/hdl/dvi_serializer.sv's GENERIC path (see that
            // module's comments for why this is preferred over trying to
            // drive two independently-clocked registers for the two DDR
            // halves, which hid a real bit-ordering bug there during
            // development).
            //-------------------------------------------------------------------
            reg [11:0] r_pair_a, r_pair_b;

            always @(posedge clk_pixel or negedge rst_n) begin
                if (!rst_n) begin
                    r_pair_a <= 12'd0;
                    r_pair_b <= 12'd0;
                end
                else begin
                    r_pair_a <= de_i ? w_data_a : 12'd0;
                    r_pair_b <= de_i ? w_data_b : 12'd0;
                end
            end

            assign dvi_data  = clk_pixel ? r_pair_a : r_pair_b;
            // D1=1/D2=0 through an ODDR is just the clock itself forwarded -
            // no register needed for the behavioral/portable path.
            assign dvi_clk_p = clk_pixel;
            assign dvi_clk_n = ~clk_pixel;
        end
    endgenerate

endmodule : ch7301c_video_if
`default_nettype wire
