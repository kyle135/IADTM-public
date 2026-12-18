// Author: Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
//
// mos_6502_timing_tb: directed checks of NMOS 6502 timing that the NES Gate X ROMs
// (nestest, instr_timing, cpu_interrupts_v2) only check from software. Expectations are
// the documented NMOS behaviour (nesdev "CPU interrupts", "6502 cycle times"), not the
// core's:
//   1. Official instructions' cycle counts, opcode fetch to opcode fetch (JSR 6, RTS 6,
//      PHA/PHP 3, PLA/PLP 4, RTI 6, BRK 7, JMP 3, JMP (ind) 5, zp,X RMW 6, abs,X RMW 7,
//      STA (zp,X) 6, LDA (zp),Y 5/6, STA abs,X 5, branches 2/3/4, IRQ/NMI 7).
//   2. P as pushed: B clear for IRQ and NMI, set for BRK and PHP; bit 5 always set.
//   3. Interrupt polling: at the end of an instruction's second-to-last cycle; a taken
//      branch that stays in its page polls only before its second cycle; CLI and SEI
//      poll before they change I, RTI after it restores I; an NMI in the first four
//      cycles of BRK hijacks it (NMI vector, B set); the interrupt sequence itself does
//      not poll, so the handler's first instruction runs before a pending NMI; an NMI
//      pulse wholly inside a RDY stall is kept and taken.
// Interrupt timing is read from the return address the interrupt pushes: it names the
// instruction the interrupt came after.
`timescale 1ns/1ps
`default_nettype none

