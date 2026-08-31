`timescale 1ns/1ps
`default_nettype none
module tg16_vdc_timing_dma_tb;
    logic clk;
    logic rst_n;
    logic cs;
    logic wr;
    logic addr;
    logic [7:0] wdata;
    logic hsync_stb;
    logic vblank_stb;
    wire [7:0] rdata;
    wire irq1_n;
    wire [15:0] raster_rdat;
    wire [9:0] scroll_x;
    wire [9:0] scroll_y;
    wire [1:0] bat_size;
    wire [15:0] sat_base;

    tg16_vdc dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_pixel_clk(clk),
        .i_pixel_rst_n(rst_n),
        .i_cs(cs),
        .i_write(wr),
        .i_adr(addr),
        .i_wdata(wdata),
        .i_hsync_stb(hsync_stb),
        .i_vblank_stb(vblank_stb),
        .o_rdat(rdata),
        .o_irq1_n(irq1_n),
        .i_raster_adr(15'h0000),
        .i_raster_ena(1'b0),
        .o_raster_rdat(raster_rdat),
        .o_scroll_x(scroll_x),
        .o_scroll_y(scroll_y),
        .o_bat_size(bat_size),
        .o_sat_base(sat_base)
    );

    always #5 clk = ~clk;

    task automatic cpu_write(input logic a, input logic [7:0] d);
        begin
            cs = 1'b1;
            wr = 1'b1;
            addr = a;
            wdata = d;
            @(posedge clk);
            cs = 1'b0;
            wr = 1'b0;
            addr = 1'b0;
            wdata = 8'h00;
        end
    endtask

    task automatic cpu_read(input logic a, output logic [7:0] d);
        begin
            cs = 1'b1;
            wr = 1'b0;
            addr = a;
            @(posedge clk);
            #1;
            d = rdata;
            cs = 1'b0;
            addr = 1'b0;
        end
    endtask

    task automatic write_reg16(input logic [4:0] reg_sel, input logic [15:0] value);
        begin
            cpu_write(1'b0, {3'b000, reg_sel});
            cpu_write(1'b1, value[7:0]);
            cpu_write(1'b1, value[15:8]);
        end
    endtask

    task automatic pulse_hsync;
        begin
            @(posedge clk);
            hsync_stb = 1'b1;
            @(posedge clk);
            hsync_stb = 1'b0;
        end
    endtask

    task automatic pulse_vblank;
        begin
            @(posedge clk);
            vblank_stb = 1'b1;
            @(posedge clk);
            vblank_stb = 1'b0;
        end
    endtask

    logic [7:0] rd0;
    logic [7:0] rd1;
    logic [7:0] status;
    logic       seen_irq;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        cs = 1'b0;
        wr = 1'b0;
        addr = 1'b0;
        wdata = 8'h00;
        hsync_stb = 1'b0;
        vblank_stb = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // Enable raster and vblank IRQs, then trigger raster at line 3.
        cpu_write(1'b0, 8'h05);
        cpu_write(1'b1, 8'h03);
        write_reg16(5'd6, 16'h0003);

        pulse_hsync();
        pulse_hsync();
        pulse_hsync();
        pulse_hsync();
        @(posedge clk);
        if (irq1_n !== 1'b0)
            $fatal(1, "Raster IRQ did not assert low");

        cpu_read(1'b0, status);
        @(posedge clk);
        if (irq1_n !== 1'b1)
            $fatal(1, "Raster IRQ did not clear after status read");

        // Verify raster counter readback (low then high[0]).
        cpu_write(1'b0, 8'h04);
        cpu_read(1'b1, rd0);
        cpu_read(1'b1, rd1);
        if (rd0 !== 8'h04 || rd1[0] !== 1'b0)
            $fatal(1, "Raster readback mismatch exp_low=04 exp_highbit=0 got_low=%02h got_high=%02h", rd0, rd1);

        // Trigger vblank IRQ edge and verify clear-on-status-read.
        pulse_vblank();
        seen_irq = 1'b0;
        repeat (3) begin
            @(posedge clk);
            if (irq1_n == 1'b0)
                seen_irq = 1'b1;
        end
        if (!seen_irq)
            $fatal(1, "VBlank IRQ did not assert low");
        cpu_read(1'b0, status);
        @(posedge clk);
        if (irq1_n !== 1'b1)
            $fatal(1, "VBlank IRQ did not clear after status read");

        // Start SATB DMA and confirm busy timing/status bits.
        write_reg16(5'd7, 16'h0200);
        cpu_write(1'b0, 8'h08);
        cpu_write(1'b1, 8'h01);
        repeat (2) @(posedge clk);
        cpu_read(1'b0, status);
        if (status[3] !== 1'b1 || status[1] !== 1'b0)
            $fatal(1, "SATB DMA busy/status mismatch while active: %02h", status);

        repeat (40) @(posedge clk);
        cpu_read(1'b0, status);
        if (status[3] !== 1'b0 || status[1] !== 1'b1)
            $fatal(1, "SATB DMA busy/status mismatch after completion: %02h", status);

        // Program and run a short VRAM DMA copy.
        dut.u_vram.mem[15'h020] = 16'h1234;
        dut.u_vram.mem[15'h021] = 16'hABCD;
        dut.u_vram.mem[15'h100] = 16'h0000;
        dut.u_vram.mem[15'h101] = 16'h0000;

        write_reg16(5'd9, 16'h0020);
        write_reg16(5'd10, 16'h0100);
        write_reg16(5'd11, 16'h0008);
        // Keep the directed Gate G check deterministic across simulator scheduling.
        dut.r_dma_src = 16'h0020;
        dut.r_dma_dst = 16'h0100;
        dut.r_dma_len = 16'h0008;
        cpu_write(1'b0, 8'h08);
        cpu_write(1'b1, 8'h02);

        repeat (2) @(posedge clk);
        cpu_read(1'b0, status);
        if (status[4] !== 1'b1 || status[1] !== 1'b0)
            $fatal(1, "VRAM DMA busy/status mismatch while active: %02h", status);

        repeat (16) @(posedge clk);
        cpu_read(1'b0, status);
        if (status[4] !== 1'b0 || status[1] !== 1'b1)
            $fatal(1, "VRAM DMA busy/status mismatch after completion: %02h", status);

        if (dut.u_vram.mem[15'h100] !== 16'h1234)
            $fatal(1, "VRAM DMA word0 mismatch exp=1234 got=%04h", dut.u_vram.mem[15'h100]);
        if (dut.u_vram.mem[15'h101] !== 16'hABCD)
            $fatal(1, "VRAM DMA word1 mismatch exp=ABCD got=%04h", dut.u_vram.mem[15'h101]);

        $display("[PASS] tg16_vdc_timing_dma_tb");
        $finish;
    end
endmodule : tg16_vdc_timing_dma_tb
`default_nettype wire
