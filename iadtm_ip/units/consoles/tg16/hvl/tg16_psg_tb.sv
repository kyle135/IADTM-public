// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_psg_tb;
    logic clk;
    logic rst_n;
    logic cs;
    logic write_enable;
    logic [3:0] address;
    logic [7:0] write_data;
    wire [7:0] read_data;
    wire [9:0] audio;
    wire signed [15:0] audio_left;
    wire signed [15:0] audio_right;

    huc_6280_psg dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cs(cs),
        .i_write(write_enable),
        .i_addr(address),
        .i_wdata(write_data),
        .o_rdata(read_data),
        .o_audio(audio),
        .o_audio_left(audio_left),
        .o_audio_right(audio_right)
    );

    always #5 clk = ~clk;

    task automatic write_register(input logic [3:0] register_address,
                                  input logic [7:0] data);
        begin
            @(negedge clk);
            cs = 1'b1;
            write_enable = 1'b1;
            address = register_address;
            write_data = data;
            @(posedge clk);
            #1;
            cs = 1'b0;
            write_enable = 1'b0;
        end
    endtask

    task automatic select_channel(input logic [2:0] channel);
        write_register(4'h0, {5'd0, channel});
    endtask

    task automatic disable_all_channels;
        integer channel;
        begin
            for (channel = 0; channel < 6; channel = channel + 1) begin
                select_channel(channel[2:0]);
                write_register(4'h4, 8'h00);
            end
        end
    endtask

    integer channel_index;
    integer cycle_count;
    integer pointer_changes;
    integer last_change_cycle;
    logic [4:0] last_wave_addr;
    logic [17:0] last_noise_state;
    integer first_noise_cycle;
    integer second_noise_cycle;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        cs = 1'b0;
        write_enable = 1'b0;
        address = 4'h0;
        write_data = 8'h00;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        cs = 1'b1;
        #1;
        if (read_data !== 8'hFF)
            $fatal(1, "PSG open-bus read failed: %02h", read_data);
        cs = 1'b0;

        write_register(4'h1, 8'hFF);
        for (channel_index = 0; channel_index < 6; channel_index = channel_index + 1) begin
            select_channel(channel_index[2:0]);
            write_register(4'h5, 8'hFF);
            write_register(4'h4, 8'hDF);
            write_register(4'h6, {5'd0, channel_index[2:0]} + 8'd1);
        end
        #1;
        if (audio !== 10'd21)
            $fatal(1, "six-channel DDA mix failed: %0d", audio);

        disable_all_channels();
        select_channel(3'd0);
        write_register(4'h5, 8'hFF);
        write_register(4'h4, 8'hDF);
        write_register(4'h6, 8'd31);
        select_channel(3'd1);
        write_register(4'h5, 8'hFF);
        write_register(4'h4, 8'hDF);
        write_register(4'h6, 8'd1);
        #1;
        if ((audio_left !== 16'sd0) || (audio_right !== 16'sd0))
            $fatal(1, "centered stereo cancellation failed: l=%0d r=%0d",
                   audio_left, audio_right);

        select_channel(3'd1);
        write_register(4'h4, 8'h00);
        select_channel(3'd0);
        write_register(4'h5, 8'hF0);
        #1;
        if ((audio_left <= 0) || (audio_right !== 0))
            $fatal(1, "stereo balance failed: l=%0d r=%0d",
                   audio_left, audio_right);

        disable_all_channels();
        select_channel(3'd2);
        write_register(4'h4, 8'h40);
        write_register(4'h4, 8'h00);
        for (channel_index = 0; channel_index < 32; channel_index = channel_index + 1)
            write_register(4'h6, {3'd0, channel_index[4:0]});
        if (dut.r_wave_addr[2] !== 5'd0)
            $fatal(1, "wave RAM pointer did not wrap after 32 writes");
        write_register(4'h2, 8'h01);
        write_register(4'h3, 8'h00);
        write_register(4'h5, 8'hFF);
        write_register(4'h4, 8'h9F);

        cycle_count = 0;
        pointer_changes = 0;
        last_change_cycle = -1;
        last_wave_addr = dut.r_wave_addr[2];
        while (pointer_changes < 4) begin
            @(posedge clk);
            #1;
            cycle_count = cycle_count + 1;
            if (dut.r_wave_addr[2] != last_wave_addr) begin
                if ((last_change_cycle >= 0) &&
                    ((cycle_count - last_change_cycle) != 6))
                    $fatal(1, "wave cadence interval=%0d expected=6",
                           cycle_count - last_change_cycle);
                last_change_cycle = cycle_count;
                last_wave_addr = dut.r_wave_addr[2];
                pointer_changes = pointer_changes + 1;
            end
        end

        select_channel(3'd4);
        write_register(4'h5, 8'hFF);
        write_register(4'h7, 8'h9E);
        write_register(4'h4, 8'h9F);
        last_noise_state = dut.r_noise_lfsr[0];
        first_noise_cycle = -1;
        second_noise_cycle = -1;
        for (cycle_count = 0; cycle_count < 500; cycle_count = cycle_count + 1) begin
            @(posedge clk);
            #1;
            if (dut.r_noise_lfsr[0] != last_noise_state) begin
                if (first_noise_cycle < 0) begin
                    first_noise_cycle = cycle_count;
                    if (dut.r_noise_lfsr[0] !== 18'h20000)
                        $fatal(1, "noise LFSR first state=%05h expected=20000",
                               dut.r_noise_lfsr[0]);
                end
                else if (second_noise_cycle < 0)
                    second_noise_cycle = cycle_count;
                last_noise_state = dut.r_noise_lfsr[0];
            end
        end
        if ((first_noise_cycle < 0) ||
            ((second_noise_cycle - first_noise_cycle) != 384))
            $fatal(1, "noise cadence failed: first=%0d second=%0d",
                   first_noise_cycle, second_noise_cycle);

        select_channel(3'd1);
        write_register(4'h4, 8'h40);
        write_register(4'h4, 8'h00);
        for (channel_index = 0; channel_index < 32; channel_index = channel_index + 1)
            write_register(4'h6, 8'd17);
        write_register(4'h4, 8'h40);
        write_register(4'h2, 8'h01);
        write_register(4'h3, 8'h00);
        write_register(4'h4, 8'h9F);
        select_channel(3'd0);
        write_register(4'h2, 8'h04);
        write_register(4'h3, 8'h00);
        write_register(4'h4, 8'h9F);
        write_register(4'h8, 8'h01);
        write_register(4'h9, 8'h01);
        #1;
        if (dut.w_period[0] !== 20'd5)
            $fatal(1, "LFO depth 1 failed: period=%0d", dut.w_period[0]);
        write_register(4'h9, 8'h02);
        #1;
        if (dut.w_period[0] !== 20'd8)
            $fatal(1, "LFO depth 2 failed: period=%0d", dut.w_period[0]);
        write_register(4'h9, 8'h03);
        #1;
        if (dut.w_period[0] !== 20'd20)
            $fatal(1, "LFO depth 3 failed: period=%0d", dut.w_period[0]);
        write_register(4'h9, 8'h81);
        #1;
        if ((dut.r_wave_addr[1] !== 5'd0) || (dut.w_period[0] !== 20'd4))
            $fatal(1, "LFO reset failed: addr=%0d period=%0d",
                   dut.r_wave_addr[1], dut.w_period[0]);

        $display("[PASS] tg16_psg_tb six-channel DDA wavetable=/6 stereo noise LFO");
        $finish;
    end
endmodule : tg16_psg_tb
`default_nettype wire
