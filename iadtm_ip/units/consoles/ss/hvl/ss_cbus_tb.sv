// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for ss_cbus. Three masters issue random cycles (random
//  address, write or read, byte enables, data, gaps), the SH-2s (1, 2) sometimes a
//  four-read line fill; i_ce comes on random clocks and the masters, like hit_sh2,
//  take ready only on an i_ce clock. The device answers after 0-5 clocks with data
//  made from the address. Named checks:
//    cbus_handshake  every cycle a master starts ends with exactly one ready to it,
//                    with the device having seen its address, write, enables and data
//    cbus_hold       the device side does not change while a cycle waits for ready
//    cbus_ready_ce   a ready not taken (no i_ce) is still there on the next clock
//    cbus_ce_only    what the masters see (ready, read data) changes only on an i_ce
//                    clock, so its paths into an SH-2 have two clocks (D7)
//    cbus_priority   at a grant: the DMA if it waits, else the SH-2 not granted last
//                    when both wait; during a line fill only its master
//    cbus_burst      no other master's cycle between a line fill's four reads
//    cbus_dma        while the DMA has a transfer (i_dma_busy), no SH-2 cycle to the A- or
//                    B-bus and no write to the DMA's registers begins, but for a line
//                    fill's later reads; every other cycle goes on, and the held ones end
//                    after it
//    cbus_off        an SH-2 reset at any point of a cycle (i_m_off, then on the next i_ce
//                    clock its outputs change): o_req for it is gone a clock after
//                    i_m_off, the device never sees the change, and it gets no grant
//                    until i_m_off drops
//    cbus_rdata      read data returned to the master is the device's for its address
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_cbus_tb;

    localparam int N = 3000;                    // cycles per master

    logic        clk = 1'b0, rst_n = 1'b0, ce = 1'b0;
    logic        rst_q = 1'b0, ce_q = 1'b0;
    logic [2:0]  m_ready_q = '0;
    logic [31:0] m_rdat_q = '0;
    always #5 clk = ~clk;
    always @(negedge clk) ce = ($urandom_range(0, 2) == 0);

    logic [2:0]  m_req = '0, m_we = '0, m_burst = '0, m_off = '0, m_off_q = '0, m_ready;
    logic [26:0] m_adr  [3];
    logic [3:0]  m_be   [3];
    logic [31:0] m_wdat [3];
    logic [31:0] m_rdat;
    logic        req, we, ready = 1'b0;
    logic [26:0] adr;
    logic [3:0]  be;
    logic [31:0] wdat, rdat;
    logic [1:0]  owner;

    ss_cbus dut (.i_clk(clk), .i_ce(ce), .i_rst_n(rst_n), .i_m_req(m_req),
        .i_m_adr(m_adr), .i_m_we(m_we), .i_m_be(m_be), .i_m_wdat(m_wdat),
        .i_m_burst(m_burst), .i_m_off(m_off), .i_dma_busy(busy), .o_m_ready(m_ready), .o_m_rdat(m_rdat), .o_req(req),
        .o_adr(adr), .o_we(we), .o_be(be), .o_wdat(wdat), .o_owner(owner),
        .i_ready(ready), .i_rdat(rdat));

    function automatic logic [31:0] dev_data(input logic [26:0] a);
        return {a[15:0], ~a[15:0]} ^ 32'h5A5A_0F0F;
    endfunction
    assign rdat = dev_data(adr);

    int errors, done [3], prio_checks, hold_checks, ce_checks, fills, offs, offs_req;  // 2-state: 0
    task automatic fail(input string s);
        errors++;
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    // Device: answers each cycle 0-5 clocks after it appears; checks it holds still.
    initial begin
        int wait_n;
        logic [26:0] a0; logic w0; logic [3:0] b0; logic [31:0] d0; logic [1:0] o0; logic gone;
        forever begin
            @(negedge clk);
            ready = 1'b0;
            if (req) begin
                a0 = adr; w0 = we; b0 = be; d0 = wdat; o0 = owner; gone = 1'b0;
                wait_n = $urandom_range(0, 5);
                repeat (wait_n) if (!gone) begin
                    @(negedge clk);
                    hold_checks++;
                    if (!req && m_off[o0]) gone = 1'b1;     // reset: the cycle is given up
                    else if (!req || adr !== a0 || we !== w0 || be !== b0 || (w0 && wdat !== d0))
                        fail("cbus_hold");
                end
                ready = !gone;
            end
        end
    end

    // Line fills in progress (set by a master after its first read, cleared after its
    // fourth), and the last SH-2 granted.
    logic [2:0] in_fill = '0;
    int         last_cpu = 2;

    // The DMA's transfers, long and short, and what must wait for them
    logic busy = 1'b0;
    int   held_n = 0, passed_n = 0;
    always begin repeat ($urandom_range(1, 150)) @(posedge clk); busy <= ~busy; end
    function automatic bit waits(input logic [26:0] a, input logic w);
        return (a >= 27'h200_0000 && a <= 27'h5FD_FFFF) || (w && a >= 27'h5FE_0000 && a <= 27'h5FE_005F);
    endfunction
    always @(posedge clk) if (rst_n && busy) begin
        for (int m = 1; m < 3; m++) if (m_req[m] && !in_fill[m] && waits(m_adr[m], m_we[m])) held_n++;
        if (req && !req_q && owner != 0 && !(|in_fill)) begin
            passed_n++;
            if (waits(adr, we)) fail($sformatf("cbus_dma: %07x we %b during a transfer", adr, we));
        end
    end

    // A grant shows as o_req rising (each cycle drops it once the device answers).
    logic req_q = 1'b0;
    logic [2:0] waiting_q = '0, held_q = '0;
    logic       busy_q = 1'b0;
    always @(posedge clk) begin
        if (rst_n && req && !req_q) begin
            prio_checks++;
            if (|in_fill) begin
                if (!in_fill[owner]) fail("cbus_priority: a line fill interrupted");
            end else if (waiting_q[0]) begin
                if (owner != 0) fail("cbus_priority: DMA waiting");
            end else if (waiting_q[1] && waiting_q[2]) begin
                if (owner == last_cpu) fail("cbus_priority: same SH-2 twice");
            end
            if (owner != 0) last_cpu = owner;
        end
        if (rst_n) begin
            ce_checks++;
            if ((m_ready & held_q) != held_q) fail("cbus_ready_ce");
        end
        if (rst_n && rst_q && !ce_q && (m_ready != m_ready_q || m_rdat != m_rdat_q))
            fail("cbus_ce_only");
        if (rst_n && req && m_off[owner] && m_off_q[owner]) fail("cbus_off: granted in reset");
        m_off_q   <= m_off;
        rst_q     <= rst_n;
        ce_q      <= ce;
        m_ready_q <= m_ready;
        m_rdat_q  <= m_rdat;
        req_q     <= req;
        waiting_q <= m_req & ~m_off;
        for (int m = 1; m < 3; m++) if ((busy || busy_q) && waits(m_adr[m], m_we[m])) waiting_q[m] <= 1'b0;
        busy_q    <= busy;
        held_q    <= m_ready & {3{!ce}};
    end

    // Masters.
    for (genvar g = 0; g < 3; g++) begin : g_m
        initial begin
            logic [26:0] a; logic w; logic [3:0] b; logic [31:0] d;
            int beats; logic cut;
            m_adr[g] = '0; m_be[g] = '0; m_wdat[g] = '0;
            @(posedge rst_n);
            while (done[g] < N) begin
                cut = 1'b0;
                beats = (g != 0 && $urandom_range(0, 3) == 0) ? 4 : 1;
                a = 27'($urandom()) & ~27'hF;
                if ($urandom_range(0, 7) == 0) a = 27'h5FE_0000 | (a & 27'h7F);
                for (int k = 0; k < beats && !cut; k++) begin
                    repeat ($urandom_range(0, 3)) @(negedge clk);
                    w = (beats == 4) ? 1'b0 : 1'($urandom());
                    b = (beats == 4) ? 4'hF : 4'($urandom()) | 4'b0001;
                    d = $urandom();
                    @(negedge clk);
                    m_adr[g] = a + 27'(4 * k); m_we[g] = w; m_be[g] = b; m_wdat[g] = d;
                    m_burst[g] = (beats == 4); m_req[g] = 1'b1;
                    // Wait for this master's ready on an i_ce clock.
                    forever begin
                        @(negedge clk);
                        #1;
                        if (m_ready[g] && ce) break;
                        if (g != 0 && $urandom_range(0, 39) == 0) begin cut = 1'b1; break; end
                    end
                    if (cut) begin                          // reset it, as ss.sv does
                        @(posedge clk iff ce); #1;
                        offs++;
                        if (req && owner == g) offs_req++;
                        m_off[g] = 1'b1; in_fill[g] = 1'b0;
                        @(posedge clk iff ce); #1;
                        m_adr[g] = 27'($urandom()); m_we[g] = ~m_we[g]; m_be[g] = ~m_be[g];
                        m_wdat[g] = $urandom(); m_burst[g] = 1'b0; m_req[g] = 1'($urandom());
                        repeat ($urandom_range(3, 8)) @(posedge clk iff ce);
                        #1; m_req[g] = 1'b0;
                        @(posedge clk iff ce); #1; m_off[g] = 1'b0;
                        continue;
                    end
                    if (adr !== m_adr[g] || we !== w || be !== b || (w && wdat !== d) ||
                        owner != g)
                        fail($sformatf("cbus_handshake master %0d", g));
                    if (!w && m_rdat !== dev_data(m_adr[g]))
                        fail($sformatf("cbus_rdata master %0d", g));
                    @(negedge clk);
                    m_req[g] = 1'b0;
                    in_fill[g] = (beats == 4) && (k != 3);
                    done[g]++;
                end
                if (beats == 4 && !cut) fills++;
            end
        end
    end

    // Each ready goes to exactly one master, the owner; none to another during a fill.
    always @(posedge clk) if (rst_n) begin
        if ($countones(m_ready) > 1) fail("cbus_handshake: two readies");
        if (|m_ready && !m_ready[owner]) fail("cbus_handshake: ready not to the owner");
        if (|m_ready && |in_fill && !in_fill[owner]) fail("cbus_burst");
    end

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        fork
            wait (done[0] >= N && done[1] >= N && done[2] >= N);
            begin repeat (2000000) @(posedge clk); fail("timeout"); end
        join_any
        $display("check cbus_handshake: %0d cycles", done[0] + done[1] + done[2]);
        $display("check cbus_hold: %0d waiting clocks", hold_checks);
        $display("check cbus_ready_ce: %0d clocks", ce_checks);
        $display("check cbus_ce_only: %0d clocks", ce_checks);
        $display("check cbus_priority: %0d grants", prio_checks);
        $display("check cbus_burst: %0d line fills", fills);
        $display("check cbus_dma: %0d clocks held, %0d other cycles begun", held_n, passed_n);
        if (held_n < 1000 || passed_n < 1000) fail("cbus_dma: too few");
        $display("check cbus_off: %0d resets, %0d with the bus held", offs, offs_req);
        if (offs_req < 50) fail("cbus_off: too few resets during a cycle");
        if (errors != 0) $fatal(1, "ss_cbus_tb: %0d failures", errors);
        $display("ss_cbus_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
