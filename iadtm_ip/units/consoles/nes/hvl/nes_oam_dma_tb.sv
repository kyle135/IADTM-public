// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module nes_oam_dma_tb;
    logic clk;
    logic rst_n;
    logic [15:0] cpu_addr;
    logic cpu_rd_wr_n;
    logic [7:0] cpu_wdata;
    logic [7:0] cpu_rdata;
    logic cpu_ready_n;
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
        .i_joypad1_buttons(8'h00),
        .i_joypad2_buttons(8'h00),
        .i_ppu_vblank(1'b0),
        .i_ppu_vbl_first_dot(1'b0),
        .i_ppu_vblend_first_dot(1'b0), .i_ppu_scroll_ev(5'd0),
        .i_ppu_sprite0_hit(1'b0),
        .i_ppu_sprite_overflow(1'b0),
        .i_ppu_dat_in(8'h00),
        .i_ppu_dat_underlay(8'h00),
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

    function automatic [7:0] source_pattern(input logic [7:0] offset);
        source_pattern = offset ^ 8'hA5;
    endfunction

    task automatic cpu_write(input logic [15:0] addr, input logic [7:0] data);
        begin
            cpu_addr = addr;
            cpu_wdata = data;
            cpu_rd_wr_n = 1'b0;
            @(posedge clk);
            #1;
            cpu_rd_wr_n = 1'b1;
        end
    endtask

    initial begin
        int write_count;
        int cycle_count;

        rst_n = 1'b0;
        cpu_addr = 16'h0000;
        cpu_rd_wr_n = 1'b1;
        cpu_wdata = 8'h00;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);

        for (int offset = 0; offset < 256; offset = offset + 1)
            cpu_write(16'h0200 + 16'(offset), source_pattern(offset[7:0]));

        // A CPU read of work RAM returns its data in the same cycle, before the
        // next rising edge, which is where the 6502 core samples it.
        for (int offset = 0; offset < 256; offset = offset + 1) begin
            cpu_addr = 16'h0200 + 16'(offset);
            cpu_rd_wr_n = 1'b1;
            @(negedge clk);
            #1;
            if (cpu_rdata !== source_pattern(offset[7:0]))
                $fatal(1, "FAIL: CPU read of $%04h got=%02h exp=%02h in the same cycle",
                       cpu_addr, cpu_rdata, source_pattern(offset[7:0]));
            @(posedge clk);
            #1;
        end

        cpu_write(16'h2003, 8'hF0);

        cpu_addr = 16'h4014;
        cpu_wdata = 8'h02;
        cpu_rd_wr_n = 1'b0;
        @(posedge clk);
        #1;
        if (cpu_ready_n !== 1'b0)
            $fatal(1, "FAIL: OAM DMA did not stall the CPU");

        write_count = 0;
        cycle_count = 0;
        while (write_count < 256) begin
            @(negedge clk);
            cycle_count = cycle_count + 1;
            if (ppu_oam_wr) begin
                if (ppu_oam_addr !== 8'(8'hF0 + write_count))
                    $fatal(1, "FAIL: DMA OAM address %0d got=%02h", write_count, ppu_oam_addr);
                if (ppu_oam_data !== source_pattern(write_count[7:0]))
                    $fatal(1, "FAIL: DMA OAM data %0d got=%02h exp=%02h",
                           write_count, ppu_oam_data, source_pattern(write_count[7:0]));
                write_count = write_count + 1;
            end
            if (cycle_count > 514)
                $fatal(1, "FAIL: OAM DMA did not complete");
        end

        if ((cycle_count != 513) && (cycle_count != 514))
            $fatal(1, "FAIL: OAM DMA alignment got %0d clocks expected 513/514", cycle_count);

        @(posedge clk);
        #1;
        if (cpu_ready_n !== 1'b1)
            $fatal(1, "FAIL: OAM DMA did not release the CPU");

        repeat (4) begin
            @(posedge clk);
            #1;
            if (cpu_ready_n !== 1'b1)
                $fatal(1, "FAIL: held $4014 write retriggered OAM DMA");
        end

        cpu_rd_wr_n = 1'b1;
        @(posedge clk);
        #1;

        $display("PASS: nes_oam_dma Level M checks (%0d transfer clocks)", cycle_count);
        $finish;
    end

endmodule

`default_nettype wire
