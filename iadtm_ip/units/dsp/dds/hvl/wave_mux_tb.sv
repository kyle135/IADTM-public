// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module wave_mux_tb;
    localparam int SAMPLES = 16;

    logic clk = 1'b0;
    logic rst = 1'b1;
    logic arm = 1'b0;
    logic axis_s_sop = 1'b0;
    logic axis_s_valid = 1'b1;
    logic [2:0] axis_s_curr = 3'b100;
    logic [2:0] axis_s_next = 3'b100;
    logic [11:0] phase [SAMPLES-1:0];
    logic axis_fc_ready = 1'b1;
    wire axis_s_ready;
    wire axis_fc_valid;
    wire axis_fc_sop;
    wire [255:0] axis_fc_data;
    integer checks = 0;

    always #1.333 clk = ~clk;

    wave_mux dut (
        .axis_fc_clk(clk),
        .axis_fc_rst(rst),
        .arm(arm),
        .axis_fc_s_sop(axis_s_sop),
        .axis_fc_s_ready(axis_s_ready),
        .axis_fc_s_valid(axis_s_valid),
        .axis_fc_s_next(axis_s_next),
        .axis_fc_s_curr(axis_s_curr),
        .axis_fc_phase(phase),
        .axis_fc_ready(axis_fc_ready),
        .axis_fc_valid(axis_fc_valid),
        .axis_fc_sop(axis_fc_sop),
        .axis_fc_data(axis_fc_data)
    );

    task automatic check_wave(input logic [2:0] symbol,
                              input logic [15:0] expected,
                              input string name);
        axis_s_curr = symbol;
        axis_s_next = symbol;
        repeat (12) begin
            @(posedge clk);
            #0.1;
        end
        if (!axis_fc_valid)
            $fatal(1, "FAIL [%0s]: output valid never asserted", name);
        for (int lane = 0; lane < SAMPLES; lane++) begin
            if (axis_fc_data[lane*16 +: 16] !== expected)
                $fatal(1, "FAIL [%0s] lane %0d: got %04h expected %04h",
                       name, lane, axis_fc_data[lane*16 +: 16], expected);
        end
        checks++;
        $display("[PASS] %s: all %0d lanes = %04h", name, SAMPLES, expected);
    endtask

    initial begin
        foreach (phase[lane]) phase[lane] = 12'd1;
        repeat (4) @(posedge clk);
        rst = 1'b0;
        arm = 1'b1;
        repeat (12) @(posedge clk);

        check_wave(3'b100, 16'h0032, "positive sine");
        check_wave(3'b101, 16'hFFCE, "negative sine");
        check_wave(3'b110, 16'h7FFF, "positive cosine");
        check_wave(3'b111, 16'h8001, "negative cosine");
        check_wave(3'b011, 16'h5AA5, "sine plus cosine");

        $display("=== SUMMARY: %0d PASS, 0 FAIL ===", checks);
        $finish;
    end

    initial begin
        #1000;
        $fatal(1, "wave_mux_tb timeout");
    end
endmodule

`default_nettype wire