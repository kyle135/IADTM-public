//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ahb_decoder_tb.sv
// Module:      ahb_decoder_tb
// Description: Self-checking testbench for ahb_decoder.
//
// Each environment runs one decoder configuration with N AHB-Lite slave models and a
// pipelined master that issues a new address phase on every cycle HREADY is high, so
// address and data phases overlap and a slow data phase holds the next address phase.
// Transfers are random: NONSEQ, SEQ, IDLE and BUSY, i_hsel low one time in ten, and
// addresses half fully random and half near a window (inside, or 4 bytes past either
// edge).
//
// Slave model: it takes a transfer when it is selected, HREADY is high and HTRANS is
// NONSEQ or SEQ. Its wait states (0-3) and its errors (word offset 6 of any 64-byte
// block) are functions of the address, so the master knows every cycle in advance; it
// returns read data computed from its index and the address. Selected for an IDLE or
// BUSY transfer it gives a zero-wait OKAY. Whenever it owns no data phase it drives
// random HREADYOUT, HRESP and HRDATA, so anything leaking through the mux is seen.
//
// The reference decode is written from address ranges (explicit maps) or index
// arithmetic (default maps), not from BASE and MASK. Checked on every clock, mid-cycle:
// o_hselx equals the reference select for the address phase; the data phase gives
// exactly the expected sequence: a mapped transfer w wait cycles (HREADY 0, HRESP 0),
// then for an error one cycle of HREADY 0 with HRESP 1, then the completing cycle with
// HREADY 1, HRESP = error and, without an error, the slave's read data; an unmapped
// NONSEQ or SEQ one cycle of HREADY 0 with HRESP 1, then HREADY 1, HRESP 1, HRDATA 0;
// an unmapped IDLE or BUSY, or an unselected address phase, HREADY 1, HRESP 0,
// HRDATA 0; a mapped IDLE or BUSY HREADY 1 and HRESP 0. Each slave's count of
// transfers taken must equal the master's count of mapped NONSEQ/SEQ transfers to it.
//   E0: default map, N = 4, 4 KiB windows (A = 32, D = 32): every address maps.
//   E1: default map, N = 5, SLOT_LSB = 8 (A = 16): slots 5-7 unmapped.
//   E2: explicit map with gaps (A = 16): 4 KiB, 256 B and 128 B windows.
//   E3: explicit overlapping map (A = 16): a 256 B window inside a 16 KiB one; the
//       lower index (the small window) wins; 0x4000 up is unmapped.
//   E4: default map, N = 1, D = 8: every address reaches the only slave.
//   E5: default map, N = 3, D = 64, SLOT_LSB = 10: index 3 unmapped.
// Timing: the decoder and the slave models act on rising edges; the master drives on
// falling edges and samples 1 ns later, when every input of the next rising edge is
// settled.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

package ahb_decoder_tb_pkg;
    // Read data of slave id at address adr (truncated to D bits by the caller)
    function automatic logic [63:0] rdata64(input int id, input logic [63:0] adr);
        return (adr * 64'h9E37_79B9_7F4A_7C15) ^ (64'(id + 1) << 56) ^ 64'(id + 1);
    endfunction
    // Wait states the slave inserts at adr
    function automatic int waits(input logic [63:0] adr);
        return int'((adr >> 2) ^ (adr >> 7)) & 3;
    endfunction
    // The slave answers ERROR at word offset 6 of every 64-byte block
    function automatic bit is_err(input logic [63:0] adr);
        return adr[5:2] == 4'd6;
    endfunction
endpackage

//---------------------------------------------------------------------------------------
// AHB-Lite slave model
//---------------------------------------------------------------------------------------
module ahb_decoder_tb_slave
#(  parameter int ID = 0,
    parameter int A  = 32,
    parameter int D  = 32
)  (input  wire          clk,
    input  wire          rst_n,
    input  wire          hsel,
    input  wire  [A-1:0] haddr,
    input  wire  [  1:0] htrans,
    input  wire          hready,
    output logic         hreadyout,
    output logic [D-1:0] hrdata,
    output logic         hresp,
    output int           taken
);
    import ahb_decoder_tb_pkg::*;
    logic         dp_sel, dp_active, err, err_second;
    int           wait_left;
    logic [A-1:0] adr;
    logic [63:0]  noise;

    always @(posedge clk) begin
        noise <= {$urandom, $urandom};
        if (!rst_n) begin
            dp_sel <= 0; dp_active <= 0; err <= 0; err_second <= 0; wait_left <= 0;
            taken  <= 0;
        end
        else if (hready) begin
            dp_sel     <= hsel;
            dp_active  <= hsel && htrans[1];
            adr        <= haddr;
            wait_left  <= waits(64'(haddr));
            err        <= is_err(64'(haddr));
            err_second <= 0;
            if (hsel && htrans[1]) taken <= taken + 1;
        end
        else if (dp_active) begin
            if (wait_left > 0) wait_left  <= wait_left - 1;
            else if (err)      err_second <= 1;
        end
    end

    always_comb begin
        hreadyout = noise[63];
        hresp     = noise[62];
        hrdata    = D'(noise);
        if (dp_active) begin
            if (wait_left > 0) begin
                hreadyout = 0; hresp = 0;
            end
            else if (err) begin
                hreadyout = err_second; hresp = 1;
            end
            else begin
                hreadyout = 1; hresp = 0; hrdata = D'(rdata64(ID, 64'(adr)));
            end
        end
        else if (dp_sel) begin
            hreadyout = 1; hresp = 0;
        end
    end
