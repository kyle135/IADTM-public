`timescale 1ns/1ps
`default_nettype none

module sms_fpga_top_tb;

    string vcd_path;
    int    vcd_depth;
    bit    vcd_enable;

    logic        clk;
    logic        rstn;
    wire [3:0]   leds;
    logic [3:0]  ckey;
    wire [3:0]   dig;
    wire [7:0]   seg;
    wire         beep;
    logic        ir;
    tri          i2c_scl;
    tri          i2c_sda;
    tri          scl;
    tri          sda;
    wire         uart_txd;
    logic        uart_rxd;
    logic        ps_clock;
    logic        ps_data;
    wire         vga_hsync;
    wire         vga_vsync;
    wire         vga_r;
    wire         vga_g;
    wire         vga_b;
    wire         lcd_rw;
    wire         lcd_rs;
    wire         lcd_en;
    wire [7:0]   lcd_d;
    wire         sd_clk;
    wire         sd_cke;
    wire         sd_cs_n;
    wire         sd_ras_n;
    wire         sd_cas_n;
    wire         sd_we_n;
    wire         sd_ldqm;
    wire         sd_udqm;
    wire [1:0]   sd_bs;
    wire [11:0]  sd_a;
    tri [15:0]   sd_dq;

    sms_fpga_top dut
    (
        .i_clk       (clk),
        .i_rstn      (rstn),
        .o_leds      (leds),
        .i_ckey      (ckey),
        .o_dig       (dig),
        .o_seg       (seg),
        .o_beep      (beep),
        .i_ir        (ir),
        .t_i2c_scl   (i2c_scl),
        .t_i2c_sda   (i2c_sda),
        .t_scl       (scl),
        .t_sda       (sda),
        .o_uart_txd  (uart_txd),
        .i_uart_rxd  (uart_rxd),
        .i_ps_clock  (ps_clock),
        .i_ps_data   (ps_data),
        .o_vga_hsync (vga_hsync),
        .o_vga_vsync (vga_vsync),
        .o_vga_r     (vga_r),
        .o_vga_g     (vga_g),
        .o_vga_b     (vga_b),
        .o_lcd_rw    (lcd_rw),
        .o_lcd_rs    (lcd_rs),
        .o_lcd_en    (lcd_en),
        .o_lcd_d     (lcd_d),
        .o_sd_clk    (sd_clk),
        .o_sd_cke    (sd_cke),
        .o_sd_cs_n   (sd_cs_n),
        .o_sd_ras_n  (sd_ras_n),
        .o_sd_cas_n  (sd_cas_n),
        .o_sd_we_n   (sd_we_n),
        .o_sd_ldqm   (sd_ldqm),
        .o_sd_udqm   (sd_udqm),
        .o_sd_bs     (sd_bs),
        .o_sd_a      (sd_a),
        .t_sd_dq     (sd_dq)
    );

    always #10 clk = ~clk;

    initial begin : VCD_SETUP
        vcd_enable = $test$plusargs("vcd");
        if ($value$plusargs("vcdfile=%s", vcd_path))
            vcd_enable = 1'b1;

        if (vcd_enable) begin
            if (vcd_path == "")
                vcd_path = "sms_fpga_top_tb.vcd";
            if (!$value$plusargs("vcddepth=%d", vcd_depth))
                vcd_depth = 0;
            $display("INFO: VCD enabled file=%0s depth=%0d", vcd_path, vcd_depth);
            $dumpfile(vcd_path);
            $dumpvars(vcd_depth, sms_fpga_top_tb);
        end
    end

    initial begin : STIMULUS
        int cyc;
        int sim_cycles;
        bit seen_fetch_0000;
        bit seen_fetch_0001;
        bit prev_hsync;
        bit prev_vsync;
        int hsync_edges;
        int vsync_edges;

        clk      = 1'b0;
        rstn     = 1'b0;
        ckey     = 4'hF;
        ir       = 1'b0;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data  = 1'b1;
        seen_fetch_0000 = 1'b0;
        seen_fetch_0001 = 1'b0;
        prev_hsync = 1'b0;
        prev_vsync = 1'b0;
        hsync_edges = 0;
        vsync_edges = 0;

        sim_cycles = 600000;
        void'($value$plusargs("sim_cycles=%d", sim_cycles));

        repeat (20) @(posedge clk);
        rstn = 1'b1;
        prev_hsync = vga_hsync;
        prev_vsync = vga_vsync;

        for (cyc = 0; cyc < sim_cycles; cyc = cyc + 1) begin
            @(posedge clk);

            if (vga_hsync != prev_hsync) begin
                hsync_edges = hsync_edges + 1;
                prev_hsync = vga_hsync;
            end
            if (vga_vsync != prev_vsync) begin
                vsync_edges = vsync_edges + 1;
                prev_vsync = vga_vsync;
            end

            if ((dut.w_cpu_mreq_n == 1'b0) && (dut.w_cpu_rd_n == 1'b0)) begin
                if (dut.w_cpu_adr == 16'h0000) begin
                    seen_fetch_0000 = 1'b1;
                    $display("INFO: ROM fetch 0x0000 -> 0x%02h", dut.w_cpu_dat_i);
                end

                if (dut.w_cpu_adr == 16'h0001) begin
                    seen_fetch_0001 = 1'b1;
                    $display("INFO: ROM fetch 0x0001 -> 0x%02h", dut.w_cpu_dat_i);
                end
            end
        end

        if (!(seen_fetch_0000 && seen_fetch_0001)) begin
            $fatal(1, "FAIL: Timed out waiting for ROM fetch at 0x0000/0x0001.");
        end

        $display("INFO: sim_cycles=%0d hsync_edges=%0d vsync_edges=%0d", sim_cycles, hsync_edges, vsync_edges);
        if ((hsync_edges == 0) || (vsync_edges == 0)) begin
            $fatal(1, "FAIL: Video outputs did not toggle as expected.");
        end

        $display("PASS: ROM fetch observed and video outputs toggled.");

        $finish;
    end

endmodule : sms_fpga_top_tb

`default_nettype wire
