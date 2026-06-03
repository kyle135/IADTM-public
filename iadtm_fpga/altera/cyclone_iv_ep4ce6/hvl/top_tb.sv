`timescale 1ns/1ps
`default_nettype none

module top_tb;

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

    fpga_top dut (
        .clk       ( clk       ),
        .rst_n     ( rst_n     ),
        .leds      ( leds      ),
        .ckey      ( ckey      ),
        .dig       ( dig       ),
        .seg       ( seg       ),
        .beep      ( beep      ),
        .ir        ( ir        ),
        .i2c_scl   ( i2c_scl   ),
        .i2c_sda   ( i2c_sda   ),
        .scl       ( scl       ),
        .sda       ( sda       ),
        .uart_txd  ( uart_txd  ),
        .uart_rxd  ( uart_rxd  ),
        .ps_clock  ( ps_clock  ),
        .ps_data   ( ps_data   ),
        .vga_hsync ( vga_hsync ),
        .vga_vsync ( vga_vsync ),
        .vga_r     ( vga_r     ),
        .vga_g     ( vga_g     ),
        .vga_b     ( vga_b     ),
        .lcd_rw    ( lcd_rw    ),
        .lcd_rs    ( lcd_rs    ),
        .lcd_en    ( lcd_en    ),
        .lcd_d     ( lcd_d     ),
        .sd_clk    ( sd_clk    ),
        .sd_cke    ( sd_cke    ),
        .sd_cs_n   ( sd_cs_n   ),
        .sd_ras_n  ( sd_ras_n  ),
        .sd_cas_n  ( sd_cas_n  ),
        .sd_we_n   ( sd_we_n   ),
        .sd_ldqm   ( sd_ldqm   ),
        .sd_udqm   ( sd_udqm   ),
        .sd_bs     ( sd_bs     ),
        .sd_a      ( sd_a      ),
        .sd_dq     ( sd_dq     )
    );

    initial begin
        clk = 1'b0;
        forever #10 clk = ~clk;
    end

    task automatic drv_idle;
        begin
            force dut.w_cpu_i_HSEL   = 1'b0;
            force dut.w_cpu_i_HWRITE = 1'b0;
            force dut.w_cpu_i_HTRANS = 2'b00;
            force dut.w_cpu_i_HSIZE  = 3'b010;
            force dut.w_cpu_i_HADDR  = 32'd0;
            force dut.w_cpu_i_HWDATA = 32'd0;

            force dut.w_cpu_d_HSEL   = 1'b0;
            force dut.w_cpu_d_HWRITE = 1'b0;
            force dut.w_cpu_d_HTRANS = 2'b00;
            force dut.w_cpu_d_HSIZE  = 3'b010;
            force dut.w_cpu_d_HADDR  = 32'd0;
            force dut.w_cpu_d_HWDATA = 32'd0;
        end
    endtask

    task automatic issue_i_read(input [31:0] addr, input [2:0] hsize);
        begin
            force dut.w_cpu_i_HSEL   = 1'b1;
            force dut.w_cpu_i_HWRITE = 1'b0;
            force dut.w_cpu_i_HTRANS = 2'b10;
            force dut.w_cpu_i_HSIZE  = hsize;
            force dut.w_cpu_i_HADDR  = addr;
            force dut.w_cpu_i_HWDATA = 32'd0;
        end
    endtask

    task automatic issue_d_read(input [31:0] addr, input [2:0] hsize);
        begin
            force dut.w_cpu_d_HSEL   = 1'b1;
            force dut.w_cpu_d_HWRITE = 1'b0;
            force dut.w_cpu_d_HTRANS = 2'b10;
            force dut.w_cpu_d_HSIZE  = hsize;
            force dut.w_cpu_d_HADDR  = addr;
            force dut.w_cpu_d_HWDATA = 32'd0;
        end
    endtask

    task automatic issue_d_write(input [31:0] addr, input [2:0] hsize, input [31:0] wdata);
        begin
            force dut.w_cpu_d_HSEL   = 1'b1;
            force dut.w_cpu_d_HWRITE = 1'b1;
            force dut.w_cpu_d_HTRANS = 2'b10;
            force dut.w_cpu_d_HSIZE  = hsize;
            force dut.w_cpu_d_HADDR  = addr;
            force dut.w_cpu_d_HWDATA = wdata;
        end
    endtask

    task automatic clear_i_req;
        begin
            force dut.w_cpu_i_HSEL   = 1'b0;
            force dut.w_cpu_i_HTRANS = 2'b00;
        end
    endtask

    task automatic clear_d_req;
        begin
            force dut.w_cpu_d_HSEL   = 1'b0;
            force dut.w_cpu_d_HTRANS = 2'b00;
        end
    endtask

    task automatic wait_cmd_and_respond(input [15:0] rdata);
        begin
            wait (dut.r_sdram_cmd_valid == 1'b1);
            @(posedge dut.w_cpu_clk);
            force dut.w_sdram_rsp_rdata = rdata;
            force dut.w_sdram_rsp_valid = 1'b1;
            @(posedge dut.w_cpu_clk);
            force dut.w_sdram_rsp_valid = 1'b0;
        end
    endtask

    task automatic expect_eq32(input [255:0] label, input [31:0] got, input [31:0] exp);
        begin
            if (got !== exp) begin
                $error("%0s failed: got=0x%08h exp=0x%08h", label, got, exp);
                $fatal(1);
            end
            else begin
                $display("PASS: %0s = 0x%08h", label, got);
            end
        end
    endtask

    initial begin
        ckey     = 4'hF;
        ir       = 1'b1;
        uart_rxd = 1'b1;
        ps_clock = 1'b1;
        ps_data  = 1'b1;

        rst_n = 1'b0;
        drv_idle();

        force dut.w_sdram_cmd_ready = 1'b1;
        force dut.w_sdram_rsp_valid = 1'b0;
        force dut.w_sdram_rsp_rdata = 16'h0000;

        repeat (8) @(posedge clk);
        rst_n = 1'b1;
        repeat (8) @(posedge clk);

        // Test 1: contention i_ vs d_ on same cycle -> i_ must win first.
        issue_i_read(32'h0000_1000, 3'b010);
        issue_d_read(32'h0000_2000, 3'b010);
        @(posedge dut.w_cpu_clk);

        if (dut.r_sdram_owner_is_i !== 1'b1) begin
            $error("Arbitration failed: instruction port did not win contention");
            $fatal(1);
        end

        wait_cmd_and_respond(16'hAA55);
        wait_cmd_and_respond(16'h55AA);
        wait (dut.r_sdram_done_i == 1'b1);
        expect_eq32("i_read_word", dut.w_i_HRDATA_mux, 32'h55AA_AA55);

        clear_i_req();
        wait_cmd_and_respond(16'h1111);
        wait_cmd_and_respond(16'h2222);
        wait (dut.r_sdram_done_d == 1'b1);
        expect_eq32("d_read_word_after_i", dut.w_d_HRDATA, 32'h2222_1111);
        clear_d_req();

        // Test 2: HSIZE write lane mapping (byte @ lane3, halfword @ upper).
        issue_d_write(32'h0000_0003, 3'b000, 32'hA1B2_C3D4);
        @(posedge dut.w_cpu_clk);
        wait (dut.r_sdram_cmd_valid == 1'b1);
        expect_eq32("byte_cmd_addr", {8'd0, dut.r_sdram_cmd_addr}, 32'h0000_0001);
        expect_eq32("byte_cmd_wdata", {16'd0, dut.r_sdram_cmd_wdata}, 32'h0000_A100);
        expect_eq32("byte_cmd_wstrb", {30'd0, dut.r_sdram_cmd_wstrb}, 32'h0000_0002);
        wait_cmd_and_respond(16'h0000);
        wait (dut.r_sdram_done_d == 1'b1);
        clear_d_req();

        issue_d_write(32'h0000_0002, 3'b001, 32'hBEEF_1234);
        @(posedge dut.w_cpu_clk);
        wait (dut.r_sdram_cmd_valid == 1'b1);
        expect_eq32("half_cmd_addr", {8'd0, dut.r_sdram_cmd_addr}, 32'h0000_0001);
        expect_eq32("half_cmd_wdata", {16'd0, dut.r_sdram_cmd_wdata}, 32'h0000_BEEF);
        expect_eq32("half_cmd_wstrb", {30'd0, dut.r_sdram_cmd_wstrb}, 32'h0000_0003);
        wait_cmd_and_respond(16'h0000);
        wait (dut.r_sdram_done_d == 1'b1);
        clear_d_req();

        // Test 3: HSIZE read masking/alignment for byte and halfword.
        issue_d_read(32'h0000_0002, 3'b000);
        @(posedge dut.w_cpu_clk);
        wait_cmd_and_respond(16'hABCD);
        wait (dut.r_sdram_done_d == 1'b1);
        expect_eq32("byte_read_lane2_mask", dut.w_d_HRDATA, 32'h00CD_0000);
        clear_d_req();

        issue_d_read(32'h0000_0002, 3'b001);
        @(posedge dut.w_cpu_clk);
        wait_cmd_and_respond(16'hBEEF);
        wait (dut.r_sdram_done_d == 1'b1);
        expect_eq32("half_read_upper_mask", dut.w_d_HRDATA, 32'hBEEF_0000);
        clear_d_req();

        $display("All directed SDRAM arbitration/HSIZE tests passed.");
        #100;
        $finish;
        end

    endmodule : top_tb
    `default_nettype wire
