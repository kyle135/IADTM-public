`timescale 1ns/1ps
`default_nettype none

module nes_fpga_rom_tb;

    localparam int RUN_CYCLES = 200000;

    reg         clk;
    reg         rst_n;
    wire [3:0]  leds;
    reg  [3:0]  ckey;
    wire [3:0]  dig;
    wire [7:0]  seg;
    wire        beep;
    reg         ir;
    tri         i2c_scl;
    tri         i2c_sda;
    tri         scl;
    tri         sda;
    wire        uart_txd;
    reg         uart_rxd;
    reg         ps_clock;
    reg         ps_data;
    wire        vga_hsync;
    wire        vga_vsync;
    wire        vga_r;
    wire        vga_g;
    wire        vga_b;
    wire        lcd_rw;
    wire        lcd_rs;
    wire        lcd_en;
    wire [7:0]  lcd_d;
    wire        sd_clk;
    wire        sd_cke;
    wire        sd_cs_n;
    wire        sd_ras_n;
    wire        sd_cas_n;
    wire        sd_we_n;
    wire        sd_ldqm;
    wire        sd_udqm;
    wire [1:0]  sd_bs;
    wire [11:0] sd_a;
    tri  [15:0] sd_dq;

    int fetch_count;
    int first_fetch_addr_i;
    int hit_8000_count;
    reg [15:0] expected_reset_vector;
    reg [7:0]  rom_reset_lo_byte;
    reg [7:0]  rom_reset_hi_byte;

    fpga_top dut (
        .clk      (clk),
        .rst_n    (rst_n),
        .leds     (leds),
        .ckey     (ckey),
        .dig      (dig),
        .seg      (seg),
        .beep     (beep),
        .ir       (ir),
        .i2c_scl  (i2c_scl),
        .i2c_sda  (i2c_sda),
        .scl      (scl),
        .sda      (sda),
        .uart_txd (uart_txd),
        .uart_rxd (uart_rxd),
        .ps_clock (ps_clock),
        .ps_data  (ps_data),
        .vga_hsync(vga_hsync),
        .vga_vsync(vga_vsync),
        .vga_r    (vga_r),
        .vga_g    (vga_g),
        .vga_b    (vga_b),
        .lcd_rw   (lcd_rw),
        .lcd_rs   (lcd_rs),
        .lcd_en   (lcd_en),
        .lcd_d    (lcd_d),
        .sd_clk   (sd_clk),
        .sd_cke   (sd_cke),
        .sd_cs_n  (sd_cs_n),
        .sd_ras_n (sd_ras_n),
        .sd_cas_n (sd_cas_n),
        .sd_we_n  (sd_we_n),
        .sd_ldqm  (sd_ldqm),
        .sd_udqm  (sd_udqm),
        .sd_bs    (sd_bs),
        .sd_a     (sd_a),
        .sd_dq    (sd_dq)
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    initial begin
        fetch_count = 0;
        first_fetch_addr_i = -1;
        hit_8000_count = 0;
        expected_reset_vector = 16'h8000;
        rom_reset_lo_byte = 8'h00;
        rom_reset_hi_byte = 8'h00;

        rst_n = 1'b0;
        ckey = 4'hF;
        ir = 1'b1;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data = 1'b1;

        void'($value$plusargs("expected_reset_vector=%h", expected_reset_vector));

        // Read reset vector bytes directly from the mapper-0 PRG map function.
        rom_reset_lo_byte = dut.u_nes_cpu_map.f_prg_rom_byte(15'h7FFC);
        rom_reset_hi_byte = dut.u_nes_cpu_map.f_prg_rom_byte(15'h7FFD);

        repeat (20) @(posedge clk);
        rst_n = 1'b1;

        repeat (RUN_CYCLES) @(posedge clk);

        $display("NES ROM sim summary: fetch_count=%0d first_fetch=%04h hit_8000=%0d rom_vec_lo=%02h rom_vec_hi=%02h expected=%04h", fetch_count, first_fetch_addr_i[15:0], hit_8000_count, rom_reset_lo_byte, rom_reset_hi_byte, expected_reset_vector);

        if ((fetch_count == 0) || (first_fetch_addr_i < 0)) begin
            $fatal(1, "NES ROM sim failed: expected instruction fetch activity");
        end

        if ({rom_reset_hi_byte, rom_reset_lo_byte} !== expected_reset_vector) begin
            $fatal(1, "NES ROM sim failed: reset vector mismatch expected=%04h got=%04h", expected_reset_vector, {rom_reset_hi_byte, rom_reset_lo_byte});
        end

        if (first_fetch_addr_i[15:0] !== expected_reset_vector) begin
            $fatal(1, "NES ROM sim failed: first opcode fetch addr mismatch expected=%04h got=%04h", expected_reset_vector, first_fetch_addr_i[15:0]);
        end

        if (hit_8000_count == 0) begin
            $fatal(1, "NES ROM sim failed: expected at least one opcode fetch at $8000");
        end

        $display("PASS: NES ROM simulation read reset vector and reached expected entry point");
        $finish;
    end

    always @(posedge dut.w_cpu_clk) begin
        if (dut.w_cpu_sync) begin
            fetch_count = fetch_count + 1;

            if (first_fetch_addr_i < 0) begin
                first_fetch_addr_i = dut.w_cpu_adr;
            end
            if (dut.w_cpu_adr == 16'h8000)
                hit_8000_count = hit_8000_count + 1;

            if (fetch_count < 16) begin
                $display("FETCH[%0d] adr=%04h data=%02h rdwr_n=%0b", fetch_count, dut.w_cpu_adr, dut.w_cpu_dat_i, dut.w_cpu_rd_wr_n);
            end
        end
    end

endmodule

`default_nettype wire
