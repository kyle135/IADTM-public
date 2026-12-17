// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Interrupt sampling and WAI behaviour of the 65C816 core: /NMI edge, /IRQ level and I-flag
// masking (including the CLI/SEI/PLP one-instruction delay), NMI priority, interrupt
// entry latency and pushed frames, and WAI wake-up with the I flag set and clear.
module ricoh_5a22_irq_tb;
    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic irq_n = 1'b1;
    logic nmi_n = 1'b1;
    logic abort_n = 1'b1;
    bit stall_mode = 1'b0;
    logic rdy = 1'b1;
    wire  [7:0] data_in;
    wire  [7:0] data_out;
    wire [23:0] address;
    wire rwb, vda, vpa, vpb, mlb, mx, emulation;

    logic [7:0] memory [0:65535];

    always #5 clk = ~clk;
    always @(negedge clk) rdy <= !stall_mode || ($urandom % 3 != 0);
    assign data_in = memory[address[15:0]];

    rico_5a22 dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_be(1'b1), .i_rdy(rdy),
        .i_irq_n(irq_n), .i_nmi_n(nmi_n), .i_abort_n(abort_n),
        .i_dat(data_in), .o_dat(data_out), .o_adr(address), .o_rd_wr_n(rwb),
        .o_vda(vda), .o_vpa(vpa), .o_vp_n(vpb), .o_ml_n(mlb), .o_mx(mx), .o_e(emulation)
    );

    localparam logic [15:0] NMI_H = 16'h9000;
    localparam logic [15:0] IRQ_H = 16'hA000;
    localparam logic [15:0] ABT_H = 16'hB000;

    int pass_count = 0;
    int fail_count = 0;
    int cycle;

    int nfetch;
    logic [15:0] fetch_adr [0:255];
    int          fetch_cyc [0:255];
    int nwr;
    logic [15:0] wr_adr [0:63];
    logic [7:0]  wr_dat [0:63];

    // Stimulus: a line is driven when the opcode at the trigger address is fetched.
    logic [15:0] nmi_adr, irq_adr, irq_rel_adr;
    int nmi_delay, irq_delay;
    bit nmi_hold;
    logic [15:0] abort_adr;
    int abort_delay, abort_cnt;
    int nmi_cnt, irq_cnt, nmi_rel_cnt;
    int irq_assert_cyc;

    always @(posedge clk) begin
        if (!rst_n) begin
            cycle <= 0; nfetch <= 0; nwr <= 0;
            abort_cnt <= -1; nmi_cnt <= -1; irq_cnt <= -1; nmi_rel_cnt <= -1; irq_assert_cyc <= -1;
        end else if (rdy) begin
            cycle <= cycle + 1;
            if (!rwb && nwr < 64) begin
                wr_adr[nwr] <= address[15:0];
                wr_dat[nwr] <= data_out;
                nwr <= nwr + 1;
            end
            if (!rwb) memory[address[15:0]] <= data_out;
            if (vda && vpa && rwb) begin
                if (nfetch < 256) begin
                    fetch_adr[nfetch] <= address[15:0];
                    fetch_cyc[nfetch] <= cycle;
                    nfetch <= nfetch + 1;
                end
                if (nmi_adr != 0 && address[15:0] == nmi_adr && nmi_cnt < 0) nmi_cnt <= nmi_delay;
                if (irq_adr != 0 && address[15:0] == irq_adr && irq_cnt < 0) irq_cnt <= irq_delay;
                if (abort_adr != 0 && address[15:0] == abort_adr && abort_cnt == -1) abort_cnt <= abort_delay;
                if (irq_rel_adr != 0 && address[15:0] == irq_rel_adr) irq_n <= 1'b1;
            end
            if (abort_cnt > 0) abort_cnt <= abort_cnt - 1;
            else if (abort_cnt == 0) begin
                abort_n <= 1'b0;
                abort_cnt <= -3;
            end
            else if (abort_cnt == -3) begin
                abort_n <= 1'b1;
                abort_cnt <= -2;
            end
            if (nmi_cnt > 0) nmi_cnt <= nmi_cnt - 1;
            else if (nmi_cnt == 0) begin
                nmi_n <= 1'b0;
                nmi_cnt <= -2;
                nmi_rel_cnt <= 2;
            end
            if (irq_cnt > 0) irq_cnt <= irq_cnt - 1;
            else if (irq_cnt == 0) begin
                irq_n <= 1'b0;
                irq_cnt <= -2;
                irq_assert_cyc <= cycle;
            end
            if (nmi_rel_cnt > 0) nmi_rel_cnt <= nmi_rel_cnt - 1;
            else if (nmi_rel_cnt == 0) begin
                if (!nmi_hold) nmi_n <= 1'b1;
                nmi_rel_cnt <= -1;
            end
        end
    end

    function automatic int count_fetch(input logic [15:0] a);
        int n = 0;
        for (int i = 0; i < nfetch; i++) if (fetch_adr[i] == a) n++;
        return n;
    endfunction

    function automatic int first_fetch(input logic [15:0] a);
        for (int i = 0; i < nfetch; i++) if (fetch_adr[i] == a) return i;
        return -1;
    endfunction

    function automatic int cyc_between(input logic [15:0] a, input logic [15:0] b);
        int ia = first_fetch(a);
        int ib = first_fetch(b);
        if (ia < 0 || ib < 0) return -1;
        return fetch_cyc[ib] - fetch_cyc[ia];
    endfunction

    // Clocks between the last opcode fetch before the handler and the handler's fetch.
    function automatic int entry_gap(input logic [15:0] h);
        int ih = first_fetch(h);
        if (ih < 1) return -1;
        return fetch_cyc[ih] - fetch_cyc[ih-1];
    endfunction

    // Address of the last opcode fetched before the handler (the interrupted instruction).
    function automatic logic [15:0] last_before(input logic [15:0] h);
        int ih = first_fetch(h);
        if (ih < 1) return 16'h0000;
        return fetch_adr[ih-1];
    endfunction

    function automatic bit wrote(input logic [15:0] a, input logic [7:0] d);
        for (int i = 0; i < nwr; i++) if (wr_adr[i] == a && wr_dat[i] == d) return 1'b1;
        return 1'b0;
    endfunction

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("[FAIL] %s: got %0d, expected %0d", name, got, expected);
        end
    endtask

    // Program at $8000: native/emulation prologue, I flag, then prog bytes at $8010.
    // Handlers: NMI at $9000 and IRQ at $A000 each run NOP; RTI.
    task automatic start(input bit native, input bit i_set, input logic [7:0] prog [$],
                         input int run_cycles);
        logic [15:0] a;
        for (int i = 0; i < 65536; i++) memory[i] = 8'hEA;
        memory[16'hFFFC] = 8'h00; memory[16'hFFFD] = 8'h80;
        memory[16'hFFEA] = NMI_H[7:0]; memory[16'hFFEB] = NMI_H[15:8];
        memory[16'hFFEE] = IRQ_H[7:0]; memory[16'hFFEF] = IRQ_H[15:8];
        memory[16'hFFFA] = NMI_H[7:0]; memory[16'hFFFB] = NMI_H[15:8];
        memory[16'hFFFE] = IRQ_H[7:0]; memory[16'hFFFF] = IRQ_H[15:8];
        memory[16'hFFE8] = ABT_H[7:0]; memory[16'hFFE9] = ABT_H[15:8];
        memory[16'hFFF8] = ABT_H[7:0]; memory[16'hFFF9] = ABT_H[15:8];
        memory[ABT_H + 1] = 8'h40;
        memory[NMI_H + 1] = 8'h40;                       // NOP; RTI
        memory[IRQ_H + 1] = 8'h40;
        a = 16'h8000;
        if (native) begin memory[a++] = 8'h18; memory[a++] = 8'hFB; end
        memory[a++] = i_set ? 8'h78 : 8'h58;             // SEI / CLI
        memory[a++] = 8'h4C; memory[a++] = 8'h10; memory[a++] = 8'h80;   // JMP $8010
        for (int i = 0; i < prog.size(); i++) memory[16'h8010 + i] = prog[i];

        irq_n = 1'b1; nmi_n = 1'b1; abort_n = 1'b1;
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        repeat (run_cycles) @(posedge clk);
    endtask

    task automatic clear_stim();
        nmi_adr = 0; irq_adr = 0; irq_rel_adr = 0; abort_adr = 0; abort_delay = 0;
        nmi_delay = 0; irq_delay = 0; nmi_hold = 1'b0;
    endtask

    logic [7:0] nops [$];
    logic [7:0] p [$];

    task automatic nop_run(input int n);
        nops.delete();
        for (int i = 0; i < n; i++) nops.push_back(8'hEA);
    endtask

    task automatic dump(input string n);
        $write("%s: fetches", n);
        for (int i = 0; i < nfetch && i < 24; i++) $write(" %04h@%0d", fetch_adr[i], fetch_cyc[i]);
        $write("\n  writes");
        for (int i = 0; i < nwr && i < 12; i++) $write(" %04h=%02h", wr_adr[i], wr_dat[i]);
        $write("\n");
    endtask

    initial begin
        clear_stim();
        nop_run(40);

        // NMI entry after a 2-cycle NOP: 8 cycles native, 7 emulation.
        nmi_adr = 16'h8011;
        start(1, 0, nops, 80);
        dump("native NMI");
        check("native NMI entry cycles", entry_gap(NMI_H), 8);
        check("native NMI pushes PBR", wrote(16'h01FF, 8'h00), 1);
        check("native NMI return PCH", wrote(16'h01FE, 8'h80), 1);
        check("native NMI return PCL", wrote(16'h01FD, last_before(NMI_H)[7:0]), 1);
        check("native NMI pushes P", wrote(16'h01FC, 8'h31), 1);
        clear_stim();

        nmi_adr = 16'h8011;
        start(0, 0, nops, 80);
        dump("emulation NMI");
        check("emulation NMI entry cycles", entry_gap(NMI_H), 7);
        check("emulation NMI return PCH", wrote(16'h01FF, 8'h80), 1);
        check("emulation NMI return PCL", wrote(16'h01FE, last_before(NMI_H)[7:0]), 1);
        check("emulation NMI pushes P with B clear", wrote(16'h01FD, 8'h20), 1);
        clear_stim();

        // A masked IRQ is ignored; an unmasked one is taken once and returns.
        irq_adr = 16'h8011;
        start(1, 1, nops, 80);
        check("IRQ masked by I (native)", count_fetch(IRQ_H), 0);
        clear_stim();
        irq_adr = 16'h8011; irq_rel_adr = IRQ_H + 16'd1;
        start(1, 0, nops, 80);
        dump("native IRQ");
        check("IRQ taken (native)", count_fetch(IRQ_H), 1);
        check("IRQ entry cycles (native)", entry_gap(IRQ_H), 8);
        check("IRQ pushes P with I clear", wrote(16'h01FC, 8'h31), 1);
        check("IRQ resumes after RTI", count_fetch(last_before(IRQ_H)), 2);
        clear_stim();

        // A level-held IRQ is blocked in the handler (I set on entry) and retaken after RTI.
        irq_adr = 16'h8011;
        start(1, 0, nops, 120);
        check("held IRQ retaken after RTI", count_fetch(IRQ_H) >= 2, 1);
        clear_stim();

        // NMI edge is taken once even when /NMI stays low.
        nmi_adr = 16'h8011; nmi_hold = 1'b1;
        start(1, 0, nops, 120);
        check("held NMI taken once", count_fetch(NMI_H), 1);
        clear_stim();

        // NMI wins over a simultaneous IRQ.
        nmi_adr = 16'h8011; irq_adr = 16'h8011;
        start(1, 0, nops, 80);
        check("NMI before IRQ", first_fetch(NMI_H) >= 0 && (first_fetch(IRQ_H) < 0 || first_fetch(NMI_H) < first_fetch(IRQ_H)), 1);
        clear_stim();

        // The interrupt waits for the end of a multi-cycle instruction: LDA $2000 (4 cycles).
        p.delete(); p.push_back(8'hAD); p.push_back(8'h00); p.push_back(8'h20);
        for (int i = 0; i < 20; i++) p.push_back(8'hEA);
        nmi_adr = 16'h8010; nmi_delay = 1;
        start(1, 0, p, 80);
        dump("NMI after LDA");
        check("NMI after LDA abs entry", entry_gap(NMI_H), 8);
        check("NMI after LDA abs returns past operand", wrote(16'h01FD, 8'h13), 1);
        clear_stim();

        // CLI delays IRQ recognition by one instruction.
        p.delete(); p.push_back(8'h58);
        for (int i = 0; i < 20; i++) p.push_back(8'hEA);
        irq_adr = 16'h8003;
        start(1, 1, p, 80);
        dump("CLI delay");
        check("CLI delay: one instruction runs first", last_before(IRQ_H), 16'h8012);
        clear_stim();

        // SEI: an IRQ already pending when SEI executes is still taken after it.
        p.delete(); p.push_back(8'h78);
        for (int i = 0; i < 20; i++) p.push_back(8'hEA);
        irq_adr = 16'h8010;
        start(1, 0, p, 80);
        dump("SEI");
        check("SEI still takes pending IRQ", count_fetch(IRQ_H), 1);
        check("SEI pushed P has I set", wrote(16'h01FC, 8'h35), 1);
        clear_stim();

        // WAI with I set: IRQ wakes the core without a vector; execution continues.
        p.delete(); p.push_back(8'hCB);
        for (int i = 0; i < 20; i++) p.push_back(8'hEA);
        irq_adr = 16'h8010; irq_delay = 10; irq_rel_adr = 16'h8012;
        start(1, 1, p, 80);
        dump("WAI I=1");
        check("WAI I=1: IRQ does not vector", count_fetch(IRQ_H), 0);
        check("WAI I=1: resumes at next opcode", count_fetch(16'h8011), 1);
        check("WAI I=1: wake latency", fetch_cyc[first_fetch(16'h8011)] - irq_assert_cyc, 2);
        clear_stim();

        // WAI with I clear: IRQ vectors, returning to the opcode after WAI.
        irq_adr = 16'h8010; irq_delay = 10; irq_rel_adr = IRQ_H + 16'd1;
        start(1, 0, p, 80);
        dump("WAI I=0");
        check("WAI I=0: IRQ vectors", count_fetch(IRQ_H), 1);
        check("WAI I=0: returns after WAI", wrote(16'h01FD, 8'h11), 1);
        clear_stim();

        // WAI woken by NMI vectors regardless of I.
        nmi_adr = 16'h8010; nmi_delay = 10;
        start(1, 1, p, 80);
        check("WAI I=1: NMI vectors", count_fetch(NMI_H), 1);
        check("WAI I=1: NMI returns after WAI", wrote(16'h01FD, 8'h11), 1);
        clear_stim();

        // WAI takes three cycles before the next opcode when an interrupt is already pending.
        irq_adr = 16'h8010; irq_delay = 0; irq_rel_adr = 16'h8012;
        start(1, 1, p, 80);
        check("WAI with IRQ already low: next opcode after 3 cycles", cyc_between(16'h8010, 16'h8011), 3);
        clear_stim();

        // ABORT during STA $2000 (after LDA #$12): the frame holds the STA address and the
        // vector is $FFE8/$FFF8; RTI re-executes the STA.
        p.delete();
        p.push_back(8'hA9); p.push_back(8'h12); p.push_back(8'h8D); p.push_back(8'h00); p.push_back(8'h20);
        for (int i = 0; i < 20; i++) p.push_back(8'hEA);
        abort_adr = 16'h8012; abort_delay = 1;
        start(1, 0, p, 100);
        dump("ABORT native");
        check("native ABORT vectors", count_fetch(ABT_H), 1);
        check("native ABORT frame holds STA address", wrote(16'h01FD, 8'h12) && wrote(16'h01FE, 8'h80), 1);
        check("native ABORT: STA re-executed after RTI", count_fetch(16'h8012), 2);
        clear_stim();
        abort_adr = 16'h8012; abort_delay = 1;
        start(0, 0, p, 100);
        check("emulation ABORT vectors", count_fetch(ABT_H), 1);
        check("emulation ABORT frame holds STA address", wrote(16'h01FE, 8'h12) && wrote(16'h01FF, 8'h80), 1);
        clear_stim();

        // Interrupt sampling is unaffected by random /RDY wait states.
        stall_mode = 1'b1;
        nop_run(40);
        irq_adr = 16'h8010; irq_delay = 10; irq_rel_adr = IRQ_H + 16'd1;
        p.delete(); p.push_back(8'hCB);
        for (int i = 0; i < 20; i++) p.push_back(8'hEA);
        start(1, 0, p, 300);
        check("stalled WAI I=0: IRQ vectors once", count_fetch(IRQ_H), 1);
        check("stalled WAI I=0: returns after WAI", wrote(16'h01FD, 8'h11), 1);
        clear_stim();
        nmi_adr = 16'h8011;
        start(1, 0, nops, 300);
        check("stalled NMI vectors once", count_fetch(NMI_H), 1);
        check("stalled NMI frame P", wrote(16'h01FC, 8'h31), 1);
        clear_stim();
        stall_mode = 1'b0;

        $display("[ricoh_5a22_irq_tb] %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count == 0) $display("[ricoh_5a22_irq_tb] RESULT: PASS");
        else                 $display("[ricoh_5a22_irq_tb] RESULT: FAIL");
        $finish;
    end
endmodule

`default_nettype wire
