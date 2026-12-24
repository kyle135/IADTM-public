// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Gate 9 system regression: the whole CPU running a real program (a 100-iteration
// BSR/RTS/DBF loop, then straight-line code) while the testbench plays the other
// parties on the bus. Every unexpected exception vector points at BAD.
//   ARB   another master requests the bus mid-loop: /BG follows /BR in 3 bus states,
//         the CPU finishes its cycle and floats (o_bus_oe_n high, no /AS) for as long
//         as /BGACK is held, then resumes; the loop's results are still exact
//   HALT  /HALT held mid-loop: the CPU finishes its cycle, floats and runs no cycle
//         until /HALT is released
//   RERUN the first fetch of one instruction is answered with /BERR+/HALT: the CPU
//         floats until /HALT is released and reruns the same fetch -- no bus-error
//         exception, and the instruction executes once
//   M6800 CHK reads its bound from an M6800 peripheral (/VPA, data valid only while E
//         is high): /VMA asserts, the value read is right, and the bounds check uses it
//   TAS   another master requests the bus during TAS's read: /BG comes, but /AS stays
//         asserted and the CPU floats only after TAS's write, one bus cycle in all; then
//         TAS on the M6800 peripheral, also one cycle with /VMA in each half
//   DBF   double bus fault: SSP points into unmapped memory, then a fetch bus-errors;
//         stacking the bus-error frame bus-errors too, so the CPU drives /HALT low,
//         floats the bus and runs no further cycle, and takes no exception
module mot_68000_bus_tb;
    logic clk;
    logic rst_n;
    logic dtack_n;
    logic [2:0] ipl_n;
    logic berr_n;
    logic br_n;
    logic bgack_n;
    logic vpa_n;
    logic as_n;
    logic rd_wr_n;
    logic uds_n;
    logic lds_n;
    logic [23:1] adr;
    tri [15:0] dat;
    logic [2:0] fc;
    logic bg_n;
    logic e;
    logic vma_n;
    tri1 halt_n;                                   // /HALT pull-up
    logic cpu_clk;
    logic bus_oe_n;
    logic halted;                                  // o_halted: the double fault, as a plain signal
    logic [15:0] mem [0:32767];

    localparam logic [31:0] STACK_BASE = 32'h0000F000;
    localparam logic [31:0] MAIN       = 32'h00001000;
    localparam logic [31:0] V6_TARGET  = 32'h00002600; // CHK: RTE
    localparam logic [31:0] BAD        = 32'h00002F00;
    localparam logic [31:0] RERUN_ADR  = 32'h00003000; // first fetch here is rerun
    localparam logic [31:0] PERIPH_ADR = 32'h0000A000; // M6800 peripheral register
    localparam logic [31:0] TAS_ADR    = 32'h0000B000; // TAS semaphore
    localparam logic [31:0] POISON_LO  = 32'h00008000; // unmapped: /BERR
    localparam logic [31:0] POISON_HI  = 32'h00008FFF;

    logic [31:0] at;
    logic [31:0] a_sub, a_after_loop, a_chk_in, a_chk_out, a_df, a_tas_out;
    logic        tb_halt;                          // Test drives /HALT low
    logic        rr_hold, rr_done;                 // Rerun: /HALT held after /BERR+/HALT
    int          rr_count, rr_fetches;
    logic        r_as_prev;
    int          tas_cycles, tas_writes, per_cycles, per_vma;
    logic        r_vma_prev;
    logic        periph_cycle_seen_vma;
    int          n_chk_traps;
    logic [31:0] r_pc_prev;
    logic        w_poison, w_periph, w_rr_first;
    logic [23:0] w_badr;

    assign w_badr     = {adr, 1'b0};
    assign w_poison   = !as_n && (w_badr >= POISON_LO[23:0]) && (w_badr <= POISON_HI[23:0]);
    assign w_periph   = !as_n && (w_badr == PERIPH_ADR[23:0]);
    // /BERR (with /HALT) is held for the whole first attempt, until /AS negates.
    assign w_rr_first = !as_n && (w_badr == RERUN_ADR[23:0]) && !rr_done;
    assign berr_n  = !(w_poison || w_rr_first);
    assign vpa_n   = !w_periph;
    assign dtack_n = as_n || w_poison || w_periph || w_rr_first;
    assign halt_n  = (tb_halt || rr_hold || w_rr_first) ? 1'b0 : 1'bz;
    assign dat = (!as_n && rd_wr_n) ? (w_periph ? (e ? 16'd20 : 16'hBAD0) : mem[adr[15:1]])
                                    : 16'hzzzz;

    mot_68000 dut (
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_ce       ( 1'b1          ),
        .o_as_n       ( as_n       ),
        .o_rd_wr_n    ( rd_wr_n    ),
        .o_uds_n      ( uds_n      ),
        .o_lds_n      ( lds_n      ),
        .i_dtack_n    ( dtack_n    ),
        .o_adr        ( adr        ),
        .t_dat        ( dat        ),
        .o_fc         ( fc         ),
        .i_ipl_n      ( ipl_n      ),
        .i_berr_n     ( berr_n     ),
        .t_halt_n     ( halt_n     ),
        .i_br_n       ( br_n       ),
        .o_bg_n       ( bg_n       ),
        .i_bgack_n    ( bgack_n    ),
        .o_e          ( e          ),
        .o_vma_n      ( vma_n      ),
        .i_vpa_n      ( vpa_n      ),
        .o_clk        ( cpu_clk    ),
        .o_bus_oe_n   ( bus_oe_n   ),
        .o_halted     ( halted     )
    );

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n && !w_poison) mem[adr[15:1]] <= dat;
    end

    // o_halted rises with the double fault and at no other time
    always @(posedge clk) if (rst_n && halted !== dut.r_double_fault)
        $fatal(1, "o_halted %b, double fault %b", halted, dut.r_double_fault);

    // Rerun responder: /BERR+/HALT on the first fetch of RERUN_ADR, then /HALT held for
    // a while after the CPU has ended that cycle.
    always @(posedge clk) begin
        if (w_rr_first) begin
            rr_hold  <= 1'b1;
            rr_count <= 12;
        end else if (rr_hold && as_n) begin
            if (rr_count == 0) begin rr_hold <= 1'b0; rr_done <= 1'b1; end
            else rr_count <= rr_count - 1;
        end
    end
    always @(posedge clk) begin
        if (!as_n && !r_as_prev && (w_badr == RERUN_ADR[23:0])) rr_fetches <= rr_fetches + 1;
        if (w_periph && !vma_n) periph_cycle_seen_vma <= 1'b1;
        if (!as_n && !r_as_prev && (w_badr == TAS_ADR[23:0])) tas_cycles <= tas_cycles + 1;
        if (!as_n && !rd_wr_n && !uds_n && (w_badr == TAS_ADR[23:0])) tas_writes <= tas_writes + 1;
        if (w_periph && !r_as_prev) per_cycles <= per_cycles + 1;
        if (!vma_n && r_vma_prev)   per_vma    <= per_vma + 1;
        r_vma_prev <= vma_n;
        r_as_prev <= !as_n;
    end

    always @(posedge clk) begin
        if (dut.u_program_counter.o_pc === BAD)
            $fatal(1, "an unexpected exception vector was taken (PC reached BAD)");
        r_pc_prev <= dut.u_program_counter.o_pc;
        if (rst_n && dut.u_program_counter.o_pc === V6_TARGET && r_pc_prev !== V6_TARGET)
            n_chk_traps <= n_chk_traps + 1;
        // The CPU never strobes the bus while its outputs are released.
        if (rst_n && bus_oe_n && !as_n)
            $fatal(1, "/AS asserted while the bus was released");
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic tick;
        @(posedge clk);
        #1;
    endtask

    task automatic wait_pc(input logic [31:0] target);
        int timeout;
        timeout = 0;
        while (dut.u_program_counter.o_pc !== target) begin
            tick;
            if (++timeout > 60000)
                $fatal(1, "wait_pc timeout: PC stuck at %h, expected %h",
                       dut.u_program_counter.o_pc, target);
        end
    endtask

    task automatic emit(input logic [15:0] w);
        mem[at[15:1]] = w;
        at = at + 32'd2;
    endtask

    task automatic put_vector(input int v, input logic [31:0] target);
        mem[v*2]   = target[31:16];
        mem[v*2+1] = target[15:0];
    endtask

    // Wait for the CPU to finish any cycle in progress and float the bus.
    task automatic wait_released(input string name);
        int timeout;
        timeout = 0;
        while (!(as_n && bus_oe_n)) begin
            tick;
            if (++timeout > 60) $fatal(1, "%s: CPU never released the bus", name);
        end
    endtask

    // (A counter declared in the task rather than a for-loop variable: Icarus 11
    // mis-elaborates this DUT's unpacked register-array ports when an automatic task
    // declares `for (int i ...)`.)
    task automatic expect_quiet(input string name, input int states);
        int n;
        n = 0;
        while (n < states) begin
            if (!as_n || !bus_oe_n) $fatal(1, "%s: CPU used the bus (AS %b, oe_n %b)", name, as_n, bus_oe_n);
            tick;
            n++;
        end
    endtask

    task automatic expect_resume(input string name);
        int timeout;
        timeout = 0;
        while (as_n) begin
            tick;
            if (++timeout > 60) $fatal(1, "%s: CPU did not resume", name);
        end
        if (bus_oe_n) $fatal(1, "%s: CPU resumed with the bus released", name);
    endtask

    // Reset with an odd SSP and op as the first instruction: the CPU halts without writing.
    task automatic odd_halt(input string name, input logic [15:0] op, input logic irq);
        int n;
        rst_n = 1'b0;
        put_vector(0, STACK_BASE + 32'd1);
        put_vector(1, MAIN);
        mem[MAIN[15:1]] = op;
        repeat (4) tick;
        rst_n = 1'b1;
        if (irq) begin
            repeat (200) tick;
            if (halted) $fatal(1, "ODD %s: halted before the interrupt", name);
            ipl_n = 3'b000;
        end
        n = 0;
        while (halted !== 1'b1) begin
            if (!as_n && !rd_wr_n) $fatal(1, "ODD %s: the CPU wrote to %h", name, w_badr);
            tick;
            if (++n > 1000) $fatal(1, "ODD %s: the CPU never halted", name);
        end
        if (halt_n !== 1'b0) $fatal(1, "ODD %s: /HALT not driven", name);
        repeat (20) tick;                          // a cycle in progress may finish
        n = 0;
        while (n < 100) begin
            if (!as_n || halted !== 1'b1) $fatal(1, "ODD %s: still active after the halt", name);
            tick;
            n++;
        end
        ipl_n = 3'b111;
    endtask

    initial begin
        rst_n = 1'b0; br_n = 1'b1; bgack_n = 1'b1; ipl_n = 3'b111; tb_halt = 1'b0;
        rr_hold = 1'b0; rr_done = 1'b0; rr_count = 0; rr_fetches = 0; r_as_prev = 1'b0;
        tas_cycles = 0; tas_writes = 0; per_cycles = 0; per_vma = 0; r_vma_prev = 1'b1;
        periph_cycle_seen_vma = 1'b0; n_chk_traps = 0; r_pc_prev = '0;

        for (int i = 0; i < 32768; i++) mem[i] = 16'h4E71;
        for (int v = 0; v < 256; v++) put_vector(v, BAD);
        put_vector(0, STACK_BASE);
        put_vector(1, MAIN);
        put_vector(6, V6_TARGET);
        mem[TAS_ADR[15:1]]   = 16'h4155;
        mem[V6_TARGET[15:1]] = 16'h4E73;           // RTE

        // Loop: 100 x (ADDQ, BSR, DBF), the subroutine adds 2 to D3.
        at = MAIN;
        emit(16'h7200);                            // MOVEQ #0,D1
        emit(16'h7600);                            // MOVEQ #0,D3
        emit(16'h7463);                            // MOVEQ #99,D2
        emit(16'h5281);                            // L: ADDQ.L #1,D1
        emit(16'h6100); emit(16'h0100);            // BSR SUB (disp from here+2)
        emit(16'h51CA); emit(16'hFFF8);            // DBF D2,L
        emit(16'h4EF9); emit(16'h0000); emit(RERUN_ADR[15:0]); // JMP RERUN_ADR
        a_sub = MAIN + 32'h0A + 32'h0100;          // BSR's extension word is at MAIN+$0A
        at = a_sub;
        emit(16'h5483);                            // SUB: ADDQ.L #2,D3
        emit(16'h4E75);                            // RTS

        // Rerun target, then the M6800 CHK cases, then the double bus fault.
        at = RERUN_ADR;
        emit(16'h7855);                            // MOVEQ #$55,D4 (first fetch rerun)
        emit(16'h700A);                            // MOVEQ #10,D0
        emit(16'h4AF9); emit(16'h0000); emit(TAS_ADR[15:0]);    // TAS (TAS_ADR).L
        a_tas_out = at;
        emit(16'h4AF9); emit(16'h0000); emit(PERIPH_ADR[15:0]); // TAS (PERIPH).L
        a_chk_in = at;
        emit(16'h41B9); emit(16'h0000); emit(PERIPH_ADR[15:0]); // CHK (PERIPH).L,D0: 10 <= 20
        emit(16'h701E);                            // MOVEQ #30,D0
        a_chk_out = at;
        emit(16'h41B9); emit(16'h0000); emit(PERIPH_ADR[15:0]); // CHK (PERIPH).L,D0: 30 > 20, trap
        emit(16'h4FF9); emit(16'h0000); emit(16'h8800);         // LEA ($8800).L,A7: SSP unmapped
        a_df = at;
        emit(16'h4EF9); emit(16'h0000); emit(16'h8000);         // JMP ($8000).L: fetch /BERR

        repeat (3) tick;
        rst_n = 1'b1;

        // --- ARB: another master takes the bus mid-loop -------------------------------------
        repeat (600) tick;
        br_n = 1'b0;
        for (int i = 0; i < 3; i++) begin
            if (bg_n !== 1'b1) $fatal(1, "ARB: /BG asserted %0d bus states after /BR, expected 3", i);
            tick;
        end
        if (bg_n !== 1'b0) $fatal(1, "ARB: /BG not asserted 3 bus states after /BR");
        wait_released("ARB");
        bgack_n = 1'b0;
        for (int i = 0; i < 3; i++) begin
            if (bg_n !== 1'b0) $fatal(1, "ARB: /BG negated %0d bus states after /BGACK, expected 3", i);
            tick;
        end
        br_n = 1'b1;
        if (bg_n !== 1'b1) $fatal(1, "ARB: /BG still asserted 3 bus states after /BGACK");
        expect_quiet("ARB", 60);
        bgack_n = 1'b1;
        expect_resume("ARB");

        // --- HALT: /HALT held mid-loop ------------------------------------------------------
        repeat (500) tick;
        tb_halt = 1'b1;
        wait_released("HALT");
        expect_quiet("HALT", 60);
        if (halted !== 1'b0) $fatal(1, "HALT: o_halted is %b while another device holds /HALT", halted);
        tb_halt = 1'b0;
        expect_resume("HALT");

        // --- loop results, RERUN -------------------------------------------------------------
        wait_pc(RERUN_ADR + 32'd2);
        if (dut.u_register_file.o_d[1] !== 32'd100 || dut.u_register_file.o_d[3] !== 32'd200)
            $fatal(1, "loop results after arbitration and halt: D1=%0d D3=%0d, expected 100 200",
                   dut.u_register_file.o_d[1], dut.u_register_file.o_d[3]);
        if (dut.u_register_file.o_ssp !== STACK_BASE)
            $fatal(1, "SSP after the loop: %h", dut.u_register_file.o_ssp);
        // --- TAS: the bus is requested during its read ---------------------------------------
        begin
            int timeout;
            timeout = 0;
            while (as_n || (w_badr != TAS_ADR[23:0])) begin
                tick;
                if (++timeout > 2000) $fatal(1, "TAS never read its operand");
            end
        end
        br_n = 1'b0;
        while (bg_n) tick;
        while (!as_n) begin
            if (bus_oe_n) $fatal(1, "TAS: the bus was released inside the cycle");
            tick;
        end
        repeat (2) tick;
        if (tas_cycles != 1 || tas_writes == 0 || mem[TAS_ADR[15:1]][15:8] !== 8'hC1)
            $fatal(1, "TAS: %0d cycles, %0d write states, byte %h when /AS negated", tas_cycles, tas_writes, mem[TAS_ADR[15:1]][15:8]);
        wait_released("TAS");
        bgack_n = 1'b0;
        repeat (3) tick;
        br_n = 1'b1;
        expect_quiet("TAS", 40);
        bgack_n = 1'b1;
        expect_resume("TAS");
        wait_pc(a_tas_out);
        per_cycles = 0; per_vma = 0;

        wait_pc(a_chk_in);
        if (rr_fetches != 2 || !rr_done)
            $fatal(1, "RERUN: %0d fetches of the rerun address (expected 2), done %b", rr_fetches, rr_done);
        if (dut.u_register_file.o_d[4] !== 32'h55)
            $fatal(1, "RERUN: the rerun instruction did not execute: D4=%h", dut.u_register_file.o_d[4]);

        begin
            int timeout;
            timeout = 0;
            while (per_vma < 2 || !as_n) begin                // both halves, before the CHK's read
                tick;
                if (++timeout > 200) $fatal(1, "M6800 TAS: %0d /VMA pulses", per_vma);
            end
            if (per_cycles != 1) $fatal(1, "M6800 TAS took %0d bus cycles", per_cycles);
            if (mem[PERIPH_ADR[15:1]][15:8] !== 8'h80) $fatal(1, "M6800 TAS wrote %h", mem[PERIPH_ADR[15:1]]);
        end

        // --- M6800: CHK bound read from the peripheral ---------------------------------------
        wait_pc(a_chk_out);
        if (n_chk_traps != 0) $fatal(1, "M6800: in-bounds CHK trapped (peripheral value misread)");
        if (!periph_cycle_seen_vma) $fatal(1, "M6800: /VMA never asserted on the peripheral read");
        wait_pc(a_df);                             // back from the trapping CHK; LEA retired
        if (n_chk_traps != 1) $fatal(1, "M6800: CHK 30 > 20 trapped %0d times, expected 1", n_chk_traps);

        // --- DBF: double bus fault -------------------------------------------------------------
        begin
            int timeout;
            timeout = 0;
            while (halt_n !== 1'b0) begin
                tick;
                if (++timeout > 2000) $fatal(1, "DBF: the CPU never halted");
            end
        end
        if (!dut.r_double_fault) $fatal(1, "DBF: /HALT low but no double fault recorded");
        for (int i = 0; i < 200; i++) begin
            if (!as_n || !bus_oe_n || halt_n !== 1'b0 || halted !== 1'b1)
                $fatal(1, "DBF: halted CPU still active (AS %b oe_n %b /HALT %b o_halted %b)", as_n, bus_oe_n, halt_n, halted);
            tick;
        end

        // --- ODD: any exception with SSP odd is a double fault too: its first push is an
        // address error, and that one's frame meets the same SSP. Nothing is written.
        odd_halt("TRAP",      16'h4E40, 1'b0);
        odd_halt("ILLEGAL",   16'h4AFC, 1'b0);
        odd_halt("RTS",       16'h4E75, 1'b0);
        odd_halt("RTE",       16'h4E73, 1'b0);
        odd_halt("BSR",       16'h6110, 1'b0);
        odd_halt("LINK",      16'h4E56, 1'b0);
        odd_halt("BRA odd",   16'h6001, 1'b0);
        odd_halt("interrupt", 16'h60FE, 1'b1);     // BRA to itself, level 7

        $display("[mot_68000_bus_tb] PASS: bus arbitration mid-program, /HALT pause, /BERR+/HALT fetch rerun, M6800 peripheral operand read, TAS kept whole under a bus request and on an M6800 peripheral, double bus fault halt, halt on an exception with SSP odd");
        $finish;
    end
endmodule : mot_68000_bus_tb
`default_nettype wire