endmodule

//---------------------------------------------------------------------------------------
// One decoder configuration with its slaves and master
//---------------------------------------------------------------------------------------
module ahb_decoder_tb_env
#(  parameter int ENV      = 0,
    parameter int N        = 4,
    parameter int A        = 32,
    parameter int D        = 32,
    parameter int SLOT_LSB = 12,
    parameter bit EXPLICIT = 0,
    parameter logic [N*A-1:0] BASE = '0,
    parameter logic [N*A-1:0] MASK = '0,
    parameter int TRANSFERS = 20000
)  (output logic done,
    output int   pass_count,
    output int   fail_count
);
    import ahb_decoder_tb_pkg::*;

    logic           clk = 0, rst_n = 0;
    logic           hsel;
    logic [A-1:0]   haddr;
    logic [1:0]     htrans;
    wire            hready, hresp;
    wire  [D-1:0]   hrdata;
    wire  [N-1:0]   hselx, s_hreadyout, s_hresp;
    wire  [N*D-1:0] s_hrdata;
    int             taken [N];
    int             expect_taken [N];

    always #5 clk = ~clk;

    generate
        if (EXPLICIT) begin : G_EXPLICIT
            ahb_decoder #(.N(N), .A(A), .D(D), .BASE(BASE), .MASK(MASK)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n), .i_hsel(hsel), .i_haddr(haddr),
                .i_htrans(htrans), .o_hready(hready), .o_hrdata(hrdata), .o_hresp(hresp),
                .o_hselx(hselx), .i_s_hreadyout(s_hreadyout), .i_s_hrdata(s_hrdata),
                .i_s_hresp(s_hresp));
        end
        else begin : G_DEFAULT
            ahb_decoder #(.N(N), .A(A), .D(D), .SLOT_LSB(SLOT_LSB)) u_dut (
                .i_clk(clk), .i_rst_n(rst_n), .i_hsel(hsel), .i_haddr(haddr),
                .i_htrans(htrans), .o_hready(hready), .o_hrdata(hrdata), .o_hresp(hresp),
                .o_hselx(hselx), .i_s_hreadyout(s_hreadyout), .i_s_hrdata(s_hrdata),
                .i_s_hresp(s_hresp));
        end
    endgenerate

    genvar gi;
    generate
        for (gi = 0; gi < N; gi++) begin : G_SLAVE
            ahb_decoder_tb_slave #(.ID(gi), .A(A), .D(D)) u_slave (
                .clk(clk), .rst_n(rst_n), .hsel(hselx[gi]), .haddr(haddr), .htrans(htrans),
                .hready(hready), .hreadyout(s_hreadyout[gi]), .hrdata(s_hrdata[gi*D +: D]),
                .hresp(s_hresp[gi]), .taken(taken[gi]));
        end
    endgenerate

    //   Reference decode: from address ranges, not from BASE and MASK
    function automatic int ref_sel(input logic [A-1:0] adr);
        logic [63:0] a64 = 64'(adr);
        int k;
        case (ENV)
            0: return int'((a64 >> 12) & 3);
            1: begin k = int'((a64 >> 8) & 7); return (k < 5) ? k : -1; end
            2: begin
                if (a64 < 64'h1000)                          return 0;
                if (a64 >= 64'h2000 && a64 < 64'h2100)       return 1;
                if (a64 >= 64'h3000 && a64 < 64'h3080)       return 2;
                return -1;
            end
            3: begin
                if (a64 >= 64'h1000 && a64 < 64'h1100)       return 0;
                if (a64 < 64'h4000)                          return 1;
                return -1;
            end
            4: return 0;
            5: begin k = int'((a64 >> 10) & 3); return (k < 3) ? k : -1; end
            default: return -1;
        endcase
    endfunction

    //   Windows to aim at: {low, size} pairs, unmapped stretches included
    function automatic void pick_window(output logic [63:0] lo, output logic [63:0] size);
        int r = $urandom_range(0, 3);
        case (ENV)
            0: begin lo = 64'(r) << 12;          size = 64'h1000; end
            1: begin lo = 64'($urandom_range(0, 7)) << 8; size = 64'h100; end
            2: case (r)
                   0: begin lo = 64'h0000; size = 64'h1000; end
                   1: begin lo = 64'h2000; size = 64'h0100; end
                   2: begin lo = 64'h3000; size = 64'h0080; end
                   default: begin lo = 64'h1000; size = 64'h1000; end
               endcase
            3: case (r)
                   0, 1: begin lo = 64'h1000; size = 64'h0100; end
                   2:    begin lo = 64'h0000; size = 64'h4000; end
                   default: begin lo = 64'h4000; size = 64'h0100; end
               endcase
            4: begin lo = 64'h0; size = 64'h100; end
            5: begin lo = 64'(r) << 10;          size = 64'h400; end
            default: begin lo = 0; size = 64'h100; end
        endcase
    endfunction

    function automatic logic [A-1:0] pick_adr();
        logic [63:0] lo, size;
        int r = $urandom_range(0, 9);
        if (r < 5) return A'({$urandom, $urandom});
        pick_window(lo, size);
        if (r == 5) return A'(lo - 4);
        if (r == 6) return A'(lo + size);
        return A'(lo + ({$urandom, $urandom} % size));
    endfunction

    function automatic logic [1:0] pick_htrans();
        int r = $urandom_range(0, 99);
        if (r < 50) return 2'b10;               // NONSEQ
        if (r < 65) return 2'b11;               // SEQ
        if (r < 90) return 2'b00;               // IDLE
        return 2'b01;                           // BUSY
    endfunction

    task automatic check(input bit cond, input string msg);
        if (cond) pass_count++;
        else begin
            fail_count++;
            if (fail_count <= 10) $display("[FAIL] E%0d: %s", ENV, msg);
        end
    endtask

    //   Data-phase kinds
    localparam int K_NONE   = 0;    // no slave and no default response owed: 1, OKAY, 0
    localparam int K_IDLE   = 1;    // a slave selected for IDLE/BUSY: 1, OKAY
    localparam int K_XFER   = 2;    // a slave's NONSEQ/SEQ transfer
    localparam int K_UNMAP  = 3;    // unmapped NONSEQ/SEQ: two-cycle ERROR

    initial begin : MASTER
        logic [A-1:0] ap_adr, dp_adr;
        logic [1:0]   ap_trans;
        bit           ap_sel;
        int           dp_kind, dp_slave, dp_cycle, w, ref_s;
        bit           e, advance;
        int           issued, clocks;

        done = 0; pass_count = 0; fail_count = 0;
        foreach (expect_taken[i]) expect_taken[i] = 0;
        hsel = 0; haddr = '0; htrans = 2'b00;
        ap_sel = 0; ap_adr = '0; ap_trans = 2'b00;
        dp_kind = K_NONE; dp_slave = -1; dp_cycle = 0; dp_adr = '0;
        advance = 0; issued = 0; clocks = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        advance = 1;
        while (issued < TRANSFERS || dp_kind != K_NONE) begin
            @(negedge clk);
            clocks++;
            if (advance) begin
                // The address phase on the bus completed at the last rising edge
                ref_s = ap_sel ? ref_sel(ap_adr) : -1;
                if (!ap_sel)                    dp_kind = K_NONE;
                else if (ref_s < 0)             dp_kind = ap_trans[1] ? K_UNMAP : K_NONE;
                else                            dp_kind = ap_trans[1] ? K_XFER  : K_IDLE;
                dp_slave = ref_s;
                dp_adr   = ap_adr;
                dp_cycle = 0;
                if (dp_kind == K_XFER) expect_taken[dp_slave]++;
                // Next address phase
                if (issued < TRANSFERS) begin
                    ap_sel   = ($urandom_range(0, 9) != 0);
                    ap_adr   = pick_adr();
                    ap_trans = pick_htrans();
                    issued++;
                end
                else begin
                    ap_sel = 0; ap_adr = '0; ap_trans = 2'b00;
                end
                hsel = ap_sel; haddr = ap_adr; htrans = ap_trans;
            end
            #1;
            // Address-phase select
            ref_s = ap_sel ? ref_sel(ap_adr) : -1;
            check(hselx == ((ref_s < 0) ? N'(0) : N'(1) << ref_s),
                  $sformatf("hselx %b for adr %h sel %0d (ref slave %0d)",
                            hselx, ap_adr, ap_sel, ref_s));
            // Data-phase response
            case (dp_kind)
                K_NONE: check(hready && !hresp && hrdata == '0,
                              $sformatf("no transfer: hready %0d hresp %0d hrdata %h",
                                        hready, hresp, hrdata));
                K_IDLE: check(hready && !hresp,
                              $sformatf("IDLE to slave %0d: hready %0d hresp %0d",
                                        dp_slave, hready, hresp));
                K_UNMAP: begin
                    if (dp_cycle == 0)
                        check(!hready && hresp, $sformatf(
                              "unmapped %h, first ERROR cycle: hready %0d hresp %0d",
                              dp_adr, hready, hresp));
                    else
                        check(hready && hresp && hrdata == '0, $sformatf(
                              "unmapped %h, second ERROR cycle: hready %0d hresp %0d hrdata %h",
                              dp_adr, hready, hresp, hrdata));
                end
                K_XFER: begin
                    w = waits(64'(dp_adr));
                    e = is_err(64'(dp_adr));
                    if (dp_cycle < w)
                        check(!hready && !hresp, $sformatf(
                              "slave %0d adr %h wait %0d of %0d: hready %0d hresp %0d",
                              dp_slave, dp_adr, dp_cycle, w, hready, hresp));
                    else if (e && dp_cycle == w)
                        check(!hready && hresp, $sformatf(
                              "slave %0d adr %h first ERROR cycle: hready %0d hresp %0d",
                              dp_slave, dp_adr, hready, hresp));
                    else if (e)
                        check(hready && hresp, $sformatf(
                              "slave %0d adr %h second ERROR cycle: hready %0d hresp %0d",
                              dp_slave, dp_adr, hready, hresp));
                    else
                        check(hready && !hresp && hrdata == D'(rdata64(dp_slave, 64'(dp_adr))),
                              $sformatf("slave %0d adr %h: hready %0d hresp %0d hrdata %h, want %h",
                                        dp_slave, dp_adr, hready, hresp, hrdata,
                                        D'(rdata64(dp_slave, 64'(dp_adr)))));
                end
                default: ;
            endcase
            advance = hready;
            dp_cycle++;
        end
        @(negedge clk);
        for (int i = 0; i < N; i++)
            check(taken[i] == expect_taken[i],
                  $sformatf("slave %0d took %0d transfers, expected %0d",
                            i, taken[i], expect_taken[i]));
        $display("E%0d (N=%0d A=%0d D=%0d, %s map): %0d transfers, %0d clocks, %0d PASS, %0d FAIL",
                 ENV, N, A, D, EXPLICIT ? "explicit" : "default", issued, clocks,
                 pass_count, fail_count);
        done = 1;
    end
