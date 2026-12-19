// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_interrupt_tb;
    logic clk;
    logic rst_n;
    logic [15:0] cpu_addr;
    logic cpu_rd_wr_n;
    logic [7:0] cpu_wdata;
    logic [7:0] cpu_rdata;
    logic cpu_ready_n;
    logic cpu_nmi_n;
    logic cpu_irq_n;
    logic ppu_vblank;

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
        .i_ppu_vblank(ppu_vblank),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(5'd0),
        .i_ppu_sprite0_hit(1'b0),
        .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(8'h00),
        .i_ppu_dat_underlay(8'h00),
        .o_cpu_nmi_n(cpu_nmi_n),
        .o_cpu_irq_n(cpu_irq_n),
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
            data = cpu_rdata;
            @(posedge clk);
            #1;
        end
    endtask

    initial begin
        logic [7:0] status;
        bit frame_irq_seen;
        bit dmc_stall_seen;

        rst_n = 1'b0;
        cpu_addr = 16'h0000;
        cpu_rd_wr_n = 1'b1;
        cpu_wdata = 8'h00;
        ppu_vblank = 1'b0;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
        #1;

        cpu_write(16'h4017, 8'h00);
        frame_irq_seen = 1'b0;
        repeat (30000) begin
            @(posedge clk);
            #1;
            if (!cpu_irq_n) begin
                frame_irq_seen = 1'b1;
                break;
            end
        end
        if (!frame_irq_seen)
            $fatal(1, "FAIL: four-step frame sequencer did not assert CPU IRQ");

        // Read after the three-cycle window in which the frame sequencer keeps
        // setting the flag; a read inside it would see the flag set again.
        repeat (4) @(posedge clk);
        #1;
        cpu_read(16'h4015, status);
        if (!status[6])
            $fatal(1, "FAIL: $4015 did not report frame IRQ");
        if (cpu_irq_n !== 1'b1)
            $fatal(1, "FAIL: $4015 read did not clear frame IRQ");

        cpu_write(16'h4010, 8'h8F);
        cpu_write(16'h4012, 8'h00);
        cpu_write(16'h4013, 8'h00);
        cpu_write(16'h4015, 8'h10);
        dmc_stall_seen = 1'b0;
        repeat (8) begin
            @(posedge clk);
            #1;
            if (!cpu_ready_n) begin
                dmc_stall_seen = 1'b1;
                break;
            end
        end
        if (!dmc_stall_seen)
            $fatal(1, "FAIL: DMC fetch did not stall the CPU");
        while (!cpu_ready_n) begin
            @(posedge clk);
            #1;
        end
        @(posedge clk);
        #1;
        if (cpu_irq_n !== 1'b0)
            $fatal(1, "FAIL: final DMC fetch did not assert CPU IRQ");

        cpu_read(16'h4015, status);
        if (!status[7])
            $fatal(1, "FAIL: $4015 did not report DMC IRQ");
        if (cpu_irq_n !== 1'b0)
            $fatal(1, "FAIL: $4015 read incorrectly cleared DMC IRQ");

        cpu_write(16'h2000, 8'h80);
        ppu_vblank = 1'b1;
        @(posedge clk);
        #1;
        if ((cpu_nmi_n !== 1'b0) || (cpu_irq_n !== 1'b0))
            $fatal(1, "FAIL: simultaneous NMI and IRQ were not independently visible");

        cpu_write(16'h4015, 8'h00);
        if (cpu_irq_n !== 1'b1)
            $fatal(1, "FAIL: $4015 write did not clear DMC IRQ");
        if (cpu_nmi_n !== 1'b0)
            $fatal(1, "FAIL: clearing DMC IRQ disturbed PPU NMI");

        ppu_vblank = 1'b0;
        @(posedge clk);
        #1;
        cpu_write(16'h4017, 8'h40);
        if (cpu_irq_n !== 1'b1)
            $fatal(1, "FAIL: frame IRQ inhibit did not leave IRQ deasserted");

        $display("PASS: nes_interrupt Level N checks");
        $finish;
    end
endmodule

`default_nettype wire