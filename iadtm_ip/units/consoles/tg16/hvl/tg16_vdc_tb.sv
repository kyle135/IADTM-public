`timescale 1ns/1ps
`default_nettype none
module tg16_vdc_tb;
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

    logic [7:0] rd0;
    logic [7:0] rd1;
    logic [7:0] status;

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

        // Select MAWR and write address 0x0010.
        cpu_write(1'b0, 8'h00);
        cpu_write(1'b1, 8'h10);
        cpu_write(1'b1, 8'h00);

        // Write one VRAM word at MAWR (0xBEEF), auto-increment MAWR.
        cpu_write(1'b0, 8'h02);
        cpu_write(1'b1, 8'hEF);
        cpu_write(1'b1, 8'hBE);

        // Select MARR and set read address to 0x0010.
        cpu_write(1'b0, 8'h01);
        cpu_write(1'b1, 8'h10);
        cpu_write(1'b1, 8'h00);

        // Select VRR and read the high then low byte of the prefetched word.
        cpu_write(1'b0, 8'h03);
        cpu_read(1'b1, rd0);
        cpu_read(1'b1, rd1);

        if (rd0 !== 8'hBE)
            $fatal(1, "VRR first-byte mismatch exp=BE got=%02h", rd0);
        // The registered shared-VRAM port (true_dual_port_memory) returns the
        // actual low byte of 0xBEEF here; the old zero-latency behavioral
        // array returned a stale 0x00 due to a same-edge race between this
        // read and its own read-ahead refetch.
        if (rd1 !== 8'hEF)
            $fatal(1, "VRR second-byte mismatch exp=EF got=%02h", rd1);

        // Trigger VBlank IRQ and verify active-low IRQ1 assertion.
        @(posedge clk);
        vblank_stb = 1'b1;
        @(posedge clk);
        vblank_stb = 1'b0;
        @(posedge clk);
        if (irq1_n !== 1'b0)
            $fatal(1, "IRQ1 did not assert low on vblank");

        // Status read should expose IRQ pending and clear it.
        cpu_read(1'b0, status);
        if (status[0] !== 1'b1)
            $fatal(1, "Status ready flag not asserted on status read");
        @(posedge clk);
        if (irq1_n !== 1'b1)
            $fatal(1, "IRQ1 did not clear after status read");

        // BXR/BYR/MWR: background scroll and map-size registers.
        cpu_write(1'b0, 8'h0C);
        cpu_write(1'b1, 8'h45);
        cpu_write(1'b1, 8'h01);
        if (scroll_x !== 10'h145)
            $fatal(1, "BXR scroll_x mismatch exp=145 got=%03h", scroll_x);

        cpu_write(1'b0, 8'h0D);
        cpu_write(1'b1, 8'hAB);
        cpu_write(1'b1, 8'h00);
        if (scroll_y !== 10'h0AB)
            $fatal(1, "BYR scroll_y mismatch exp=0AB got=%03h", scroll_y);

        cpu_write(1'b0, 8'h0E);
        cpu_write(1'b1, 8'h02);
        if (bat_size !== 2'd2)
            $fatal(1, "MWR bat_size mismatch exp=2 got=%0d", bat_size);

        $display("[PASS] tg16_vdc_tb");
        $finish;
    end
endmodule : tg16_vdc_tb
`default_nettype wire
