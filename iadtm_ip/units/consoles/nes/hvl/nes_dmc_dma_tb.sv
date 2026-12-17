// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_dmc_dma_tb;
    logic clk;
    logic rst_n;
    logic [15:0] cpu_addr;
    logic cpu_rd_wr_n;
    logic [7:0] cpu_wdata;
    logic [7:0] cpu_rdata;
    logic cpu_ready_n;
    logic [7:0] read_data;

    nes_cpu_map dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cpu_adr(cpu_addr),
        .i_cpu_rd_wr_n(cpu_rd_wr_n),
        .i_cpu_wdat(cpu_wdata),
        .o_cpu_rdat(cpu_rdata),
        .o_cpu_rdy_n(cpu_ready_n),
        .i_joypad1_buttons(8'h00),
        .i_joypad2_buttons(8'h00),
        .i_ppu_vblank(1'b0),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0),
        .i_ppu_sprite0_hit(1'b0),
        .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(8'h00),
        .i_ppu_dat_underlay(8'h00),
        .o_cpu_nmi_n(),
        .o_cpu_irq_n(),
        .o_ppu_ctrl(),
        .o_ppu_mask(),
        .o_ppu_scroll_x(),
        .o_ppu_scroll_y(),
        .o_ppu_adr_hi(),
        .o_ppu_adr_lo(),
        .o_ppu_dat_out(),
        .o_ppu_dat_wr(),
        .o_ppu_oam_wr(),
        .o_ppu_oam_adr(),
        .o_ppu_oam_dat(),
        .o_apu_beep(),
        .o_apu_level()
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
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        logic [7:0] expected_sample;
        int stall_cycles;

        rst_n = 1'b0;
        cpu_addr = 16'h0000;
        cpu_rd_wr_n = 1'b1;
        cpu_wdata = 8'h00;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;

        cpu_write(16'h5000, 8'hA5);
        cpu_read(16'h5000, read_data);
        if (read_data !== 8'hA5)
            $fatal(1, "FAIL: unmapped read did not retain CPU write data");

        cpu_read(16'hC040, expected_sample);
        cpu_read(16'h5000, read_data);
        if (read_data !== expected_sample)
            $fatal(1, "FAIL: unmapped read did not retain mapped read data");

        cpu_write(16'h4010, 8'h0F);
        cpu_write(16'h4012, 8'h01);
        cpu_write(16'h4013, 8'h01);

        cpu_addr = 16'h4015;
        cpu_wdata = 8'h10;
        cpu_rd_wr_n = 1'b0;
        @(posedge clk);
        #1;
        cpu_rd_wr_n = 1'b1;
        cpu_addr = 16'h8000;

        stall_cycles = 0;
        repeat (8) begin
            @(negedge clk);
            if (!cpu_ready_n) begin
                stall_cycles = stall_cycles + 1;
                if (dut.w_bus_adr !== 16'hC040)
                    $fatal(1, "FAIL: DMC bus address got=%04h exp=C040", dut.w_bus_adr);
            end else if (stall_cycles != 0) begin
                break;
            end
        end

        if ((stall_cycles != 3) && (stall_cycles != 4))
            $fatal(1, "FAIL: DMC stall clocks got=%0d expected 3/4", stall_cycles);
        if (cpu_ready_n !== 1'b1)
            $fatal(1, "FAIL: DMC DMA did not release the CPU");
        if (!dut.u_nes_apu.r_dmc_buffer_full ||
            (dut.u_nes_apu.r_dmc_buffer !== expected_sample))
            $fatal(1, "FAIL: DMC fetched buffer got=%02h exp=%02h",
                   dut.u_nes_apu.r_dmc_buffer, expected_sample);
        if (dut.u_nes_apu.r_dmc_cur_adr !== 16'hC041)
            $fatal(1, "FAIL: DMC next address got=%04h exp=C041",
                   dut.u_nes_apu.r_dmc_cur_adr);
        if (dut.u_nes_apu.r_dmc_len !== 12'd16)
            $fatal(1, "FAIL: DMC remaining bytes got=%0d exp=16",
                   dut.u_nes_apu.r_dmc_len);

        repeat (64) begin
            @(posedge clk);
            #1;
            if (!dut.u_nes_apu.r_dmc_buffer_full)
                break;
        end
        if (dut.u_nes_apu.r_dmc_shift !== expected_sample)
            $fatal(1, "FAIL: DMC output unit did not load fetched byte");

        cpu_write(16'h4015, 8'h00);
        $display("PASS: nes_dmc_dma Level M checks (%0d stall clocks)", stall_cycles);
        $finish;
    end
endmodule

`default_nettype wire
