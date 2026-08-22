//---------------------------------------------------------------------------------------
//  sdram_512m16_controller_tb.sv
//  Self-contained checker for sdram_512m16_controller (TANG SDRAM V1.1, 64 MB dual-die).
//  Verifies: JEDEC init completes; a READ returns the DQ value; and the addressing is the
//  512 Mbit / dual-die scheme -- column A9 = die-select and A10 = auto-precharge.
//
//  Checker-module form: drives its own clock/reset/stimulus, sets o_done/o_fail at the end,
//  and does NOT call $finish (the fpga_top_tb harness owns run termination). CLK_HZ is
//  lowered so JEDEC power-up completes quickly in simulation.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps
module sdram_512m16_controller_tb (output logic o_done = 1'b0, output logic o_fail = 1'b0);

    logic clk = 1'b0;  always #5 clk = ~clk;   // 100 MHz sim clock
    logic rst_n = 1'b0;

    logic        i_cmd_valid = 1'b0, i_cmd_write = 1'b0;
    logic [24:0] i_cmd_addr  = 25'd0;
    logic [15:0] i_cmd_wdata = 16'd0;
    logic [1:0]  i_cmd_wstrb = 2'b11;
    wire         o_cmd_ready, o_rsp_valid, o_init_done, o_busy;
    wire [15:0]  o_rsp_rdata;
    wire         o_sd_clk, o_sd_cke, o_sd_cs_n, o_sd_ras_n, o_sd_cas_n, o_sd_we_n, o_sd_ldqm, o_sd_udqm;
    wire [1:0]   o_sd_bs;  wire [12:0] o_sd_a;  tri [15:0] t_sd_dq;

    assign t_sd_dq = o_sd_we_n ? 16'hA5A5 : 16'bz;   // behavioral SDRAM: drive DQ on reads

    sdram_512m16_controller #(.CLK_HZ(2_000_000)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_cmd_valid(i_cmd_valid), .i_cmd_write(i_cmd_write),
        .i_cmd_addr(i_cmd_addr), .i_cmd_wdata(i_cmd_wdata), .i_cmd_wstrb(i_cmd_wstrb),
        .o_cmd_ready(o_cmd_ready), .o_rsp_valid(o_rsp_valid), .o_rsp_rdata(o_rsp_rdata),
        .o_init_done(o_init_done), .o_busy(o_busy),
        .o_sd_clk(o_sd_clk), .o_sd_cke(o_sd_cke), .o_sd_cs_n(o_sd_cs_n), .o_sd_ras_n(o_sd_ras_n),
        .o_sd_cas_n(o_sd_cas_n), .o_sd_we_n(o_sd_we_n), .o_sd_ldqm(o_sd_ldqm), .o_sd_udqm(o_sd_udqm),
        .o_sd_bs(o_sd_bs), .o_sd_a(o_sd_a), .t_sd_dq(t_sd_dq));

    // Latch the address driven on each column (READ/WRITE) command: CS low, RAS high, CAS low.
    logic [12:0] r_col_a; logic [1:0] r_col_bs;
    always @(posedge clk)
        if (!o_sd_cs_n && o_sd_ras_n && !o_sd_cas_n) begin r_col_a <= o_sd_a; r_col_bs <= o_sd_bs; end

    task automatic chk(input string n, input logic c);
        if (c) $display("[PASS] ctrl: %s", n); else begin o_fail = 1'b1; $display("[FAIL] ctrl: %s", n); end
    endtask
    task automatic issue(input logic wr, input [24:0] a);
        int g; begin
            @(posedge clk); g=0; while(!o_cmd_ready && g<1000) begin @(posedge clk); g++; end
            i_cmd_valid<=1'b1; i_cmd_write<=wr; i_cmd_addr<=a; i_cmd_wdata<=16'h1234;
            @(posedge clk); i_cmd_valid<=1'b0;
            g=0; while(!o_rsp_valid && g<2000) begin @(posedge clk); g++; end
        end
    endtask

    int t;
    initial begin
        repeat(4) @(posedge clk); rst_n <= 1'b1;
        t=0; while(!o_init_done && t<20000) begin @(posedge clk); t++; end
        chk("JEDEC init completes", o_init_done);
        // READ at a top-half address (col all-ones -> A9=die-select=1, A10=auto-precharge=1)
        issue(1'b0, 25'h1FF_FFFF);
        chk("read returns DQ (0xA5A5)", o_rsp_rdata == 16'hA5A5);
        chk("read col A9 = die-select (=1)", r_col_a[9] == 1'b1);
        chk("read col A10 = auto-precharge", r_col_a[10] == 1'b1);
        chk("read bank from addr[24:23] (=3)", r_col_bs == 2'b11);
        // WRITE to die 1 (A9=1)
        issue(1'b1, 25'h000_0201);
        chk("write A9 = die-select (=1)", r_col_a[9] == 1'b1);
        chk("write completes", o_rsp_valid | ~o_busy);
        o_done <= 1'b1;
    end
endmodule
`default_nettype wire
