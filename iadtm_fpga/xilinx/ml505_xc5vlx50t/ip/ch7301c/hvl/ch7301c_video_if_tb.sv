//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ch7301c_video_if_tb.sv
// Module:      ch7301c_video_if_tb
// Description: Direct (non-UVM) self-checking testbench for the GENERIC
//              path of ch7301c_video_if. For several RGB666 test vectors,
//              checks that dvi_data during the clk_pixel-high half equals
//              the documented "a" (rising) bit assembly and during the
//              clk_pixel-low half equals the "b" (falling) bit assembly -
//              i.e. that the DDR bus carries the exact bit packing
//              documented in the module header, reconstructed here
//              independently from red_i/green_i/blue_i rather than by
//              reading back the DUT's own internal signals.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module ch7301c_video_if_tb;

    reg        clk_pixel = 1'b0;
    reg        rst_n;
    reg  [5:0] red_i, green_i, blue_i;
    reg        hsync_i = 1'b1, vsync_i = 1'b1, de_i = 1'b1;
    wire       dvi_clk_p, dvi_clk_n;
    wire [11:0] dvi_data;
    wire        dvi_hsync, dvi_vsync, dvi_de;

    always #10 clk_pixel = ~clk_pixel;

    ch7301c_video_if #( .TECHNOLOGY ( "GENERIC" ) ) u_dut (
        .clk_pixel ( clk_pixel ), .rst_n ( rst_n ),
        .red_i ( red_i ), .green_i ( green_i ), .blue_i ( blue_i ),
        .hsync_i ( hsync_i ), .vsync_i ( vsync_i ), .de_i ( de_i ),
        .dvi_clk_p ( dvi_clk_p ), .dvi_clk_n ( dvi_clk_n ),
        .dvi_data ( dvi_data ),
        .dvi_hsync ( dvi_hsync ), .dvi_vsync ( dvi_vsync ), .dvi_de ( dvi_de )
    );

    function automatic [11:0] expect_a;
        input [5:0] r, g, b;
        begin
            expect_a = {r[5], r[4], r[3], r[2], r[1], r[0], 1'b0, 1'b0, g[5], g[4], g[3], g[2]};
        end
    endfunction

    function automatic [11:0] expect_b;
        input [5:0] r, g, b;
        begin
            expect_b = {g[1], g[0], 1'b0, 1'b0, b[5], b[4], b[3], b[2], b[1], b[0], 1'b0, 1'b0};
        end
    endfunction

    integer errors = 0;
    integer trial;
    reg [5:0] r, g, b;
    integer seed = 32'hBADC0DE;

    initial begin
        #1 rst_n = 1'b0;
        red_i = 0; green_i = 0; blue_i = 0;
        repeat (3) @(posedge clk_pixel);
        #1 rst_n = 1'b1;

        for (trial = 0; trial < 200; trial = trial + 1) begin
            r = $random(seed);
            g = $random(seed);
            b = $random(seed);
            red_i = r; green_i = g; blue_i = b;

            @(posedge clk_pixel); // DUT captures on this edge (GENERIC path)
            #1;
            if (dvi_data !== expect_a(r, g, b)) begin
                errors = errors + 1;
                if (errors < 10)
                    $display("MISMATCH (rising half) trial=%0d r=%02h g=%02h b=%02h got=%03h exp=%03h",
                              trial, r, g, b, dvi_data, expect_a(r, g, b));
            end
            if (dvi_clk_p !== 1'b1) begin
                errors = errors + 1;
                $display("dvi_clk_p should be 1 while clk_pixel is high, trial=%0d", trial);
            end

            @(negedge clk_pixel);
            #1;
            if (dvi_data !== expect_b(r, g, b)) begin
                errors = errors + 1;
                if (errors < 10)
                    $display("MISMATCH (falling half) trial=%0d r=%02h g=%02h b=%02h got=%03h exp=%03h",
                              trial, r, g, b, dvi_data, expect_b(r, g, b));
            end
            if (dvi_clk_p !== 1'b0) begin
                errors = errors + 1;
                $display("dvi_clk_p should be 0 while clk_pixel is low, trial=%0d", trial);
            end
        end

        if (errors == 0)
            $display("[ch7301c_video_if_tb] SIMULATION PASS - %0d trials, DDR bit packing bit-exact", trial);
        else
            $display("[ch7301c_video_if_tb] SIMULATION FAIL - %0d error(s)", errors);
        $finish;
    end

endmodule : ch7301c_video_if_tb
