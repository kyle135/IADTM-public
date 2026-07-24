//---------------------------------------------------------------------------------------
//  apb_sdram_cdc_tb.sv
//  Self-contained checker for apb_sdram in SD_ASYNC mode (SDRAM #2 config): the APB
//  register file runs at 20 MHz while the sdram_512m16_controller runs at 50 MHz, crossing
//  the toggle-handshake CDC. Verifies the crossing both ways: init status (50->20), a
//  WRITE command (20->50, completes), and a READ (20->50, data returned 50->20).
//
//  Checker-module form: own clocks/reset/stimulus, sets o_done/o_fail, no $finish.
//  CLK_HZ is lowered so JEDEC init is quick; the 20:50 asymmetric ratio is preserved.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module apb_sdram_cdc_tb (output logic o_done = 1'b0, output logic o_fail = 1'b0);

    logic pclk  = 1'b0;  always #25 pclk  = ~pclk;   // 20 MHz APB
    logic sdclk = 1'b0;  always #10 sdclk = ~sdclk;   // 50 MHz SDRAM (asymmetric, independent)
    logic presetn = 1'b0;

    logic [7:0]  paddr;  logic [2:0] pprot = 3'b0;  logic [7:0] pselx;
    logic        penable, pwrite;  logic [31:0] pwdata;  logic [3:0] pstrb = 4'hF;
    wire         pready;  wire [31:0] prdata;  wire pslverr;
    wire o_sd_clk,o_sd_cke,o_sd_cs_n,o_sd_ras_n,o_sd_cas_n,o_sd_we_n,o_sd_ldqm,o_sd_udqm;
    wire [1:0] o_sd_bs; wire [12:0] o_sd_a; tri [15:0] io_sd_dq;

    assign io_sd_dq = o_sd_we_n ? 16'hBEEF : 16'bz;   // behavioral SDRAM: drive DQ on reads

    apb_sdram #(.CLK_HZ(2_000_000), .D(32), .A(8), .O(8), .I(7),
                .SD_512M16(1'b1), .SD_ASYNC(1'b1), .SD_ADDR_BITS(13)) dut (
        .i_pclk(pclk), .i_presetn(presetn), .i_sdclk(sdclk),
        .i_paddr(paddr), .i_pprot(pprot), .i_pselx(pselx), .i_penable(penable),
        .i_pwrite(pwrite), .i_pwdata(pwdata), .i_pstrb(pstrb),
        .o_pready(pready), .o_prdata(prdata), .o_pslverr(pslverr),
        .o_sd_clk(o_sd_clk),.o_sd_cke(o_sd_cke),.o_sd_cs_n(o_sd_cs_n),.o_sd_ras_n(o_sd_ras_n),
        .o_sd_cas_n(o_sd_cas_n),.o_sd_we_n(o_sd_we_n),.o_sd_ldqm(o_sd_ldqm),.o_sd_udqm(o_sd_udqm),
        .o_sd_bs(o_sd_bs),.o_sd_a(o_sd_a),.io_sd_dq(io_sd_dq));

    localparam [7:0] STATUS='h04, CTRL='h08, ADDR='h0C, WDATA='h10, WSTRB='h14, RDATA='h18;

    task automatic apb_wr(input [7:0] a, input [31:0] d);
        begin
            @(posedge pclk); paddr<=a; pwdata<=d; pwrite<=1'b1; pselx<=8'h80; penable<=1'b0;
            @(posedge pclk); penable<=1'b1;
            @(posedge pclk); penable<=1'b0; pselx<=8'h00; pwrite<=1'b0;
        end
    endtask
    task automatic apb_rd(input [7:0] a, output [31:0] d);
        begin
            @(posedge pclk); paddr<=a; pwrite<=1'b0; pselx<=8'h80; penable<=1'b0;
            @(posedge pclk); penable<=1'b1;
            @(posedge pclk); d = prdata; penable<=1'b0; pselx<=8'h00;
        end
    endtask
    task automatic chk(input string n, input logic c);
        if (c) $display("[PASS] cdc: %s", n); else begin o_fail = 1'b1; $display("[FAIL] cdc: %s", n); end
    endtask

    logic [31:0] v; int t;
    initial begin
        paddr=0; pselx=0; penable=0; pwrite=0; pwdata=0;
        repeat(4) @(posedge pclk); presetn <= 1'b1;
        // init_done crosses 50 -> 20 (status sync)
        t=0; do begin apb_rd(STATUS,v); t++; end while(!v[0] && t<5000);
        chk("init_done via CDC status sync", v[0]);
        // WRITE crosses 20 -> 50 and completes (cmd_pending returns to 0)
        apb_wr(ADDR,32'h0001234); apb_wr(WDATA,32'h0000_1234); apb_wr(WSTRB,32'h3); apb_wr(CTRL,32'h3);
        t=0; do begin apb_rd(STATUS,v); t++; end while(v[3] && t<5000);
        chk("write completes across CDC (cmd_pending cleared)", !v[3]);
        // READ crosses 20 -> 50; captured data returns 50 -> 20
        apb_wr(ADDR,32'h0000ABC); apb_wr(CTRL,32'h1);
        t=0; do begin apb_rd(STATUS,v); t++; end while(v[3] && t<5000);
        chk("read completes across CDC (cmd_pending cleared)", !v[3]);
        apb_rd(RDATA,v);
        chk("read data returned across CDC (=0xBEEF)", v[15:0]==16'hBEEF);
        o_done <= 1'b1;
    end
endmodule
`default_nettype wire
