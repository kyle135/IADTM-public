//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        jtag_mem_tb.sv
//  Module:      jtag_mem_tb
//  Description:
//      The whole memory port (hdl/qk7_ddr3_hp.sv) on the DDR3 controller's model with
//      random timing (ddr3_mig_model.sv), its JTAG side driven from outside: hvl/
//      jtag_mem_test.tcl runs this simulation as a child process, puts itself in place of
//      Vivado's JTAG commands and calls the procedures of tcl/jtag_mem.tcl, so the script
//      and the hardware are tested against each other. Both HP ports are kept busy
//      meanwhile by qk7_axi_traffic, each in its own 64 KB.
//      Its own commands, besides jtag_pipe.svh's:
//        M         the controller's reset ends (it calibrates)
//        R         the HP ports' traffic starts
//        P <adr>   look at a byte of the DDR3 behind the port's back
//        G <hex>   set the console's i_gpio, look at its o_gpio
//      At the end it prints PASS or FAIL for the ports and the controller's rules.
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module jtag_mem_tb;
    logic        clk = 1'b0, clk200 = 1'b0, mig_rst_n = 1'b0, run = 1'b0;
    always #8.75 clk = ~clk;                    // 57.14 MHz
    always #2.5  clk200 = ~clk200;
    logic [63:0] gpio_i = '0;
    wire  [63:0] gpio_o;
    wire         up, err;
    wire  [15:0] dq;
    wire  [1:0]  dqs_p, dqs_n;
    wire  [1:0]  idle;

    wire [31:0] araddr [2], awaddr [2];
    wire [5:0]  arid [2], rid [2], awid [2], wid [2], bid [2];
    wire [3:0]  arlen [2], awlen [2];
    wire [1:0]  arsize [2], arburst [2], rresp [2], awsize [2], awburst [2], bresp [2];
    wire        arvalid [2], arready [2], rlast [2], rvalid [2], rready [2];
    wire        awvalid [2], awready [2], wlast [2], wvalid [2], wready [2], bvalid [2], bready [2];
    wire [63:0] rdata [2], wdata [2];
    wire [7:0]  wstrb [2];
    genvar g;
    for (g = 0; g < 2; g++) begin : GEN_T
        qk7_axi_traffic #(.BASE(g == 0 ? 32'h0180_0000 : 32'h1C00_0000)) u_t
        (   .i_clk(clk), .i_rst_n(up), .i_run(run), .o_idle(idle[g]),
            .o_araddr(araddr[g]), .o_arid(arid[g]), .o_arlen(arlen[g]), .o_arsize(arsize[g]),
            .o_arburst(arburst[g]), .o_arvalid(arvalid[g]), .i_arready(arready[g]),
            .i_rdata(rdata[g]), .i_rid(rid[g]), .i_rresp(rresp[g]), .i_rlast(rlast[g]),
            .i_rvalid(rvalid[g]), .o_rready(rready[g]),
            .o_awaddr(awaddr[g]), .o_awid(awid[g]), .o_awlen(awlen[g]), .o_awsize(awsize[g]),
            .o_awburst(awburst[g]), .o_awvalid(awvalid[g]), .i_awready(awready[g]),
            .o_wdata(wdata[g]), .o_wid(wid[g]), .o_wstrb(wstrb[g]), .o_wlast(wlast[g]),
            .o_wvalid(wvalid[g]), .i_wready(wready[g]),
            .i_bid(bid[g]), .i_bresp(bresp[g]), .i_bvalid(bvalid[g]), .o_bready(bready[g]));
    end

    qk7_ddr3_hp u_port
    (   .i_aclk(clk),
        .i_hp0_araddr(araddr[0]), .i_hp0_arid(arid[0]), .i_hp0_arlen(arlen[0]),
        .i_hp0_arsize(arsize[0]), .i_hp0_arburst(arburst[0]), .i_hp0_arvalid(arvalid[0]),
        .o_hp0_arready(arready[0]), .o_hp0_rdata(rdata[0]), .o_hp0_rid(rid[0]),
        .o_hp0_rresp(rresp[0]), .o_hp0_rlast(rlast[0]), .o_hp0_rvalid(rvalid[0]),
        .i_hp0_rready(rready[0]), .i_hp0_awaddr(awaddr[0]), .i_hp0_awid(awid[0]),
        .i_hp0_awlen(awlen[0]), .i_hp0_awsize(awsize[0]), .i_hp0_awburst(awburst[0]),
        .i_hp0_awvalid(awvalid[0]), .o_hp0_awready(awready[0]), .i_hp0_wdata(wdata[0]),
        .i_hp0_wid(wid[0]), .i_hp0_wstrb(wstrb[0]), .i_hp0_wlast(wlast[0]),
        .i_hp0_wvalid(wvalid[0]), .o_hp0_wready(wready[0]), .o_hp0_bid(bid[0]),
        .o_hp0_bresp(bresp[0]), .o_hp0_bvalid(bvalid[0]), .i_hp0_bready(bready[0]),
        .i_hp1_araddr(araddr[1]), .i_hp1_arid(arid[1]), .i_hp1_arlen(arlen[1]),
        .i_hp1_arsize(arsize[1]), .i_hp1_arburst(arburst[1]), .i_hp1_arvalid(arvalid[1]),
        .o_hp1_arready(arready[1]), .o_hp1_rdata(rdata[1]), .o_hp1_rid(rid[1]),
        .o_hp1_rresp(rresp[1]), .o_hp1_rlast(rlast[1]), .o_hp1_rvalid(rvalid[1]),
        .i_hp1_rready(rready[1]), .i_hp1_awaddr(awaddr[1]), .i_hp1_awid(awid[1]),
        .i_hp1_awlen(awlen[1]), .i_hp1_awsize(awsize[1]), .i_hp1_awburst(awburst[1]),
        .i_hp1_awvalid(awvalid[1]), .o_hp1_awready(awready[1]), .i_hp1_wdata(wdata[1]),
        .i_hp1_wid(wid[1]), .i_hp1_wstrb(wstrb[1]), .i_hp1_wlast(wlast[1]),
        .i_hp1_wvalid(wvalid[1]), .o_hp1_wready(wready[1]), .o_hp1_bid(bid[1]),
        .o_hp1_bresp(bresp[1]), .o_hp1_bvalid(bvalid[1]), .i_hp1_bready(bready[1]),
        // No third port
        .i_hp2_araddr(32'd0), .i_hp2_arid(6'd0), .i_hp2_arlen(4'd0),
        .i_hp2_arsize(2'b11), .i_hp2_arburst(2'b01), .i_hp2_arvalid(1'b0),
        .o_hp2_arready(), .o_hp2_rdata(), .o_hp2_rid(), .o_hp2_rresp(), .o_hp2_rlast(),
        .o_hp2_rvalid(), .i_hp2_rready(1'b1), .i_hp2_awaddr(32'd0), .i_hp2_awid(6'd0),
        .i_hp2_awlen(4'd0), .i_hp2_awsize(2'b11), .i_hp2_awburst(2'b01), .i_hp2_awvalid(1'b0),
        .o_hp2_awready(), .i_hp2_wdata(64'd0), .i_hp2_wid(6'd0), .i_hp2_wstrb(8'd0),
        .i_hp2_wlast(1'b0), .i_hp2_wvalid(1'b0), .o_hp2_wready(), .o_hp2_bid(),
        .o_hp2_bresp(), .o_hp2_bvalid(), .i_hp2_bready(1'b1),
        .o_fclk_resetn(up), .i_gpio(gpio_i), .o_gpio(gpio_o),
        .i_clk_200(clk200), .i_mig_rst_n(mig_rst_n), .o_err(err),
        .ddr3_dq(dq), .ddr3_dqs_p(dqs_p), .ddr3_dqs_n(dqs_n), .ddr3_addr(), .ddr3_ba(),
        .ddr3_ras_n(), .ddr3_cas_n(), .ddr3_we_n(), .ddr3_reset_n(), .ddr3_ck_p(),
        .ddr3_ck_n(), .ddr3_cke(), .ddr3_dm(), .ddr3_odt());

    `define JTAG_BSCAN u_port.u_jtag_mem.u_bscan
    `include "jtag_pipe.svh"
    int n, errors;
    task automatic other(input string what, output logic [63:0] answer);
        automatic logic [31:0] adr;
        answer = '0;
        case (what)
            "M": mig_rst_n = 1'b1;
            "R": run = 1'b1;
            "G": begin n = $fscanf(pipe_fd, "%h", gpio_i); answer = gpio_o; end
            "P": begin
                n = $fscanf(pipe_fd, "%h", adr);
                answer = 64'(u_port.u_ddr3_mig.mem[adr[27:4]][8 * adr[3:0] +: 8]);
            end
            default: $display("FAIL: jtag_mem_tb: what is %s?", what);
        endcase
    endtask

    initial begin
        jtag_pipe();
        run = 1'b0;
        n = 0;
        while (idle != 2'b11 && n < 100) begin #1us; n++; end
        errors = GEN_T[0].u_t.errors + GEN_T[1].u_t.errors + u_port.u_ddr3_mig.errors
               + (idle != 2'b11 ? 1 : 0) + (err ? 1 : 0);
        $display("%s: jtag_mem_tb: the ports meanwhile: %0d and %0d reads, %0d and %0d writes; %0d faults",
                 errors == 0 ? "PASS" : "FAIL", GEN_T[0].u_t.n_rd, GEN_T[1].u_t.n_rd,
                 GEN_T[0].u_t.n_wr, GEN_T[1].u_t.n_wr, errors);
        $finish;
    end
endmodule : jtag_mem_tb
`default_nettype wire
