// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_apu_tb;
    logic clk;
    logic rst_n;
    logic [15:0] cpu_addr;
    logic cpu_rd_wr_n;
    logic [7:0] cpu_wdata;
    logic [7:0] cpu_rdata;
    logic cpu_ready_n;
    logic [7:0] joypad1;
    logic [7:0] joypad2;
    logic ppu_vblank;
    logic [7:0] ppu_data_in;
    logic [7:0] ppu_data_underlay;
    logic cpu_nmi_n;
    logic [7:0] ppu_ctrl;
    logic [7:0] ppu_mask;
    logic [7:0] ppu_scroll_x;
    logic [7:0] ppu_scroll_y;
    logic [7:0] ppu_addr_hi;
    logic [7:0] ppu_addr_lo;
    logic [7:0] ppu_data_out;
    logic ppu_data_wr;
    logic ppu_oam_wr;
    logic [7:0] ppu_oam_addr;
    logic [7:0] ppu_oam_data;
    logic apu_beep;
    logic [7:0] apu_level;

    nes_cpu_map dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_adr(cpu_addr),
        .i_cpu_rd_wr_n(cpu_rd_wr_n),
        .i_cpu_wdat(cpu_wdata),
        .o_cpu_rdat(cpu_rdata),
        .o_cpu_rdy_n(cpu_ready_n),
        .i_joypad1_buttons(joypad1),
        .i_joypad2_buttons(joypad2),
        .i_ppu_vblank(ppu_vblank),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(5'd0),
        .i_ppu_sprite0_hit(1'b0),
        .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(ppu_data_in),
        .i_ppu_dat_underlay(ppu_data_underlay),
        .o_cpu_nmi_n(cpu_nmi_n),
        .o_cpu_irq_n(),
        .o_ppu_ctrl(ppu_ctrl),
        .o_ppu_mask(ppu_mask),
        .o_ppu_scroll_x(ppu_scroll_x),
        .o_ppu_scroll_y(ppu_scroll_y),
        .o_ppu_adr_hi(ppu_addr_hi),
        .o_ppu_adr_lo(ppu_addr_lo),
        .o_ppu_dat_out(ppu_data_out),
        .o_ppu_dat_wr(ppu_data_wr),
        .o_ppu_oam_wr(ppu_oam_wr),
        .o_ppu_oam_adr(ppu_oam_addr),
        .o_ppu_oam_dat(ppu_oam_data),
        .o_apu_beep(apu_beep),
        .o_apu_level(apu_level)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic cpu_write(input logic [15:0] addr, input logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_wdata = data;
            cpu_rd_wr_n = 1'b0;
            @(posedge clk);
            #1;
            while (!cpu_ready_n) begin
                @(posedge clk);
                #1;
            end
            cpu_rd_wr_n = 1'b1;
        end
    endtask

    task automatic cpu_read(input logic [15:0] addr, output logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_rd_wr_n = 1'b1;
            #1;
            while (!cpu_ready_n) begin
                @(posedge clk);
                #1;
            end
            data = cpu_rdata;
        end
    endtask

    task automatic wait_for_toggle(input int max_cycles, output bit toggled);
        logic last_value;
        begin
            toggled = 1'b0;
            last_value = apu_beep;
            for (int idx = 0; idx < max_cycles; idx = idx + 1) begin
                @(posedge clk);
                #1;
                if (apu_beep !== last_value) begin
                    toggled = 1'b1;
                    break;
                end
            end
        end
    endtask

    task automatic check_eq8(input logic [7:0] got, input logic [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp) begin
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
            end
        end
    endtask

    initial begin
        logic [7:0] status;
        bit seen_toggle;
        bit dmc_aligned;

        rst_n = 1'b0;
        cpu_addr = 16'h0000;
        cpu_rd_wr_n = 1'b1;
        cpu_wdata = 8'h00;
        joypad1 = 8'h00;
        joypad2 = 8'h00;
        ppu_vblank = 1'b0;
        ppu_data_in = 8'h00;
        ppu_data_underlay = 8'h00;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;

        cpu_write(16'h4015, 8'h01);
        cpu_write(16'h4000, 8'h00);
        cpu_write(16'h4003, 8'h18);
        check_eq8(dut.u_nes_apu.r_pulse0_len, 8'd2, "pulse length loads NES lookup-table value");
        repeat (16000) @(posedge clk);
        #1;
        check_eq8(dut.u_nes_apu.r_pulse0_len, 8'd1, "half-frame clocks pulse length counter");

        cpu_write(16'h4000, 8'h20);
        repeat (16000) @(posedge clk);
        #1;
        check_eq8(dut.u_nes_apu.r_pulse0_len, 8'd1, "length halt prevents frame-sequencer decrement");

        cpu_write(16'h4017, 8'h40);
        cpu_write(16'h4000, 8'h02);
        cpu_write(16'h4003, 8'h18);
        repeat (7500) @(posedge clk);
        #1;
        check_eq8({4'b0, dut.u_nes_apu.r_pulse0_env_decay}, 8'd15, "quarter-frame starts pulse envelope");
        repeat (30000) @(posedge clk);
        #1;
        check_eq8({4'b0, dut.u_nes_apu.r_pulse0_env_decay}, 8'd14, "pulse envelope divider clocks decay");

        cpu_write(16'h4017, 8'h40);
        cpu_write(16'h4000, 8'h10);
        cpu_write(16'h4002, 8'h63);
        cpu_write(16'h4003, 8'h18);
        cpu_write(16'h4001, 8'h81);
        repeat (30000) @(posedge clk);
        #1;
        check_eq8(dut.u_nes_apu.r_pulse0_per[7:0], 8'd148, "half-frame sweep raises pulse period");

        cpu_write(16'h4017, 8'h40);
        cpu_write(16'h4008, 8'h03);
        cpu_write(16'h400A, 8'h01);
        cpu_write(16'h400B, 8'h18);
        cpu_write(16'h4015, 8'h04);
        repeat (7500) @(posedge clk);
        #1;
        check_eq8({1'b0, dut.u_nes_apu.r_triangle_linear}, 8'd3, "triangle linear counter reloads on quarter-frame");
        repeat (7500) @(posedge clk);
        #1;
        check_eq8({1'b0, dut.u_nes_apu.r_triangle_linear}, 8'd2, "triangle linear counter decrements on quarter-frame");

        cpu_write(16'h400E, 8'h8F);
        check_eq8({7'b0, dut.u_nes_apu.r_noise_mode}, 8'h01, "noise mode selects short LFSR tap");
        if (dut.u_nes_apu.r_noise_per !== 12'd4068)
            $fatal(1, "FAIL: noise period table got=%0d exp=4068", dut.u_nes_apu.r_noise_per);

        cpu_write(16'h4010, 8'h0F);
        cpu_write(16'h4011, 8'h20);
        cpu_write(16'h4012, 8'h01);
        cpu_write(16'h4013, 8'h00);
        cpu_write(16'h4015, 8'h10);
        check_eq8({1'b0, dut.u_nes_apu.r_dmc_level}, 8'h20, "DMC direct load sets output level");
        if (dut.u_nes_apu.r_dmc_len !== 12'd1)
            $fatal(1, "FAIL: DMC sample length got=%0d exp=1", dut.u_nes_apu.r_dmc_len);
        // The DMC timer free-runs and the output unit takes the fetched byte only
        // when its current 8-bit cycle ends, so the first sample bit can take up
        // to 9 timer periods (rate $F: 9 * 54 = 486 CPU cycles) to reach the level.
        repeat (9 * 54 + 8) begin
            @(posedge clk);
            #1;
            if (dut.u_nes_apu.r_dmc_level != 7'h20)
                break;
        end
        if ((dut.u_nes_apu.r_dmc_level !== 7'h1E) &&
            (dut.u_nes_apu.r_dmc_level !== 7'h22))
            $fatal(1, "FAIL: DMC output unit did not apply fetched sample bit");

        while (dut.u_nes_apu.r_dmc_cnt != 11'd0) begin
            @(posedge clk);
            #1;
        end
        cpu_write(16'h4011, 8'h20);
        check_eq8({1'b0, dut.u_nes_apu.r_dmc_level}, 8'h20, "DMC direct load wins over same-cycle timer step");

        cpu_write(16'h4010, 8'h4F);
        dmc_aligned = 1'b0;
        repeat (1000) begin
            @(posedge clk);
            #1;
            if ((dut.u_nes_apu.r_dmc_bits_remaining == 4'd1) &&
                (dut.u_nes_apu.r_dmc_cnt == 11'd0)) begin
                dmc_aligned = 1'b1;
                break;
            end
        end
        if (!dmc_aligned)
            $fatal(1, "FAIL: DMC timer did not reach final-bit alignment");
        cpu_write(16'h4015, 8'h00);
        if (dut.u_nes_apu.r_dmc_len !== 12'd0)
            $fatal(1, "FAIL: DMC disable lost same-cycle timer priority");

        cpu_write(16'h4017, 8'h00);
        repeat (30000) @(posedge clk);
        #1;
        check_eq8({7'b0, dut.u_nes_apu.r_frame_irq}, 8'h01, "four-step sequencer raises frame IRQ");
        cpu_write(16'h4017, 8'hC0);
        repeat (38000) @(posedge clk);
        #1;
        check_eq8({7'b0, dut.u_nes_apu.r_frame_irq}, 8'h00, "five-step sequencer suppresses frame IRQ");

        cpu_write(16'h4015, 8'h0F);
        cpu_write(16'h4000, 8'h3F);
        cpu_write(16'h4002, 8'h08);
        cpu_write(16'h4003, 8'h00);
        cpu_write(16'h4004, 8'h2F);
        cpu_write(16'h4006, 8'h0A);
        cpu_write(16'h4007, 8'h00);
        cpu_write(16'h4008, 8'h80);
        cpu_write(16'h400A, 8'h02);
        cpu_write(16'h400B, 8'h00);
        cpu_write(16'h400C, 8'h20);
        cpu_write(16'h400E, 8'h01);
        cpu_write(16'h400F, 8'h00);
        cpu_write(16'h4010, 8'h40);
        cpu_write(16'h4011, 8'h01);
        cpu_write(16'h4012, 8'h02);
        cpu_write(16'h4013, 8'h00);
        cpu_write(16'h4015, 8'h1F);
        cpu_write(16'h4017, 8'h80);

        cpu_read(16'h4015, status);
        check_eq8(status & 8'h1F, 8'h1F, "apu status bits reflect enabled channels");

        wait_for_toggle(2048, seen_toggle);
        if (!seen_toggle) begin
            $fatal(1, "FAIL: audio beep did not toggle after enabling APU channels");
        end

        if (apu_level == 8'h00) begin
            $fatal(1, "FAIL: audio mix stayed at zero after enabling channels");
        end

        $display("PASS: nes_apu Level L checks");
        $finish;
    end

endmodule