endmodule

//---------------------------------------------------------------------------------------
// Top
//---------------------------------------------------------------------------------------
module ahb_decoder_tb;
    localparam int NE = 6;
    logic [NE-1:0] done;
    int            pass [NE];
    int            fail [NE];
    int            total_pass, total_fail;

    ahb_decoder_tb_env #(.ENV(0), .N(4), .A(32), .D(32), .SLOT_LSB(12))
        u_e0 (done[0], pass[0], fail[0]);
    ahb_decoder_tb_env #(.ENV(1), .N(5), .A(16), .D(32), .SLOT_LSB(8))
        u_e1 (done[1], pass[1], fail[1]);
    ahb_decoder_tb_env #(.ENV(2), .N(3), .A(16), .D(32), .EXPLICIT(1),
                         .BASE({16'h3000, 16'h2000, 16'h0000}),
                         .MASK({16'hFF80, 16'hFF00, 16'hF000}))
        u_e2 (done[2], pass[2], fail[2]);
    ahb_decoder_tb_env #(.ENV(3), .N(2), .A(16), .D(32), .EXPLICIT(1),
                         .BASE({16'h0000, 16'h1000}),
                         .MASK({16'hC000, 16'hFF00}))
        u_e3 (done[3], pass[3], fail[3]);
    ahb_decoder_tb_env #(.ENV(4), .N(1), .A(32), .D(8))
        u_e4 (done[4], pass[4], fail[4]);
    ahb_decoder_tb_env #(.ENV(5), .N(3), .A(32), .D(64), .SLOT_LSB(10))
        u_e5 (done[5], pass[5], fail[5]);

    initial begin
        wait (&done);
        total_pass = 0;
        total_fail = 0;
        for (int i = 0; i < NE; i++) begin
            total_pass += pass[i];
            total_fail += fail[i];
        end
        $display("SUMMARY: %0d PASS, %0d FAIL", total_pass, total_fail);
        if (total_fail == 0 && total_pass > 0) $display("[TEST] PASSED");
        else                                   $display("[TEST] FAILED");
        $finish;
    end

    initial begin
        #50ms;
        $display("[FAIL] watchdog: simulation did not finish");
        $display("[TEST] FAILED");
        $finish;
    end
endmodule
`default_nettype wire
