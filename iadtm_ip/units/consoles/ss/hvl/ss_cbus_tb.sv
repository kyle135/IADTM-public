//---------------------------------------------------------------------------------------
//  Self-checking testbench for ss_cbus. Three masters issue random cycles (random
//  address, write or read, byte enables, data, gaps); the device answers after 0-5
//  clocks with data made from the address. Named checks:
//    cbus_handshake  every cycle a master starts ends with exactly one ready to it,
//                    with the device having seen its address, write, enables and data
//    cbus_hold       the device side does not change while a cycle waits for ready
//    cbus_priority   when several masters wait at an idle bus, the lowest index wins
//    cbus_rdata      read data returned to the master is the device's for its address
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ss_cbus_tb;

    logic        clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    logic [2:0]  m_req = '0, m_we = '0, m_ready;
    logic [26:0] m_adr  [3];
    logic [3:0]  m_be   [3];
    logic [31:0] m_wdat [3];
    logic [31:0] m_rdat;
    logic        req, we, ready = 1'b0;
    logic [26:0] adr;
    logic [3:0]  be;
    logic [31:0] wdat, rdat;
    logic [1:0]  owner;

    ss_cbus dut (.i_clk(clk), .i_rst_n(rst_n), .i_m_req(m_req), .i_m_adr(m_adr),
        .i_m_we(m_we), .i_m_be(m_be), .i_m_wdat(m_wdat), .o_m_ready(m_ready),
        .o_m_rdat(m_rdat), .o_req(req), .o_adr(adr), .o_we(we), .o_be(be),
        .o_wdat(wdat), .o_owner(owner), .i_ready(ready), .i_rdat(rdat));

    function automatic logic [31:0] dev_data(input logic [26:0] a);
        return {a[15:0], ~a[15:0]} ^ 32'h5A5A_0F0F;
    endfunction
    assign rdat = dev_data(adr);

    int errors, done [3], prio_checks, hold_checks;   // 2-state: start at 0
    task automatic fail(input string s);
        errors++;
        if (errors <= 20) $display("FAIL %s at %0t", s, $time);
    endtask

    // Device: answers each cycle 0-5 clocks after it appears; checks it holds still.
    initial begin
        int wait_n;
        logic [26:0] a0; logic w0; logic [3:0] b0; logic [31:0] d0;
        forever begin
            @(negedge clk);
            ready = 1'b0;
            if (req) begin
                a0 = adr; w0 = we; b0 = be; d0 = wdat;
                wait_n = $urandom_range(0, 5);
                repeat (wait_n) begin
                    @(negedge clk);
                    hold_checks++;
                    if (!req || adr !== a0 || we !== w0 || be !== b0 || (w0 && wdat !== d0))
                        fail("cbus_hold");
                end
                ready = 1'b1;
            end
        end
    end

    // Priority: on the clock a new cycle is granted, no waiting master of lower index.
    logic busy_q = 1'b0;
    logic [2:0] waiting_q;
    always @(posedge clk) begin
        if (rst_n && req && !busy_q) begin
            prio_checks++;
            for (int i = 0; i < owner; i++)
                if (waiting_q[i]) fail("cbus_priority");
        end
        busy_q    <= req && !(ready);
        waiting_q <= m_req;
    end

    // Masters.
    for (genvar g = 0; g < 3; g++) begin : g_m
        initial begin
            logic [26:0] a; logic w; logic [3:0] b; logic [31:0] d;
            m_adr[g] = '0; m_be[g] = '0; m_wdat[g] = '0;
            @(posedge rst_n);
            for (int n = 0; n < 3000; n++) begin
                repeat ($urandom_range(0, 3)) @(negedge clk);
                a = 27'($urandom()); w = 1'($urandom()); b = 4'($urandom()) | 4'b0001;
                d = $urandom();
                @(negedge clk);
                m_adr[g] = a; m_we[g] = w; m_be[g] = b; m_wdat[g] = d; m_req[g] = 1'b1;
                // Wait for this master's ready (the device raises it after a falling
                // edge and holds it through the rising edge); check what it saw then.
                forever begin
                    @(negedge clk);
                    #1;
                    if (m_ready[g]) break;
                end
                if (adr !== a || we !== w || be !== b || (w && wdat !== d) || owner != g)
                    fail($sformatf("cbus_handshake master %0d", g));
                if (!w && m_rdat !== dev_data(a))
                    fail($sformatf("cbus_rdata master %0d", g));
                @(negedge clk);
                m_req[g] = 1'b0;
                done[g]++;
            end
        end
    end

    // Each ready goes to exactly one master, the owner.
    always @(posedge clk) if (rst_n) begin
        if ($countones(m_ready) > 1) fail("cbus_handshake: two readies");
        if (|m_ready && !m_ready[owner]) fail("cbus_handshake: ready not to the owner");
    end

    initial begin
        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        fork
            wait (done[0] == 3000 && done[1] == 3000 && done[2] == 3000);
            begin repeat (400000) @(posedge clk); fail("timeout"); end
        join_any
        $display("check cbus_handshake: %0d cycles", done[0] + done[1] + done[2]);
        $display("check cbus_hold: %0d waiting clocks", hold_checks);
        $display("check cbus_priority: %0d grants", prio_checks);
        if (errors != 0) $fatal(1, "ss_cbus_tb: %0d failures", errors);
        $display("ss_cbus_tb: PASS");
        $finish;
    end
endmodule
`default_nettype wire
