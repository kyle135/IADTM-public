//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ss_axi_ddr_model.sv
//  Module:      ss_axi_ddr_model
//  Description:
//      For simulation only (Saturn Gate 3 step 4, doc/SS_GATE3.md): an AXI3 slave of 64
//      bits standing for the Zynq PS DDR behind S_AXI_HP0, with a set latency:
//        RLAT    clocks from a read's address handshake to its first beat (1 or more)
//        RGAP    clocks from one beat of a burst to the next (1 or more)
//        WLAT    clocks from a write's later handshake (AW or W) to its response (2 or
//                more)
//        JITTER  0 to JITTER more clocks on each of those, at random
//      Each counts clocks between the edges at which the master sees the handshakes,
//      as syn/ss_hp0_probe.sv measures them on the board (hvl/ss_hp0_probe_tb.sv checks
//      that the two agree), so a board measurement goes here as it is. The address
//      handshakes take 1 clock.
//      +DDR_RLAT=, +DDR_RGAP=, +DDR_WLAT= and +DDR_JITTER= override the parameters.
//      One read and one write at a time, each channel on its own. It holds BYTES bytes
//      from BASE (mem[], byte-addressed; a bench preloads it) and checks what the PS's
//      port needs: 8-byte beats, INCR, an aligned address, a burst inside its 4 KB, WLAST
//      on single-beat writes. Out of range answers SLVERR and counts in n_bad.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_axi_ddr_model
#(  parameter logic [31:0] BASE   = 32'h0200_0000,
    parameter int          BYTES  = 4 << 20,
    parameter int          RLAT   = 20,
    parameter int          RGAP   = 0,
    parameter int          WLAT   = 10,
    parameter int          JITTER = 0
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire  [31:0]   i_araddr,
    input  wire  [5:0]    i_arid,
    input  wire  [3:0]    i_arlen,
    input  wire  [1:0]    i_arsize,
    input  wire  [1:0]    i_arburst,
    input  wire           i_arvalid,
    output logic          o_arready,
    output logic [63:0]   o_rdata,
    output logic [5:0]    o_rid,
    output logic [1:0]    o_rresp,
    output logic          o_rlast,
    output logic          o_rvalid,
    input  wire           i_rready,
    input  wire  [31:0]   i_awaddr,
    input  wire  [5:0]    i_awid,
    input  wire  [3:0]    i_awlen,
    input  wire  [1:0]    i_awsize,
    input  wire  [1:0]    i_awburst,
    input  wire           i_awvalid,
    output logic          o_awready,
    input  wire  [63:0]   i_wdata,
    input  wire  [5:0]    i_wid,
    input  wire  [7:0]    i_wstrb,
    input  wire           i_wlast,
    input  wire           i_wvalid,
    output logic          o_wready,
    output logic [5:0]    o_bid,
    output logic [1:0]    o_bresp,
    output logic          o_bvalid,
    input  wire           i_bready
);
    /* verilator lint_off MULTIDRIVEN */
    logic [7:0] mem [BYTES];                    // a bench may preload it
    /* verilator lint_on MULTIDRIVEN */
    int rlat = RLAT, rgap = RGAP, wlat = WLAT, jitter = JITTER;
    int n_reads = 0, n_writes = 0, n_bad = 0, n_proto = 0;

    initial begin
        void'($value$plusargs("DDR_RLAT=%d", rlat));
        void'($value$plusargs("DDR_RGAP=%d", rgap));
        void'($value$plusargs("DDR_WLAT=%d", wlat));
        void'($value$plusargs("DDR_JITTER=%d", jitter));
        for (int k = 0; k < BYTES; k++) mem[k] = '0;
    end

    function automatic int f_wait(input int base);
        return base + ((jitter > 0) ? int'($urandom_range(0, jitter)) : 0);
    endfunction

    // v - d, not below 0: the clocks the model itself adds to a latency of v
    function automatic int f_less(input int v, input int d);
        return (v > d) ? v - d : 0;
    endfunction

    function automatic logic f_in(input logic [31:0] a);
        return a >= BASE && (a - BASE) <= 32'(BYTES - 8);
    endfunction

    function automatic logic [63:0] f_rd(input logic [31:0] a);
        logic [63:0] d;
        for (int b = 0; b < 8; b++) d[8*b +: 8] = mem[(a - BASE) + 32'(b)];
        return d;
    endfunction

    task automatic proto(input string s);
        n_proto++;
        $display("ss_axi_ddr_model: %s at %0t", s, $time);
    endtask

    // Reads
    logic        r_busy = 1'b0;
    logic [31:0] r_addr;
    logic [3:0]  r_left;
    int          r_cnt = 0;
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_arready <= 1'b0; o_rvalid <= 1'b0; o_rlast <= 1'b0; o_rdata <= '0;
            o_rid <= '0; o_rresp <= '0; r_busy <= 1'b0;
        end else begin
            o_arready <= 1'b0;
            if (!r_busy) begin
                if (i_arvalid && !o_arready) begin
                    o_arready <= 1'b1;
                    r_busy    <= 1'b1;
                    r_addr    <= i_araddr;
                    r_left    <= i_arlen;
                    o_rid     <= i_arid;
                    r_cnt     <= f_wait(rlat);
                    n_reads++;
                    if (i_arsize != 2'b11 || i_arburst != 2'b01 || i_araddr[2:0] != 3'd0)
                        proto($sformatf("read %h size %0d burst %0d", i_araddr, i_arsize,
                                        i_arburst));
                    if ((i_araddr[11:0] + 12'({i_arlen, 3'b000})) < i_araddr[11:0])
                        proto($sformatf("read %h len %0d crosses 4 KB", i_araddr, i_arlen));
                end
            end else if (o_rvalid) begin
                if (i_rready) begin
                    o_rvalid <= 1'b0;
                    if (o_rlast) r_busy <= 1'b0;
                    r_cnt <= f_less(f_wait(rgap), 1);
                end
            end else if (r_cnt > 0) begin
                r_cnt <= r_cnt - 1;
            end else begin
                if (!f_in(r_addr)) n_bad++;
                o_rdata  <= f_in(r_addr) ? f_rd(r_addr) : 64'hDEAD_BEEF_DEAD_BEEF;
                o_rresp  <= f_in(r_addr) ? 2'b00 : 2'b10;
                o_rlast  <= (r_left == 4'd0);
                o_rvalid <= 1'b1;
                r_addr   <= r_addr + 32'd8;
                r_left   <= r_left - 4'd1;
            end
        end
    end

    // Writes
    logic        w_a = 1'b0, w_d = 1'b0, w_resp = 1'b0;
    logic [31:0] w_addr;
    logic [63:0] w_data;
    logic [7:0]  w_strb;
    int          w_cnt = 0;
    always @(posedge i_clk) begin
        if (!i_rst_n) begin
            o_awready <= 1'b0; o_wready <= 1'b0; o_bvalid <= 1'b0; o_bid <= '0;
            o_bresp <= '0; w_a <= 1'b0; w_d <= 1'b0; w_resp <= 1'b0;
        end else begin
            o_awready <= 1'b0;
            o_wready  <= 1'b0;
            if (!w_resp) begin
                if (i_awvalid && !w_a && !o_awready) begin
                    o_awready <= 1'b1;
                    w_a       <= 1'b1;
                    w_addr    <= i_awaddr;
                    o_bid     <= i_awid;
                    if (i_awlen != 4'd0 || i_awsize != 2'b11 || i_awburst != 2'b01 ||
                        i_awaddr[2:0] != 3'd0)
                        proto($sformatf("write %h len %0d size %0d", i_awaddr, i_awlen,
                                        i_awsize));
                end
                if (i_wvalid && !w_d && !o_wready) begin
                    o_wready <= 1'b1;
                    w_d      <= 1'b1;
                    w_data   <= i_wdata;
                    w_strb   <= i_wstrb;
                    if (!i_wlast) proto("write without WLAST");
                end
                if (w_a && w_d && !o_awready && !o_wready) begin
                    if (w_cnt == -1) w_cnt <= f_less(f_wait(wlat), 2);
                    else if (w_cnt > 0) w_cnt <= w_cnt - 1;
                    else begin
                        if (f_in(w_addr)) begin
                            for (int b = 0; b < 8; b++)
                                if (w_strb[b]) mem[(w_addr - BASE) + 32'(b)] = w_data[8*b +: 8];
                        end else n_bad++;
                        o_bresp  <= f_in(w_addr) ? 2'b00 : 2'b10;
                        o_bvalid <= 1'b1;
                        w_resp   <= 1'b1;
                        n_writes++;
                    end
                end else
                    w_cnt <= -1;
            end else if (i_bready && o_bvalid) begin
                o_bvalid <= 1'b0;
                w_resp   <= 1'b0;
                w_a      <= 1'b0;
                w_d      <= 1'b0;
            end
        end
    end

    wire unused = &{1'b0, i_wid};
endmodule
`default_nettype wire