module mos_6502_timing_tb;
    logic        clk;
    logic        rst_n;
    logic        irq_n;
    logic        nmi_n;
    logic        rdy_n;                     // RDY (active-low stall), held by the bench
    wire  [7:0]  cpu_din;
    wire  [7:0]  cpu_dout;
    wire  [15:0] cpu_adr;
    wire         cpu_rw_n;
    wire         cpu_sync;

    logic [7:0]  mem [0:65535];
    int          cyc;                       // CPU cycles since reset was released
    int          fails;

    // SYNC (opcode fetch) cycles: address and cycle number
    int          n_sync;
    logic [15:0] sync_adr [0:4095];
    int          sync_cyc [0:4095];

    // Interrupt injection: in the cycle `inj_off` after the opcode fetch of `inj_pc`
    // (offset 0 is the fetch), IRQ goes low (and stays low) or NMI falls (for 3 cycles).
    logic        inj_armed;
    logic [15:0] inj_pc;
    int          inj_off;
    logic        inj_nmi;
    int          inj_base;
    int          nmi_low_until;

    mos_6502 #(.DECIMAL_ENABLE(1'b0)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_phi1(1'b0), .i_m2_ext(1'b1),
        .i_irq_n(irq_n), .i_nmi_n(nmi_n), .i_ready_n(rdy_n), .i_so_n(1'b1),
        .i_dat(cpu_din), .o_dat(cpu_dout), .o_adr(cpu_adr),
        .o_rd_wr_n(cpu_rw_n), .o_sync(cpu_sync), .o_phi2_stopped()
    );

    assign cpu_din = mem[cpu_adr];

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n) begin
            if (!cpu_rw_n && rdy_n)
                mem[cpu_adr] <= cpu_dout;
            cyc <= cyc + 1;
        end
    end

    // Sample in the middle of each cycle: record fetches, drive the injected interrupt.
    always @(negedge clk) begin
        if (rst_n) begin
            if (cpu_sync && rdy_n && (n_sync < 4096)) begin
                sync_adr[n_sync] = cpu_adr;
                sync_cyc[n_sync] = cyc;
                n_sync = n_sync + 1;
            end
            if (inj_armed && cpu_sync && (cpu_adr == inj_pc) && (inj_base < 0))
                inj_base = cyc;
            if (inj_armed && (inj_base >= 0) && (cyc == inj_base + inj_off)) begin
                if (inj_nmi) begin
                    nmi_n = 1'b0;
                    nmi_low_until = cyc + 3;
                end else
                    irq_n = 1'b0;
                inj_armed = 1'b0;
            end
            if (!nmi_n && (cyc >= nmi_low_until) && (nmi_low_until >= 0))
                nmi_n = 1'b1;
        end
    end

    task automatic fail(input string msg);
        begin
            $display("FAIL: %0s", msg);
            fails = fails + 1;
        end
    endtask

    // Clear memory to NOPs, set the vectors: reset $8000, NMI $9100, IRQ/BRK $9000.
    task automatic clear_mem();
        begin
            for (int a = 0; a < 65536; a++) mem[a] = 8'hEA;
            for (int a = 16'h0100; a < 16'h0200; a++) mem[a] = 8'h00;
            mem[16'hFFFC] = 8'h00; mem[16'hFFFD] = 8'h80;
            mem[16'hFFFA] = 8'h00; mem[16'hFFFB] = 8'h91;
            mem[16'hFFFE] = 8'h00; mem[16'hFFFF] = 8'h90;
            // Handlers: NOP, then JMP to themselves.
            mem[16'h9000] = 8'hEA; mem[16'h9001] = 8'h4C; mem[16'h9002] = 8'h01; mem[16'h9003] = 8'h90;
            mem[16'h9100] = 8'hEA; mem[16'h9101] = 8'h4C; mem[16'h9102] = 8'h01; mem[16'h9103] = 8'h91;
        end
    endtask

    // Load bytes at an address.
    task automatic poke(input logic [15:0] adr, input logic [7:0] b0, input int n = 1,
                        input logic [7:0] b1 = 8'h00, input logic [7:0] b2 = 8'h00);
        begin
            mem[adr] = b0;
            if (n > 1) mem[adr + 16'd1] = b1;
            if (n > 2) mem[adr + 16'd2] = b2;
        end
    endtask

    task automatic run(input int cycles);
        begin
            n_sync = 0;
            cyc = 0;
            inj_base = -1;
            nmi_low_until = -1;
            irq_n = 1'b1;
            nmi_n = 1'b1;
            rdy_n = 1'b1;
            rst_n = 1'b0;
            repeat (3) @(posedge clk);
            @(negedge clk);
            rst_n = 1'b1;
            repeat (cycles) @(posedge clk);
            @(negedge clk);
            inj_armed = 1'b0;
        end
    endtask

    // Cycles from the fetch of the first instruction at `adr` to the next fetch.
    function automatic int cycles_at(input logic [15:0] adr);
        for (int i = 0; i + 1 < n_sync; i++)
            if (sync_adr[i] == adr) return sync_cyc[i + 1] - sync_cyc[i];
        return -1;
    endfunction

    function automatic logic fetched(input logic [15:0] adr);
        for (int i = 0; i < n_sync; i++)
            if (sync_adr[i] == adr) return 1'b1;
        return 1'b0;
    endfunction

    // The interrupt pushed this return address (PCH at $01FF, PCL at $01FE; S = $FF).
    task automatic check_return(input logic [15:0] expected, input string what);
        logic [15:0] got;
        begin
            got = {mem[16'h01FF], mem[16'h01FE]};
            if (got !== expected)
                fail($sformatf("%0s: interrupt pushed return address %04h, expected %04h",
                               what, got, expected));
        end
    endtask

    // Common program head: LDX #$FF; TXS (S = $FF) at $8000, then `body` at $8003.
    task automatic head();
        begin
            poke(16'h8000, 8'hA2, 2, 8'hFF);    // LDX #$FF
            poke(16'h8002, 8'h9A);              // TXS
        end
    endtask

    // One polling case: an instruction at $8010 (preceded by CLI or SEI at $800F), the
    // interrupt injected at `off`; the pushed return address must be `ret`.
    task automatic poll_case(input logic [7:0] i_flag_op, input logic [7:0] op0,
                             input int n, input logic [7:0] op1, input logic [7:0] op2,
                             input int off, input logic use_nmi, input logic [15:0] ret,
                             input string what);
        begin
            clear_mem();
            head();
            poke(16'h800F, i_flag_op);
            poke(16'h8010, op0, n, op1, op2);
            poke(16'h0010, 8'h00);
            inj_armed = 1'b1; inj_pc = 16'h8010; inj_off = off; inj_nmi = use_nmi;
            run(80);
            check_return(ret, what);
        end
    endtask

    initial begin
        fails = 0;
        inj_armed = 1'b0;
        irq_n = 1'b1;
        nmi_n = 1'b1;
        rdy_n = 1'b1;
        rst_n = 1'b0;

        //---------------------------------------------------------------------------
        // 1. Cycle counts
        //---------------------------------------------------------------------------
        clear_mem();
        head();
        poke(16'h8003, 8'h20, 3, 8'h00, 8'hA0);     // JSR $A000          6
        mem[16'hA000] = 8'h60;                      //   RTS              6
        poke(16'h8006, 8'h48);                      // PHA                3
        poke(16'h8007, 8'h68);                      // PLA                4
        poke(16'h8008, 8'h08);                      // PHP                3
        poke(16'h8009, 8'h28);                      // PLP                4
        poke(16'h800A, 8'h4C, 3, 8'h10, 8'h80);     // JMP $8010          3
        poke(16'h8010, 8'h6C, 3, 8'h00, 8'h02);     // JMP ($0200)        5
        mem[16'h0200] = 8'h20; mem[16'h0201] = 8'h80;
        poke(16'h8020, 8'hA2, 2, 8'h01);            // LDX #$01           2
        poke(16'h8022, 8'h16, 2, 8'h10);            // ASL $10,X          6
        poke(16'h8024, 8'hFE, 3, 8'h00, 8'h03);     // INC $0300,X        7
        poke(16'h8027, 8'h81, 2, 8'h20);            // STA ($20,X)        6
        mem[16'h0021] = 8'h00; mem[16'h0022] = 8'h04;
        poke(16'h8029, 8'hA0, 2, 8'h01);            // LDY #$01           2
        poke(16'h802B, 8'hB1, 2, 8'h30);            // LDA ($30),Y        5 (no cross)
        mem[16'h0030] = 8'h00; mem[16'h0031] = 8'h05;
        poke(16'h802D, 8'hB1, 2, 8'h32);            // LDA ($32),Y        6 (cross)
        mem[16'h0032] = 8'hFF; mem[16'h0033] = 8'h05;
        poke(16'h802F, 8'h9D, 3, 8'h00, 8'h06);     // STA $0600,X        5
        poke(16'h8032, 8'hA9, 2, 8'h00);            // LDA #$00           2 (Z set)
        poke(16'h8034, 8'hD0, 2, 8'h10);            // BNE (not taken)    2
        poke(16'h8036, 8'hF0, 2, 8'h02);            // BEQ +2 (taken)     3 -> $803A
        poke(16'h803A, 8'h4C, 3, 8'hFD, 8'h80);     // JMP $80FD          3
        poke(16'h80FD, 8'hF0, 2, 8'h01);            // BEQ +1 (crosses)   4 -> $8100
        poke(16'h8100, 8'h00, 2, 8'hEA);            // BRK (+ pad)        7 -> $9000
        mem[16'h9000] = 8'h40;                      //   RTI              6 -> $8102
        poke(16'h8102, 8'h4C, 3, 8'h02, 8'h81);     // JMP $8102
        run(200);
        begin
            int exp [string];
            logic [15:0] at [string];
            exp["JSR abs"] = 6;      at["JSR abs"] = 16'h8003;
            exp["RTS"] = 6;          at["RTS"] = 16'hA000;
            exp["PHA"] = 3;          at["PHA"] = 16'h8006;
            exp["PLA"] = 4;          at["PLA"] = 16'h8007;
            exp["PHP"] = 3;          at["PHP"] = 16'h8008;
            exp["PLP"] = 4;          at["PLP"] = 16'h8009;
            exp["JMP abs"] = 3;      at["JMP abs"] = 16'h800A;
            exp["JMP (ind)"] = 5;    at["JMP (ind)"] = 16'h8010;
            exp["LDX #"] = 2;        at["LDX #"] = 16'h8020;
            exp["ASL zp,X"] = 6;     at["ASL zp,X"] = 16'h8022;
            exp["INC abs,X"] = 7;    at["INC abs,X"] = 16'h8024;
            exp["STA (zp,X)"] = 6;   at["STA (zp,X)"] = 16'h8027;
            exp["LDA (zp),Y"] = 5;   at["LDA (zp),Y"] = 16'h802B;
            exp["LDA (zp),Y+1"] = 6; at["LDA (zp),Y+1"] = 16'h802D;
            exp["STA abs,X"] = 5;    at["STA abs,X"] = 16'h802F;
            exp["BNE not taken"] = 2; at["BNE not taken"] = 16'h8034;
            exp["BEQ taken"] = 3;    at["BEQ taken"] = 16'h8036;
            exp["BEQ taken, page"] = 4; at["BEQ taken, page"] = 16'h80FD;
            exp["BRK"] = 7;          at["BRK"] = 16'h8100;
            exp["RTI"] = 6;          at["RTI"] = 16'h9000;
            foreach (exp[k]) begin
                int got;
                got = cycles_at(at[k]);
                if (got != exp[k])
                    fail($sformatf("%0s at %04h took %0d cycles, expected %0d", k, at[k], got, exp[k]));
            end
            if (!fetched(16'h803A)) fail("BEQ taken did not reach $803A");
            if (!fetched(16'h8100)) fail("BEQ across the page did not reach $8100");
            if (!fetched(16'h8102)) fail("RTI did not return past BRK's padding byte");
            // BRK pushed P with B and bit 5 set (S was $FC after JSR/RTS/pushes: $FF..)
            if ((mem[16'h01FD] & 8'h30) != 8'h30)
                fail($sformatf("BRK pushed P=%02h, B and bit 5 must be set", mem[16'h01FD]));
        end

        // PHP pushes B set; IRQ and NMI push B clear (bit 5 set); both take 7 cycles.
        clear_mem();
        head();
        poke(16'h8003, 8'h08);                      // PHP
        poke(16'h8004, 8'h58);                      // CLI
        run(20);
        if ((mem[16'h01FF] & 8'h30) != 8'h30)
            fail($sformatf("PHP pushed P=%02h, B and bit 5 must be set", mem[16'h01FF]));

        clear_mem();
        head();
        poke(16'h8003, 8'h58);                      // CLI
        inj_armed = 1'b1; inj_pc = 16'h8004; inj_off = 0; inj_nmi = 1'b0;
        run(60);
        if ((mem[16'h01FD] & 8'h30) != 8'h20)
            fail($sformatf("IRQ pushed P=%02h, B must be clear and bit 5 set", mem[16'h01FD]));
        begin
            // NOP at $8004 (2 cycles), then the 7-cycle sequence (its first cycle the
            // discarded fetch of $8005, with or without SYNC), then the handler's fetch.
            int vec, n4;
            vec = -1; n4 = -1;
            for (int i = 0; i < n_sync; i++) begin
                if ((sync_adr[i] == 16'h8004) && (n4 < 0)) n4 = i;
                if ((sync_adr[i] == 16'h9000) && (vec < 0)) vec = i;
            end
            if ((vec < 0) || (n4 < 0) || (sync_cyc[vec] - sync_cyc[n4] != 2 + 7))
                fail("IRQ after a NOP: NOP and the interrupt sequence are not 2 + 7 cycles");
        end

        clear_mem();
        head();
        inj_armed = 1'b1; inj_pc = 16'h8004; inj_off = 0; inj_nmi = 1'b1;
        run(60);
        if ((mem[16'h01FD] & 8'h30) != 8'h20)
            fail($sformatf("NMI pushed P=%02h, B must be clear and bit 5 set", mem[16'h01FD]));
        if (!fetched(16'h9100)) fail("NMI did not use the NMI vector");

        //---------------------------------------------------------------------------
        // 3. Polling
        //---------------------------------------------------------------------------
        // NOP (2 cycles): an IRQ by the end of cycle 0 is taken after it; one in its
        // last cycle waits for the next instruction.
        poll_case(8'h58, 8'hEA, 1, 8'h00, 8'h00, 0, 1'b0, 16'h8011, "NOP, IRQ in cycle 1 of 2");
        poll_case(8'h58, 8'hEA, 1, 8'h00, 8'h00, 1, 1'b0, 16'h8012, "NOP, IRQ in its last cycle");
        // LDA zp (3 cycles): polled at the end of cycle 2.
        poll_case(8'h58, 8'hA5, 2, 8'h10, 8'h00, 1, 1'b0, 16'h8012, "LDA zp, IRQ in cycle 2 of 3");
        poll_case(8'h58, 8'hA5, 2, 8'h10, 8'h00, 2, 1'b0, 16'h8013, "LDA zp, IRQ in its last cycle");
        // INC abs (6 cycles): polled at the end of cycle 5.
        poll_case(8'h58, 8'hEE, 3, 8'h10, 8'h00, 4, 1'b0, 16'h8013, "INC abs, IRQ in cycle 5 of 6");
        poll_case(8'h58, 8'hEE, 3, 8'h10, 8'h00, 5, 1'b0, 16'h8014, "INC abs, IRQ in its last cycle");
        // Taken branch in its page (3 cycles): polled before cycle 2 only, so an IRQ in
        // cycle 2 waits one instruction (as one in cycle 3 does); one in cycle 1 does not.
        // (Z is clear after LDX #$FF, so BNE is taken: $8010 BNE +0 -> $8012.)
        poll_case(8'h58, 8'hD0, 2, 8'h00, 8'h00, 0, 1'b0, 16'h8012, "taken BNE, IRQ in cycle 1");
        poll_case(8'h58, 8'hD0, 2, 8'h00, 8'h00, 1, 1'b0, 16'h8013, "taken BNE in its page, IRQ in cycle 2 (not polled)");
        // The NMI follows the same rule.
        poll_case(8'h58, 8'hD0, 2, 8'h00, 8'h00, 1, 1'b1, 16'h8013, "taken BNE in its page, NMI in cycle 2 (not polled)");
        // Not taken branch (2 cycles): an ordinary 2-cycle instruction. (BEQ, Z clear.)
        poll_case(8'h58, 8'hF0, 2, 8'h00, 8'h00, 0, 1'b0, 16'h8012, "BEQ not taken, IRQ in cycle 1");
        poll_case(8'h58, 8'hF0, 2, 8'h00, 8'h00, 1, 1'b0, 16'h8013, "BEQ not taken, IRQ in its last cycle");

        // CLI with an IRQ already low: CLI polls before it clears I, so one more
        // instruction runs (return address after it). SEI with I clear: the IRQ is taken
        // right after SEI.
        clear_mem();
        head();
        poke(16'h8003, 8'h58);                      // CLI  (IRQ low since cycle 0 of LDX)
        inj_armed = 1'b1; inj_pc = 16'h8000; inj_off = 0; inj_nmi = 1'b0;
        mem[16'h8000] = 8'hA2;
        run(60);
        check_return(16'h8005, "CLI with the IRQ low: one instruction runs after CLI");

        clear_mem();
        head();
        poke(16'h8003, 8'h58);                      // CLI
        poke(16'h8004, 8'hEA);                      // NOP
        poke(16'h8005, 8'h78);                      // SEI (IRQ low from its first cycle)
        inj_armed = 1'b1; inj_pc = 16'h8005; inj_off = 0; inj_nmi = 1'b0;
        run(60);
        check_return(16'h8006, "SEI with the IRQ low: the IRQ is taken right after SEI");

        // RTI restores I before it polls: an IRQ that went low in the handler (I set)
        // is taken right after RTI, before the instruction at the return address runs.
        // (The IRQ stays low, so it is taken again after every RTI: INC $50 at the
        // return address must never run.)
        clear_mem();
        head();
        poke(16'h8003, 8'h58);                      // CLI (BRK pushes P with I clear)
        poke(16'h8004, 8'h00, 2, 8'hEA);            // BRK -> $9000 (I set)
        mem[16'h9000] = 8'h40;                      //   RTI -> $8006, I clear again
        poke(16'h8006, 8'hE6, 2, 8'h50);            // INC $50
        mem[16'h0050] = 8'h00;
        inj_armed = 1'b1; inj_pc = 16'h9000; inj_off = 1; inj_nmi = 1'b0;
        run(60);
        if (mem[16'h0050] !== 8'h00)
            fail("RTI with the IRQ low: the instruction at the return address ran before the IRQ");
        check_return(16'h8006, "IRQ right after RTI");

        // Hijack: an NMI in the first four cycles of BRK sends it through the NMI vector,
        // with B set in the pushed P; an NMI in cycle 6 does not, and is taken only after
        // the BRK handler's first instruction (no poll after an interrupt sequence).
        for (int off = 1; off <= 3; off++) begin
            clear_mem();
            head();
            poke(16'h8003, 8'h00, 2, 8'hEA);        // BRK
            inj_armed = 1'b1; inj_pc = 16'h8003; inj_off = off; inj_nmi = 1'b1;
            run(40);
            if (fetched(16'h9000))
                fail($sformatf("NMI in BRK cycle %0d: BRK went through the IRQ vector", off + 1));
            if (!fetched(16'h9100))
                fail($sformatf("NMI in BRK cycle %0d: the NMI vector was not used", off + 1));
            if ((mem[16'h01FD] & 8'h30) != 8'h30)
                fail($sformatf("NMI in BRK cycle %0d: pushed P=%02h, B must stay set", off + 1, mem[16'h01FD]));
            check_return(16'h8005, $sformatf("NMI hijacking BRK (cycle %0d)", off + 1));
        end
        clear_mem();
        head();
        poke(16'h8003, 8'h00, 2, 8'hEA);            // BRK
        inj_armed = 1'b1; inj_pc = 16'h8003; inj_off = 5; inj_nmi = 1'b1;
        run(60);
        if (!fetched(16'h9000))
            fail("NMI in BRK cycle 6: BRK must keep the IRQ/BRK vector");
        if (!fetched(16'h9100))
            fail("NMI in BRK cycle 6 was lost");
        // The NMI pushed the address after the handler's first instruction (NOP at $9000).
        if ({mem[16'h01FC], mem[16'h01FB]} !== 16'h9001)
            fail($sformatf("NMI pending at the end of BRK: pushed %02h%02h, expected 9001 (one handler instruction first)",
                           mem[16'h01FC], mem[16'h01FB]));

        // RDY: the NMI edge detector keeps running while RDY holds the CPU. An NMI pulse
        // that starts and ends inside a stall of NOP's opcode fetch is still taken, after
        // that NOP (the stall delays the instruction, not the poll's outcome).
        clear_mem();
        head();
        inj_armed = 1'b0;
        fork
            run(80);
            begin
                // wait for the fetch of $8010, stall it 10 cycles, NMI low for cycles 3-5
                @(negedge clk);
                while (!(rst_n && cpu_sync && (cpu_adr == 16'h8010))) @(negedge clk);
                rdy_n = 1'b0;
                repeat (3) @(negedge clk);
                nmi_n = 1'b0;
                repeat (3) @(negedge clk);
                nmi_n = 1'b1;
                repeat (4) @(negedge clk);
                rdy_n = 1'b1;
            end
        join
        if (!fetched(16'h9100))
            fail("an NMI pulse inside a RDY stall was lost");
        check_return(16'h8011, "NMI pulse inside a RDY stall of NOP's fetch");

        if (fails == 0)
            $display("PASS: mos_6502 timing: cycle counts, pushed B flag, interrupt polling and hijack");
        else
            $fatal(1, "FAIL: mos_6502 timing: %0d failure(s)", fails);
        $finish;
    end
endmodule

`default_nettype wire
