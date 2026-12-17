// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  Self-checking testbench for md_irq. Named checks:
//    irq_reset     no flag pending and /IPL = 111 out of reset
//    irq_priority  every combination of pending flags and enables presents the highest
//                  level that is pending and enabled
//    irq_latch     a request sets its flag with the source disabled; enabling it later
//                  presents the level at once
//    irq_ack       an acknowledge clears only its own level; acknowledges of other
//                  levels (including 0, 1, 3, 5, 7) clear nothing; a request in the
//                  acknowledge clock wins
//    irq_random    20,000 clocks of random requests, enables and acknowledges against
//                  a reference model
//  Failures accumulate; a nonzero count ends with $fatal.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module md_irq_tb;

    logic       clk = 1'b0;
    logic       rst_n = 1'b0;
    logic       vint = 0, hint = 0, ext = 0;
    logic [2:0] ie = 3'b000;                    // {IE2, IE1, IE0}
    logic       iack = 0;
    logic [2:0] lvl = 3'd0;
    logic [2:0] ipl_n;
    logic       vp, hp, ep;

    int failures = 0;

    always #9.312 clk = ~clk;

    md_irq dut (
        .i_clk  ( clk  ), .i_rst_n ( rst_n ),
        .i_vint ( vint ), .i_hint  ( hint  ), .i_ext ( ext ),
        .i_ie0  ( ie[0] ), .i_ie1  ( ie[1] ), .i_ie2 ( ie[2] ),
        .i_iack ( iack ), .i_iack_level ( lvl ),
        .o_ipl_n ( ipl_n ), .o_vint_pend ( vp ), .o_hint_pend ( hp ), .o_ext_pend ( ep )
    );

    // Questa 2021.1 with +acc gives X/Z bits for a size cast applied straight to
    // $urandom (N'($urandom) here). Cast this wrapper instead.
    function automatic int unsigned urand();
        return $urandom();
    endfunction

    task automatic check(input bit ok, input string name, input string msg);
        if (!ok) begin
            failures++;
            if (failures < 40) $display("[md_irq_tb] FAIL %s: %s (t=%0t)", name, msg, $time);
        end
    endtask

    // Reference model.
    bit m_v, m_h, m_e;
    function automatic logic [2:0] ref_level(bit v, bit h, bit e, logic [2:0] en);
        if (v && en[0]) return 3'd6;
        if (h && en[1]) return 3'd4;
        if (e && en[2]) return 3'd2;
        return 3'd0;
    endfunction

    // One clock with the given inputs, then compare (called after a falling edge).
    task automatic step(input bit rv, rh, re, input bit ak, input logic [2:0] al,
                        input string name);
        vint = rv; hint = rh; ext = re; iack = ak; lvl = al;
        @(posedge clk);
        m_v = rv || (m_v && !(ak && al == 3'd6));
        m_h = rh || (m_h && !(ak && al == 3'd4));
        m_e = re || (m_e && !(ak && al == 3'd2));
        @(negedge clk);
        vint = 0; hint = 0; ext = 0; iack = 0;
        #1;
        check({vp, hp, ep} == {m_v, m_h, m_e}, name,
              $sformatf("pending %b, want %b", {vp, hp, ep}, {m_v, m_h, m_e}));
        check(~ipl_n == ref_level(m_v, m_h, m_e, ie), name,
              $sformatf("level %0d, want %0d (pending %b, enables %b)", ~ipl_n,
                        ref_level(m_v, m_h, m_e, ie), {m_v, m_h, m_e}, ie));
    endtask

    task automatic clear_all;
        step(0, 0, 0, 1, 3'd6, "irq_ack");
        step(0, 0, 0, 1, 3'd4, "irq_ack");
        step(0, 0, 0, 1, 3'd2, "irq_ack");
    endtask

    initial begin
        repeat (4) @(negedge clk);
        #1;
        check(ipl_n == 3'b111, "irq_reset", "/IPL asserted in reset");
        rst_n = 1'b1;
        @(negedge clk); #1;
        check(ipl_n == 3'b111 && !vp && !hp && !ep, "irq_reset", "a flag is pending out of reset");
        $display("[md_irq_tb] check irq_reset done");

        // irq_priority: every set of flags with every set of enables.
        for (int f = 0; f < 8; f++) begin
            for (int en = 0; en < 8; en++) begin
                clear_all();
                ie = 3'(en);
                step(f[0], f[1], f[2], 0, 3'd0, "irq_priority");
            end
        end
        $display("[md_irq_tb] check irq_priority done");

        // irq_latch: request while disabled, enable later.
        clear_all();
        ie = 3'b000;
        step(1, 1, 1, 0, 3'd0, "irq_latch");
        check(ipl_n == 3'b111, "irq_latch", "a disabled source presented a level");
        ie = 3'b100; #1;
        check(~ipl_n == 3'd2, "irq_latch", "enabling the external source");
        ie = 3'b110; #1;
        check(~ipl_n == 3'd4, "irq_latch", "enabling the H source");
        ie = 3'b111; #1;
        check(~ipl_n == 3'd6, "irq_latch", "enabling the V source");
        $display("[md_irq_tb] check irq_latch done");

        // irq_ack: only the acknowledged level clears.
        for (int l = 0; l < 8; l++) begin
            clear_all();
            step(1, 1, 1, 0, 3'd0, "irq_ack");
            step(0, 0, 0, 1, 3'(l), "irq_ack");
        end
        clear_all();
        step(1, 1, 1, 0, 3'd0, "irq_ack");
        step(1, 0, 0, 1, 3'd6, "irq_ack");      // Request wins over its acknowledge
        check(vp, "irq_ack", "V request in the acknowledge clock was lost");
        step(0, 1, 0, 1, 3'd4, "irq_ack");
        check(hp, "irq_ack", "H request in the acknowledge clock was lost");
        $display("[md_irq_tb] check irq_ack done");

        // irq_random
        for (int k = 0; k < 20000; k++) begin
            if (($urandom % 16) == 0) ie = 3'(urand());
            step(($urandom % 10) == 0, ($urandom % 10) == 0, ($urandom % 10) == 0,
                 ($urandom % 3) == 0, 3'(urand()), "irq_random");
        end
        $display("[md_irq_tb] check irq_random done");

        if (failures != 0) $fatal(1, "[md_irq_tb] FAIL: %0d check(s) failed", failures);
        $display("[md_irq_tb] PASS: irq_reset, irq_priority, irq_latch, irq_ack, irq_random");
        $finish;
    end

endmodule : md_irq_tb
`default_nettype wire
