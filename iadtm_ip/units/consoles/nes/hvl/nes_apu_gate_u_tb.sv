// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_apu_gate_u_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic cpu_rd = 1'b0;
    logic cpu_wr = 1'b0;
    logic [4:0] cpu_reg = 5'd0;
    logic [7:0] cpu_wdata = 8'd0;
    logic [7:0] cpu_rdata;
    logic dmc_valid = 1'b0;
    logic [7:0] dmc_data = 8'd0;
    logic [7:0] expansion_audio = 8'd0;
    logic dmc_req;
    logic [15:0] dmc_addr;
    logic irq_n;
    logic audio_beep;
    logic [7:0] audio_level;
    logic [31:0] audio_hash;
    logic [7:0]  window_golden [0:255];
    string       window_path;
    bit          window_compare;
    bit          window_record;
    integer      window_fd;
    int          window_cycle;

    nes_apu dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_rd(cpu_rd),
        .i_cpu_wr(cpu_wr),
        .i_cpu_reg_adr(cpu_reg),
        .i_cpu_wdat(cpu_wdata),
        .o_cpu_rdat(cpu_rdata),
        .o_dmc_dma_req(dmc_req),
        .o_dmc_dma_adr(dmc_addr),
        .i_dmc_dma_val(dmc_valid),
        .i_dmc_dma_dat(dmc_data),
        .i_exp_audio(expansion_audio),
        .o_irq_n(irq_n),
        .o_audio_beep(audio_beep),
        .o_audio_level(audio_level)
    );

    always #5 clk = ~clk;

    task automatic write_reg(input logic [4:0] reg_addr, input logic [7:0] data);
        begin
            @(negedge clk);
            cpu_reg = reg_addr;
            cpu_wdata = data;
            cpu_wr = 1'b1;
            @(negedge clk);
            cpu_wr = 1'b0;
        end
    endtask

    task automatic read_status;
        begin
            @(negedge clk);
            cpu_reg = 5'h15;
            cpu_rd = 1'b1;
            @(negedge clk);
            cpu_rd = 1'b0;
        end
    endtask

    task automatic wait_frame_count(input logic [15:0] count);
        begin
            while (dut.r_frame_cnt != count)
                @(negedge clk);
        end
    endtask

    task automatic provide_dmc(input logic [7:0] data);
        begin
            @(negedge clk);
            dmc_data = data;
            dmc_valid = 1'b1;
            @(negedge clk);
            dmc_valid = 1'b0;
        end
    endtask

    initial begin
        window_compare = 1'b0;
        window_record  = 1'b0;
        window_fd      = 0;
        if ($value$plusargs("window_trace=%s", window_path)) begin
            // Read with $fscanf, not $readmemh, so a short file is caught under
            // two-state simulators too.
            window_fd = $fopen(window_path, "r");
            if (window_fd == 0)
                $fatal(1, "FAIL: cannot open window_trace file: %s", window_path);
            window_cycle = 0;
            while ((window_cycle < 256) && ($fscanf(window_fd, "%h\n", window_golden[window_cycle]) == 1))
                window_cycle = window_cycle + 1;
            $fclose(window_fd);
            window_fd = 0;
            if (window_cycle != 256)
                $fatal(1, "FAIL: window_trace %s holds %0d samples, not 256", window_path, window_cycle);
            window_compare = 1'b1;
        end else if ($value$plusargs("record_window_trace=%s", window_path)) begin
            window_fd = $fopen(window_path, "w");
            if (window_fd == 0)
                $fatal(1, "FAIL: cannot open record_window_trace file: %s", window_path);
            window_record = 1'b1;
        end
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        write_reg(5'h15, 8'h01);
        write_reg(5'h00, 8'h1F);
        write_reg(5'h03, 8'h18);
        write_reg(5'h17, 8'h00);
        wait_frame_count(16'd7456);
        if (!dut.w_quarter_frame || dut.w_half_frame)
            $fatal(1, "FAIL: four-step first quarter event");
        wait_frame_count(16'd14912);
        if (!dut.w_quarter_frame || !dut.w_half_frame || (dut.r_pulse0_len != 8'd2))
            $fatal(1, "FAIL: four-step half-frame event");
        @(posedge clk);
        #1;
        if (dut.r_pulse0_len != 8'd1)
            $fatal(1, "FAIL: half-frame length clock");
        dut.r_frame_cnt = 16'd14911;
        write_reg(5'h03, 8'h18);
        if (dut.r_pulse0_len != 8'd2)
            $fatal(1, "FAIL: length reload lost coincident half-frame priority");
        wait_frame_count(16'd29828);
        @(posedge clk);
        #1;
        if (irq_n || !dut.r_frame_irq)
            $fatal(1, "FAIL: four-step frame IRQ");
        // The flag is set on three consecutive cycles (frame cycles 29828, 29829
        // and 29830 = 0), so a $4015 read inside that window clears it only for
        // the next set to restore it; a read after the window clears it.
        read_status();
        if (!dut.r_frame_irq)
            $fatal(1, "FAIL: status read inside the frame IRQ set window cleared it");
        wait_frame_count(16'd2);
        read_status();
        if (dut.r_frame_irq)
            $fatal(1, "FAIL: status read did not clear frame IRQ");

        write_reg(5'h03, 8'h18);
        if (!dut.r_pulse0_env_start)
            $fatal(1, "FAIL: envelope restart setup");
        write_reg(5'h17, 8'h80);
        while (dut.r_frame_reset_delay != 3'd0)
            @(negedge clk);
        if (dut.r_pulse0_env_start || (dut.r_pulse0_len != 8'd1))
            $fatal(1, "FAIL: delayed five-step reset did not clock quarter and half units");
        // Five-step period is 37282 CPU cycles: count 37281 is the last.
        wait_frame_count(16'd37281);
        @(posedge clk);
        #1;
        if (dut.r_frame_cnt != 16'd0 || dut.r_frame_irq)
            $fatal(1, "FAIL: five-step wrap or IRQ suppression");

        if (!dut.f_pulse_duty(2'b00, 3'd6) || dut.f_pulse_duty(2'b00, 3'd0))
            $fatal(1, "FAIL: pulse duty table");
        if (!dut.f_pulse_muted(11'd7, 8'h00, 1'b1) ||
            !dut.f_pulse_muted(11'h700, 8'h81, 1'b0))
            $fatal(1, "FAIL: pulse sweep mute");
        if (dut.f_nonlinear_mix(5'd30, 4'd15, 4'd15, 7'd127) != 8'd249 ||
            dut.f_nonlinear_mix(5'd15, 4'd0, 4'd0, 7'd0) != 8'd38 ||
            dut.f_nonlinear_mix(5'd0, 4'd0, 4'd0, 7'd127) != 8'd139)
            $fatal(1, "FAIL: nonlinear mixer reference vectors");

        write_reg(5'h10, 8'h8F);
        write_reg(5'h11, 8'h40);
        write_reg(5'h12, 8'hFF);
        write_reg(5'h13, 8'h01);
        write_reg(5'h15, 8'h10);
        // A load DMA ($4015 with the buffer empty) may try to halt the CPU from the third
        // cycle after the write (nesdev "DMA"): the request waits two cycles.
        if (dmc_req || !dut.o_dmc_dma_load)
            $fatal(1, "FAIL: load DMC request before the third cycle after $4015");
        repeat (2) @(negedge clk);
        if (!dmc_req || !dut.o_dmc_dma_load || (dmc_addr != 16'hFFC0))
            $fatal(1, "FAIL: initial DMC request");
        provide_dmc(8'hA5);
        if (!dut.r_dmc_buffer_full || dmc_req || (dut.r_dmc_cur_adr != 16'hFFC1))
            $fatal(1, "FAIL: DMC sample-buffer prefetch");
        while (dut.r_dmc_buffer_full)
            @(negedge clk);
        if (!dmc_req || dut.o_dmc_dma_load || (dut.r_dmc_bits_remaining != 4'd8))
            $fatal(1, "FAIL: DMC get/put overlap (a reload request)");

        write_reg(5'h15, 8'h00);
        write_reg(5'h10, 8'hCF);
        write_reg(5'h13, 8'h00);
        write_reg(5'h15, 8'h10);
        provide_dmc(8'hFF);
        if ((dut.r_dmc_len != 12'd1) || dut.r_dmc_irq)
            $fatal(1, "FAIL: DMC loop reload/IRQ suppression");

        expansion_audio = 8'd10;
        repeat (2) @(posedge clk);
        #1;
        if (audio_level < 8'd10)
            $fatal(1, "FAIL: expansion audio hook");

        rst_n = 1'b0;
        repeat (2) @(posedge clk);
        rst_n = 1'b1;
        expansion_audio = 8'd0;
        write_reg(5'h15, 8'h01);
        write_reg(5'h00, 8'hBF);
        write_reg(5'h02, 8'h03);
        write_reg(5'h03, 8'h00);
        // Gate W audio window: 256 cycles of audio_level, compared cycle by
        // cycle against +window_trace (the first mismatch names the cycle) or
        // written to +record_window_trace. The FNV-1a hash stays as a check
        // that needs no file.
        audio_hash = 32'h811C9DC5;
        window_cycle = 0;
        repeat (256) begin
            @(posedge clk);
            #1;
            if (window_record)
                $fwrite(window_fd, "%02h\n", audio_level);
            else if (window_compare && (audio_level !== window_golden[window_cycle]))
                $fatal(1, "FAIL: pulse window first diverges at cycle %0d of 256: audio_level expected %02h, got %02h (pulse1 duty step and timer at that cycle are the place to look)",
                       window_cycle, window_golden[window_cycle], audio_level);
            audio_hash = (audio_hash ^ audio_level) * 32'h01000193;
            window_cycle = window_cycle + 1;
        end
        if (window_record) begin
            $fclose(window_fd);
            $display("INFO: wrote %0d-cycle pulse window to %s (hash %08h)", window_cycle, window_path, audio_hash);
        end else if (audio_hash != 32'hE6A1D1C5)
            $fatal(1, "FAIL: pulse window hash got=%08h exp=e6a1d1c5", audio_hash);
        if (window_compare)
            $display("GATE_W: pulse window matched %0d/256 cycles of %s", window_cycle, window_path);

        $display("PASS: NES Gate U sample-accurate APU checks");
        $finish;
    end
endmodule

`default_nettype wire
