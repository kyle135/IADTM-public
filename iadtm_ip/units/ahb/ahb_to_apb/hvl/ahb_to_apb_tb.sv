//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ahb_to_apb_tb.sv
// Module:      ahb_to_apb_tb
// Description: Self-checking testbench for ahb_to_apb.
//
// The bridge sits behind ahb_decoder as slave 0 (0x0000-0x0FFF) next to an AHB-Lite
// memory slave with 0-3 random wait states (slave 1, 0x1000-0x1FFF); 0x2000 up is
// unmapped. So the bridge sees address phases while the other slave stalls the bus,
// and must take a transfer only when HREADY is high. A pipelined master issues random
// reads and writes of every size (address aligned to the size), IDLE and BUSY
// transfers, and HWDATA in the data phase, held while HREADY is low. An APB4 slave
// model behind the bridge holds a byte memory, inserts 0-3 random wait states and
// answers PSLVERR at word offset 6 of every 64-byte block (and then writes nothing).
//
// Checked on every clock, mid-cycle:
//   APB protocol: PENABLE only with PSEL; the cycle PSEL rises has PENABLE low (setup)
//   and the next has it high; PADDR, PWRITE, PWDATA, PSTRB and PPROT do not change from
//   setup to the end of the access phase; PSTRB is 0 for reads.
//   APB transfers match the master's bridge transfers one for one and in order:
//   address, direction, write data on the strobed lanes, PSTRB from HSIZE and HADDR,
//   and PPROT = {!HPROT[0], 0, HPROT[1]}.
//   AHB: HRESP is low while HREADY is low except in the first ERROR cycle; a bridge
//   transfer holds HREADY low for at least 3 cycles; it completes with HRESP high
//   (after an ERROR cycle) exactly when the APB slave raised PSLVERR; read data on the
//   transfer's lanes equals a reference memory per slave; IDLE and BUSY to the bridge
//   complete at once with OKAY.
// Each environment then reads every word of the bridge's window back through the AHB
// side and compares it with the reference.
//   E0: A = 16, D = 32.   E1: A = 16, D = 64.   E2: A = 16, D = 8.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ahb_to_apb_tb_env
#(  parameter int ENV       = 0,
    parameter int A         = 16,
    parameter int D         = 32,
    parameter int TRANSFERS = 20000
)  (output logic done,
    output int   pass_count,
    output int   fail_count
);
    localparam int B  = D / 8;

    logic           clk = 0, rst_n = 0;
    logic           hsel, hwrite;
    logic [A-1:0]   haddr;
    logic [1:0]     htrans;
    logic [2:0]     hsize;
    logic [3:0]     hprot;
    logic [D-1:0]   hwdata;
    wire            hready, hresp;
    wire  [D-1:0]   hrdata;
    wire  [1:0]     hselx, s_hreadyout, s_hresp;
    wire  [2*D-1:0] s_hrdata;
    logic           s1_hreadyout, s1_hresp;
    logic [D-1:0]   s1_hrdata;
    assign s_hreadyout[1]   = s1_hreadyout;
    assign s_hresp[1]       = s1_hresp;
    assign s_hrdata[D +: D] = s1_hrdata;
    wire            psel, penable, pwrite;
    wire  [A-1:0]   paddr;
    wire  [D-1:0]   pwdata;
    wire  [B-1:0]   pstrb;
    wire  [2:0]     pprot;
    logic [D-1:0]   prdata;
    logic           pready, pslverr;

    always #5 clk = ~clk;

    ahb_decoder #(.N(2), .A(A), .D(D),
                  .BASE({A'('h1000), A'('h0000)}),
                  .MASK({A'('hF000), A'('hF000)})) u_decoder (
        .i_clk(clk), .i_rst_n(rst_n), .i_hsel(hsel), .i_haddr(haddr), .i_htrans(htrans),
        .o_hready(hready), .o_hrdata(hrdata), .o_hresp(hresp), .o_hselx(hselx),
        .i_s_hreadyout(s_hreadyout), .i_s_hrdata(s_hrdata), .i_s_hresp(s_hresp));

    ahb_to_apb #(.A(A), .D(D)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_hsel(hselx[0]), .i_haddr(haddr), .i_htrans(htrans), .i_hwrite(hwrite),
        .i_hsize(hsize), .i_hprot(hprot), .i_hwdata(hwdata), .i_hready(hready),
        .o_hreadyout(s_hreadyout[0]), .o_hrdata(s_hrdata[0 +: D]), .o_hresp(s_hresp[0]),
        .o_psel(psel), .o_penable(penable), .o_paddr(paddr), .o_pwrite(pwrite),
        .o_pwdata(pwdata), .o_pstrb(pstrb), .o_pprot(pprot),
        .i_prdata(prdata), .i_pready(pready), .i_pslverr(pslverr));

    //-----------------------------------------------------------------------------------
    // APB4 slave model: byte memory, 0-3 wait states, PSLVERR at word offset 6
    //-----------------------------------------------------------------------------------
    logic [7:0] apb_mem [4096];
    int         apb_wait;
    always @(posedge clk) begin
        if (!rst_n) begin
            apb_wait <= $urandom_range(0, 3);
        end
        else if (psel && penable && pready) begin
            if (pwrite && !pslverr)
                for (int i = 0; i < B; i++)
                    if (pstrb[i]) apb_mem[(int'(paddr) & ~(B-1)) % 4096 + i] <= pwdata[8*i +: 8];
            apb_wait <= $urandom_range(0, 3);
        end
        else if (psel && penable && apb_wait > 0) begin
            apb_wait <= apb_wait - 1;
        end
    end
    always_comb begin
        pready  = psel && penable && (apb_wait == 0);
        pslverr = pready && (paddr[5:2] == 4'd6);
        prdata  = D'({$urandom, $urandom});
        if (pready && !pwrite)
            for (int i = 0; i < B; i++)
                prdata[8*i +: 8] = apb_mem[(int'(paddr) & ~(B-1)) % 4096 + i];
    end

    //-----------------------------------------------------------------------------------
    // AHB memory slave 1: byte memory, 0-3 wait states, never an error
    //-----------------------------------------------------------------------------------
    logic [7:0]   ahb_mem [4096];
    logic         s1_active, s1_wr;
    logic [A-1:0] s1_adr;
    logic [B-1:0] s1_strb;
    int           s1_wait;
    always @(posedge clk) begin
        if (!rst_n) begin
            s1_active <= 0; s1_wait <= 0;
        end
        else if (hready) begin
            if (s1_active && s1_wr)
                for (int i = 0; i < B; i++)
                    if (s1_strb[i]) ahb_mem[(int'(s1_adr) & ~(B-1)) % 4096 + i] <= hwdata[8*i +: 8];
            s1_active <= hselx[1] && htrans[1];
            s1_adr    <= haddr;
            s1_wr     <= hwrite;
            s1_strb   <= lanes(haddr, hsize);
            s1_wait   <= $urandom_range(0, 3);
        end
        else if (s1_active && s1_wait > 0) begin
            s1_wait <= s1_wait - 1;
        end
    end
    always_comb begin
        s1_hreadyout = !s1_active || (s1_wait == 0);
        s1_hresp     = 1'b0;
        s1_hrdata    = D'({$urandom, $urandom});
        if (s1_active && !s1_wr)
            for (int i = 0; i < B; i++)
                s1_hrdata[8*i +: 8] = ahb_mem[(int'(s1_adr) & ~(B-1)) % 4096 + i];
    end

    function automatic logic [B-1:0] lanes(input logic [A-1:0] adr, input logic [2:0] size);
        logic [B-1:0] m = '0;
        int lane = (B > 1) ? (int'(adr) % B) : 0;
        for (int i = 0; i < B; i++)
            if (i >= lane && i < lane + (1 << size)) m[i] = 1'b1;
        return m;
    endfunction

    task automatic check(input bit cond, input string msg);
        if (cond) pass_count++;
        else begin
            fail_count++;
            if (fail_count <= 10) $display("[FAIL] E%0d: %s", ENV, msg);
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Expected APB transfers, in order, and the APB protocol monitor
    //-----------------------------------------------------------------------------------
    typedef struct {
        logic [A-1:0] adr;
        logic         wr;
        logic [D-1:0] wdata;
        logic [B-1:0] strb;
        logic [2:0]   prot;
    } apb_xfer_t;
    apb_xfer_t apb_q [$];
    int        apb_seen;
    logic      prev_psel, prev_penable;
    logic [A-1:0] hold_adr;
    logic         hold_wr;
    logic [D-1:0] hold_wdata;
    logic [B-1:0] hold_strb;
    logic [2:0]   hold_prot;
    bit           apb_err_seen;

    //-----------------------------------------------------------------------------------
    // Reference memories (the master's view) and the master
    //-----------------------------------------------------------------------------------
    logic [7:0] ref0 [4096];
    logic [7:0] ref1 [4096];

    typedef struct {
        bit           sel;
        logic [A-1:0] adr;
        logic [1:0]   trans;
        logic         wr;
        logic [2:0]   size;
        logic [3:0]   prot;
        logic [D-1:0] wdata;
    } ahb_xfer_t;

    function automatic ahb_xfer_t pick();
        ahb_xfer_t t;
        int r = $urandom_range(0, 99);
        t.sel   = ($urandom_range(0, 19) != 0);
        t.size  = 3'($urandom_range(0, (B > 1) ? $clog2(B) : 0));
        t.adr   = A'($urandom_range(0, 'h23FF));
        t.adr   = t.adr & ~A'((1 << t.size) - 1);
        t.trans = (r < 60) ? 2'b10 : (r < 75) ? 2'b11 : (r < 92) ? 2'b00 : 2'b01;
        t.wr    = 1'($urandom_range(0, 1));
        t.prot  = 4'($urandom_range(0, 15));
        t.wdata = D'({$urandom, $urandom});
        return t;
    endfunction

    initial begin : MASTER
        ahb_xfer_t    ap, dp;
        int           dp_slave, dp_cycle, issued, clocks, readback;
        bit           advance, dp_xfer, dp_apb_err, prev_hready, prev_hresp;
        logic [B-1:0] m;

        done = 0; pass_count = 0; fail_count = 0; apb_seen = 0; apb_err_seen = 0;
        prev_psel = 0; prev_penable = 0;
        for (int i = 0; i < 4096; i++) begin
            apb_mem[i] = 8'($urandom); ref0[i] = apb_mem[i];
            ahb_mem[i] = 8'($urandom); ref1[i] = ahb_mem[i];
        end
        hsel = 0; haddr = '0; htrans = 2'b00; hwrite = 0; hsize = '0; hprot = '0; hwdata = '0;
        ap = '{default: '0}; dp = '{default: '0};
        dp_slave = -1; dp_cycle = 0; dp_xfer = 0; dp_apb_err = 0;
        prev_hready = 1; prev_hresp = 0;
        issued = 0; clocks = 0; readback = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        advance = 1;
        // Random traffic, then a read-back of every word of the bridge's window
        while (issued < TRANSFERS + 4096 / B || dp_xfer || ap.sel) begin
            @(negedge clk);
            clocks++;
            if (advance) begin
                dp       = ap;
                dp_slave = !dp.sel ? -1 : (dp.adr < 'h1000) ? 0 : (dp.adr < 'h2000) ? 1 : -1;
                dp_xfer  = dp.sel && dp.trans[1];
                dp_cycle = 0;
                dp_apb_err = 0;
                if (dp_xfer && dp_slave == 0)
                    apb_q.push_back('{adr: dp.adr, wr: dp.wr, wdata: dp.wdata,
                                      strb: lanes(dp.adr, dp.size),
                                      prot: {~dp.prot[0], 1'b0, dp.prot[1]}});
                if (issued < TRANSFERS) begin
                    ap = pick();
                    issued++;
                end
                else if (issued < TRANSFERS + 4096 / B) begin
                    ap = '{sel: 1, adr: A'(readback * B), trans: 2'b10, wr: 0,
                           size: 3'((B > 1) ? $clog2(B) : 0), prot: 4'h1, wdata: '0};
                    readback++;
                    issued++;
                end
                else begin
                    ap = '{default: '0};
                end
                hsel = ap.sel; haddr = ap.adr; htrans = ap.trans; hwrite = ap.wr;
                hsize = ap.size; hprot = ap.prot; hwdata = dp.wdata;
            end
            #1;
            // APB protocol and transfer matching
            if (penable) check(psel, "PENABLE without PSEL");
            if (psel && !prev_psel) begin
                check(!penable, "setup phase with PENABLE high");
                hold_adr = paddr; hold_wr = pwrite; hold_wdata = pwdata;
                hold_strb = pstrb; hold_prot = pprot;
                if (apb_q.size() == 0) check(0, $sformatf("unexpected APB transfer at %h", paddr));
                else begin
                    automatic apb_xfer_t x = apb_q.pop_front();
                    automatic logic [D-1:0] lane_mask = '0;
                    for (int i = 0; i < B; i++) if (x.strb[i]) lane_mask[8*i +: 8] = 8'hFF;
                    check(paddr == x.adr && pwrite == x.wr && pprot == x.prot &&
                          pstrb == (x.wr ? x.strb : '0) &&
                          (!x.wr || ((pwdata & lane_mask) == (x.wdata & lane_mask))),
                          $sformatf("APB %h w%0d strb %b prot %b data %h, want %h w%0d strb %b prot %b data %h",
                                    paddr, pwrite, pstrb, pprot, pwdata, x.adr, x.wr,
                                    x.wr ? x.strb : '0, x.prot, x.wdata));
                    apb_seen++;
                end
            end
            else if (psel && prev_psel) begin
                if (!prev_penable) check(penable, "access phase did not follow setup");
                check(paddr == hold_adr && pwrite == hold_wr && pwdata == hold_wdata &&
                      pstrb == hold_strb && pprot == hold_prot,
                      "APB signals changed during the transfer");
            end
            if (psel && penable && pready && pslverr) dp_apb_err = 1;
            prev_psel = psel; prev_penable = penable;
            // AHB response
            if (!hready && hresp)
                check(dp_xfer && (dp_slave < 0 || dp_apb_err),
                      "HRESP high in a wait cycle without an error");
            if (hready && dp_xfer) begin
                if (dp_slave < 0) begin
                    check(hresp && !prev_hready && prev_hresp, "unmapped: no two-cycle ERROR");
                end
                else if (dp_slave == 0) begin
                    check(dp_cycle >= 3, $sformatf("bridge transfer took %0d wait cycles", dp_cycle));
                    check(hresp == dp_apb_err && (!hresp || (!prev_hready && prev_hresp)),
                          $sformatf("bridge %h: HRESP %0d, PSLVERR %0d", dp.adr, hresp, dp_apb_err));
                end
                else begin
                    check(!hresp, "memory slave answered ERROR");
                end
                if (dp_slave >= 0 && !hresp) begin
                    m = lanes(dp.adr, dp.size);
                    for (int i = 0; i < B; i++) begin
                        if (!m[i]) continue;
                        if (dp.wr) begin
                            if (dp_slave == 0) ref0[(int'(dp.adr) & ~(B-1)) % 4096 + i] = dp.wdata[8*i +: 8];
                            else               ref1[(int'(dp.adr) & ~(B-1)) % 4096 + i] = dp.wdata[8*i +: 8];
                        end
                        else begin
                            automatic logic [7:0] want = (dp_slave == 0)
                                ? ref0[(int'(dp.adr) & ~(B-1)) % 4096 + i]
                                : ref1[(int'(dp.adr) & ~(B-1)) % 4096 + i];
                            check(hrdata[8*i +: 8] == want,
                                  $sformatf("slave %0d read %h lane %0d: %h, want %h",
                                            dp_slave, dp.adr, i, hrdata[8*i +: 8], want));
                        end
                    end
                end
            end
            if (hready && dp.sel && !dp.trans[1] && dp_slave == 0)
                check(dp_cycle == 0 && !hresp, "IDLE/BUSY to the bridge did not complete at once");
            if (hready) dp_xfer = 0;
            prev_hready = hready; prev_hresp = hresp;
            advance = hready;
            dp_cycle++;
        end
        repeat (2) @(negedge clk);
        check(apb_q.size() == 0, $sformatf("%0d bridge transfers never reached APB", apb_q.size()));
        $display("E%0d (A=%0d D=%0d): %0d transfers, %0d on APB, %0d clocks, %0d PASS, %0d FAIL",
                 ENV, A, D, issued, apb_seen, clocks, pass_count, fail_count);
        done = 1;
    end
endmodule

module ahb_to_apb_tb;
    localparam int NE = 3;
    logic [NE-1:0] done;
    int            pass [NE];
    int            fail [NE];
    int            total_pass, total_fail;

    ahb_to_apb_tb_env #(.ENV(0), .A(16), .D(32)) u_e0 (done[0], pass[0], fail[0]);
    ahb_to_apb_tb_env #(.ENV(1), .A(16), .D(64)) u_e1 (done[1], pass[1], fail[1]);
    ahb_to_apb_tb_env #(.ENV(2), .A(16), .D(8))  u_e2 (done[2], pass[2], fail[2]);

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
