// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module dds_smoke_tb;
    logic sym_clk = 1'b0;
    logic fc_clk = 1'b0;
    logic sym_rst = 1'b1;
    logic fc_rst = 1'b1;
    logic arm = 1'b0;
    logic tone_enable = 1'b0;
    logic [1:0] tone_select = 2'b00;
    logic tone_load = 1'b0;
    wire sym_i_ready;
    wire sym_q_ready;
    wire fc_valid;
    wire fc_sop;
    wire [255:0] fc_data;
    bit saw_valid = 1'b0;
    bit saw_nonzero = 1'b0;

    always #2.5 sym_clk = ~sym_clk;
    always #1.333 fc_clk = ~fc_clk;

    non_commensurate_sample_mapper dut (
        .axis_sym_clk(sym_clk),
        .axis_sym_rst(sym_rst),
        .arm(arm),
        .tone_enable(tone_enable),
        .tone_select(tone_select),
        .tone_load(tone_load),
        .axis_sym_i_ena(1'b0),
        .axis_sym_i_ready(sym_i_ready),
        .axis_sym_i_valid(1'b0),
        .axis_sym_i_sop(1'b0),
        .axis_sym_i_data(1'b0),
        .axis_sym_q_ena(1'b0),
        .axis_sym_q_ready(sym_q_ready),
        .axis_sym_q_valid(1'b0),
        .axis_sym_q_sop(1'b0),
        .axis_sym_q_strobe(1'b0),
        .axis_sym_q_data(1'b0),
        .axis_fc_clk(fc_clk),
        .axis_fc_rst(fc_rst),
        .axis_fc_ready(1'b1),
        .axis_fc_valid(fc_valid),
        .axis_fc_sop(fc_sop),
        .axis_fc_data(fc_data)
    );

    initial begin
        repeat (4) @(posedge sym_clk);
        @(negedge sym_clk);
        sym_rst = 1'b0;
        fc_rst = 1'b0;
        tone_enable = 1'b1;
        tone_select = 2'b00;
        tone_load = 1'b1;
        @(negedge sym_clk);
        tone_load = 1'b0;
        repeat (4) @(posedge sym_clk);
        @(negedge sym_clk);
        arm = 1'b1;

        for (int cycle = 0; cycle < 512; cycle++) begin
            @(negedge fc_clk);
            if (fc_valid) begin
                saw_valid = 1'b1;
                if ($isunknown(fc_data))
                    $fatal(1, "DDS emitted unknown sample data");
                if (fc_data != '0)
                    saw_nonzero = 1'b1;
            end
        end

        if (!saw_valid)
            $fatal(1, "DDS tone mode produced no valid frames");
        if (!saw_nonzero)
            $fatal(1, "DDS tone mode produced only zero samples");
        $display("[PASS] DDS tone mode emitted known, nonzero AXI-stream frames");
        $finish;
    end

    initial begin
        #10000;
        $fatal(1, "DDS smoke test timed out");
    end
endmodule

`default_nettype wire