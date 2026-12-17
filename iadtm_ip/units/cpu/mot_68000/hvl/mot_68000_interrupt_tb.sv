// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Real bus-backed integration regression for Gate 8's interrupt system and trace,
// driven by the CPU's own autonomous fetch/retire pipeline (same conventions as
// mot_68000_exception_tb.sv). An interrupt-controller model answers interrupt-
// acknowledge cycles (FC=111) with a vector number on /DTACK, an autovector request on
// /VPA, or no answer at all (/BERR, a spurious interrupt). Each phase holds the request
// while the mask is 7 and then lowers the mask with MOVE Dn,SR, so the interrupt is
// taken at a known instruction boundary and the stacked PC can be checked exactly.
// Every vector the test doesn't use points at BAD, and reaching BAD fails the test.
//   A  autovector, level 4: not taken with I2-I0 = 4 (level must exceed the mask),
//      taken right after the MOVE to SR that lowers it to 3; RTE returns
//   B  vectored, level 5, device-supplied vector $40
//   C  spurious, level 2: /BERR on IACK -> vector 24, short frame (not a bus error)
//   D  level 7 (NMI): taken with I2-I0 = 7, only once while held at 7, again on a
//      new transition into 7
//   E  trace: MOVE to SR sets T; the NEXT instruction is traced (vector 9)
//   F  trace + interrupt at the same boundary: trace frame first, then the interrupt
//      is taken before the trace handler's first instruction
//   G  supervisor/user switching: MOVE to SR drops to user mode (user program
//      FC=010), a level-6 interrupt from user mode stacks on SSP (not USP) and enters
//      supervisor mode, and its RTE returns to user mode with A7 reading USP again
module mot_68000_interrupt_tb;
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
    logic [15:0] mem [0:32767];

    localparam logic [31:0] STACK_BASE = 32'h0000F000;
    localparam logic [31:0] MAIN       = 32'h00001000;
    localparam logic [31:0] A_RET      = 32'h00001018; // after phase A's unmasking MOVE
    localparam logic [31:0] B_RET      = 32'h00001024;
    localparam logic [31:0] C_RET      = 32'h00001030;
    localparam logic [31:0] SLED       = 32'h00001032; // 40 NOPs for phase D
    localparam logic [31:0] E_NOP      = 32'h00001088; // the traced instruction
    localparam logic [31:0] V28_TARGET = 32'h00002000; // autovector, level 4
    localparam logic [31:0] V64_TARGET = 32'h00002100; // user vector $40
    localparam logic [31:0] V24_TARGET = 32'h00002200; // spurious interrupt
    localparam logic [31:0] V31_TARGET = 32'h00002300; // autovector, level 7
    localparam logic [31:0] F_CODE     = 32'h00002400; // first trace handler = phase F
    localparam logic [31:0] F_NEXT     = 32'h00002408;
    localparam logic [31:0] V9B_TARGET = 32'h00002500; // second trace handler
    localparam logic [31:0] V27_TARGET = 32'h00002600; // autovector, level 3
    localparam logic [31:0] V30_TARGET = 32'h00002700; // autovector, level 6
    localparam logic [31:0] G_RET      = 32'h00002514; // first user-mode instruction
    localparam logic [31:0] USER_SP    = 32'h00007000;
    localparam logic [31:0] BAD        = 32'h00002F00;

    typedef enum logic [1:0] {IACK_VECTORED, IACK_AUTO, IACK_SPURIOUS} iack_mode_t;
    iack_mode_t  iack_mode;
    logic [7:0]  iack_vector;
    logic        drop_on_iack;
    int          iack_count;
    logic [23:1] iack_adr;
    logic        r_iack_prev;
    logic [31:0] f_base;
    int          user_fetches;
    logic        r_as_prev;
    logic        w_iack;

    assign halt_n = 1'bz;
    assign w_iack = !as_n && (fc == 3'b111);
    assign dtack_n = as_n || ((fc == 3'b111) && (iack_mode != IACK_VECTORED));
    assign vpa_n   = !(w_iack && (iack_mode == IACK_AUTO));
    assign berr_n  = !(w_iack && (iack_mode == IACK_SPURIOUS));
    assign dat = (!as_n && rd_wr_n) ? ((fc == 3'b111) ? {8'h00, iack_vector} : mem[adr[15:1]])
                                    : 16'hzzzz;

    mot_68000 #(.READ_AHEAD (0)) dut (        // Writes each instruction just ahead of the fetch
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
        .i_vpa_n      ( vpa_n      )
    );

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n) mem[adr[15:1]] <= dat;
    end

    // Interrupt controller: count each acknowledge once, remember its address, and
    // (by default) withdraw the request once it has been acknowledged.
    always @(posedge clk) begin
        r_iack_prev <= w_iack;
        if (w_iack && !r_iack_prev) begin
            iack_count <= iack_count + 1;
            iack_adr   <= adr;
            if (drop_on_iack) ipl_n <= 3'b111;
        end
    end

    // Every cycle is supervisor/user program or data, or CPU space (IACK); count the
    // user-program cycles, which only phase G's user-mode stretch may produce.
    always @(posedge clk) begin
        if (rst_n && !as_n && (fc == 3'b000 || fc == 3'b011 || fc == 3'b100))
            $fatal(1, "unexpected function code %b at address %h", fc, {adr, 1'b0});
        if (!as_n && fc == 3'b010 && !r_as_prev) user_fetches <= user_fetches + 1;
        r_as_prev <= !as_n;
    end

    always @(posedge clk) begin
        if (dut.u_program_counter.o_pc === BAD)
            $fatal(1, "an unexpected exception vector was taken (PC reached BAD)");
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
            timeout++;
            if (timeout > 800)
                $fatal(1, "wait_pc timeout: PC stuck at %h, expected %h",
                       dut.u_program_counter.o_pc, target);
        end
    endtask

    task automatic set_level(input logic [2:0] level);
        ipl_n = ~level;
    endtask

    // Short (6-byte) frame at SSP: SR, PC hi, PC lo.
    task automatic check_frame(input string name, input logic [31:0] at,
                               input logic [15:0] sr, input logic [31:0] pc);
        if (mem[at>>1] !== sr)
            $fatal(1, "%s stacked SR mismatch: %h expected %h", name, mem[at>>1], sr);
        if (mem[(at>>1)+1] !== pc[31:16] || mem[(at>>1)+2] !== pc[15:0])
            $fatal(1, "%s stacked PC mismatch: %h%h expected %h", name,
                   mem[(at>>1)+1], mem[(at>>1)+2], pc);
    endtask

    task automatic check_iack(input string name, input int count, input logic [2:0] level);
        if (iack_count !== count)
            $fatal(1, "%s IACK count mismatch: %0d expected %0d", name, iack_count, count);
        if (iack_adr[23:4] !== 20'hFFFFF || iack_adr[3:1] !== level)
            $fatal(1, "%s IACK address mismatch: %h (expected level %0d on A3-A1)",
                   name, {iack_adr, 1'b1}, level);
    endtask

    task automatic put(input logic [31:0] a, input logic [15:0] w);
        mem[a[15:1]] = w;
    endtask

    task automatic put_vector(input int v, input logic [31:0] target);
        mem[v*2]   = target[31:16];
        mem[v*2+1] = target[15:0];
    endtask

    initial begin
        rst_n        = 1'b0;
        br_n         = 1'b1;
        bgack_n      = 1'b1;
        iack_mode    = IACK_AUTO;
        iack_vector  = 8'h00;
        drop_on_iack = 1'b1;
        iack_count   = 0;
        iack_adr     = '0;
        r_iack_prev  = 1'b0;
        user_fetches = 0;
        set_level(3'd4);                 // phase A's request, held from reset (masked by I=7)

        // Vector table: everything unexpected goes to BAD.
        for (int v = 0; v < 256; v++) put_vector(v, BAD);
        put_vector(0,  STACK_BASE);      // reset SSP
        put_vector(1,  MAIN);            // reset PC
        put_vector(9,  F_CODE);          // trace (phase E; rewritten for phase F)
        put_vector(24, V24_TARGET);      // spurious
        put_vector(27, V27_TARGET);      // autovector level 3
        put_vector(28, V28_TARGET);      // autovector level 4
        put_vector(30, V30_TARGET);      // autovector level 6
        put_vector(31, V31_TARGET);      // autovector level 7
        put_vector(64, V64_TARGET);      // user vector $40

        // Main program.
        put(MAIN + 32'h00, 16'h7227);    // MOVEQ #$27,D1
        put(MAIN + 32'h02, 16'hE149);    // LSL.W #8,D1         D1 = $2700 (mask 7)
        put(MAIN + 32'h04, 16'h7420);    // MOVEQ #$20,D2
        put(MAIN + 32'h06, 16'hE14A);    // LSL.W #8,D2         D2 = $2000 (mask 0)
        put(MAIN + 32'h08, 16'h7024);    // MOVEQ #$24,D0
        put(MAIN + 32'h0A, 16'hE148);    // LSL.W #8,D0         D0 = $2400
        put(MAIN + 32'h0C, 16'h46C0);    // MOVE D0,SR          mask 4: level 4 NOT taken
        put(MAIN + 32'h0E, 16'h4E71);    // NOP
        put(MAIN + 32'h10, 16'h4E71);    // NOP
        put(MAIN + 32'h12, 16'h7023);    // MOVEQ #$23,D0
        put(MAIN + 32'h14, 16'hE148);    // LSL.W #8,D0         D0 = $2300
        put(MAIN + 32'h16, 16'h46C0);    // MOVE D0,SR          mask 3: level 4 taken
        put(A_RET,         16'h46C1);    // MOVE D1,SR          mask 7
        for (int i = 0; i < 4; i++)
            put(A_RET + 32'd2 + 2*i, 16'h4E71);
        put(MAIN + 32'h22, 16'h46C0);    // MOVE D0,SR          mask 3: level 5 taken
        put(B_RET,         16'h46C1);    // MOVE D1,SR          mask 7
        for (int i = 0; i < 4; i++)
            put(B_RET + 32'd2 + 2*i, 16'h4E71);
        put(MAIN + 32'h2E, 16'h46C2);    // MOVE D2,SR          mask 0: level 2 taken
        put(C_RET,         16'h46C1);    // MOVE D1,SR          mask 7
        for (int i = 0; i < 40; i++)
            put(SLED + 2*i, 16'h4E71);   // NOP sled for phase D
        put(E_NOP - 32'd6, 16'h76A7);    // MOVEQ #$A7,D3
        put(E_NOP - 32'd4, 16'hE14B);    // LSL.W #8,D3         D3 = $xxxxA700
        put(E_NOP - 32'd2, 16'h46C3);    // MOVE D3,SR          T=1, mask 7
        put(E_NOP,         16'h4E71);    // NOP                 traced
        put(E_NOP + 32'd2, 16'h4E71);

        // Handlers.
        put(V28_TARGET, 16'h4E73);       // RTE
        put(V64_TARGET, 16'h4E73);       // RTE
        put(V24_TARGET, 16'h4E73);       // RTE
        put(V31_TARGET, 16'h4E73);       // RTE
        put(V27_TARGET, 16'h4E73);       // RTE
        put(F_CODE + 32'h0, 16'h78A0);   // MOVEQ #$A0,D4
        put(F_CODE + 32'h2, 16'hE14C);   // LSL.W #8,D4         D4 = $xxxxA000
        put(F_CODE + 32'h4, 16'h46C3);   // MOVE D3,SR          T=1, mask 7
        put(F_CODE + 32'h6, 16'h46C4);   // MOVE D4,SR          traced; mask 0 -> level 3
        put(F_NEXT,         16'h4E71);
        put(V9B_TARGET + 32'h0, 16'h7E01); // MOVEQ #1,D7       must run only after the interrupt
        put(V9B_TARGET + 32'h2, 16'h4E71);
        put(V9B_TARGET + 32'h4, 16'h4E71);
        put(V9B_TARGET + 32'h6, 16'h46C1); // MOVE D1,SR          mask 7
        put(V9B_TARGET + 32'h8, 16'h7A70); // MOVEQ #$70,D5
        put(V9B_TARGET + 32'hA, 16'hE14D); // LSL.W #8,D5         D5 = $7000
        put(V9B_TARGET + 32'hC, 16'h2045); // MOVEA.L D5,A0
        put(V9B_TARGET + 32'hE, 16'h4E60); // MOVE A0,USP
        put(V9B_TARGET + 32'h10, 16'h7C00); // MOVEQ #0,D6
        put(V9B_TARGET + 32'h12, 16'h46C6); // MOVE D6,SR         S=0: user mode, mask 0
        for (int i = 0; i < 8; i++)
            put(G_RET + 2*i, 16'h4E71);
        put(V30_TARGET, 16'h4E73);       // RTE
        put(BAD, 16'h4E71);

        repeat (3) tick;
        rst_n = 1'b1;

        // --- A: autovector, level 4 -------------------------------------------------
        wait_pc(V28_TARGET);
        check_iack("A", 1, 3'd4);
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "A: stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        // Not taken at mask 4 (that would stack $100E); taken after the mask-3 MOVE.
        check_frame("A", STACK_BASE - 32'd6, 16'h2300, A_RET);
        if (dut.u_status_register.o_sr !== 16'h2400)
            $fatal(1, "A: entry SR mismatch (expected S=1, T=0, I=4): %h", dut.u_status_register.o_sr);
        wait_pc(A_RET);
        if (dut.u_status_register.o_sr !== 16'h2300 || dut.u_register_file.o_ssp !== STACK_BASE)
            $fatal(1, "A: RTE did not restore SR/SP: %h %h",
                   dut.u_status_register.o_sr, dut.u_register_file.o_ssp);

        // --- B: vectored, level 5, vector $40 ---------------------------------------
        wait_pc(A_RET + 32'd2);          // MOVE D1,SR (mask 7) has retired
        iack_mode   = IACK_VECTORED;
        iack_vector = 8'h40;
        set_level(3'd5);
        wait_pc(V64_TARGET);
        check_iack("B", 2, 3'd5);
        check_frame("B", STACK_BASE - 32'd6, 16'h2300, B_RET);
        if (dut.u_status_register.o_sr !== 16'h2500)
            $fatal(1, "B: entry SR mismatch (expected I=5): %h", dut.u_status_register.o_sr);
        wait_pc(B_RET);

        // --- C: spurious (no device answers IACK), level 2 --------------------------
        wait_pc(B_RET + 32'd2);
        iack_mode = IACK_SPURIOUS;
        set_level(3'd2);
        wait_pc(V24_TARGET);
        check_iack("C", 3, 3'd2);
        // A short frame: /BERR on IACK is a spurious interrupt, not a bus error.
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "C: stack pointer mismatch (spurious must not be a bus error): %h",
                   dut.u_register_file.o_ssp);
        check_frame("C", STACK_BASE - 32'd6, 16'h2000, C_RET);
        if (dut.u_status_register.o_sr !== 16'h2200)
            $fatal(1, "C: entry SR mismatch (expected I=2): %h", dut.u_status_register.o_sr);
        wait_pc(C_RET);

        // --- D: level 7 is non-maskable and edge-triggered ---------------------------
        wait_pc(C_RET + 32'd2);          // MOVE D1,SR (mask 7) has retired
        iack_mode    = IACK_AUTO;
        drop_on_iack = 1'b0;             // keep level 7 asserted after acknowledge
        set_level(3'd7);
        wait_pc(V31_TARGET);
        check_iack("D1", 4, 3'd7);
        if (dut.u_status_register.o_sr !== 16'h2700)
            $fatal(1, "D1: entry SR mismatch: %h", dut.u_status_register.o_sr);
        if (mem[(STACK_BASE-32'd6)>>1] !== 16'h2700)
            $fatal(1, "D1: stacked SR mismatch: %h", mem[(STACK_BASE-32'd6)>>1]);
        // Held at 7 with I=7: no second acknowledge through the rest of this stretch.
        wait_pc(SLED + 32'd40);
        if (iack_count !== 4)
            $fatal(1, "D: level 7 retriggered while held: IACK count %0d", iack_count);
        set_level(3'd0);
        repeat (6) tick;
        set_level(3'd7);                 // a new transition into 7
        wait_pc(V31_TARGET);
        check_iack("D2", 5, 3'd7);
        set_level(3'd0);
        drop_on_iack = 1'b1;

        // --- E: trace --------------------------------------------------------------
        wait_pc(F_CODE);
        // The MOVE that set T began with T=0, so the NOP after it is the first traced
        // instruction: the stacked PC is the one after that NOP.
        if (dut.u_register_file.o_ssp !== STACK_BASE - 32'd6)
            $fatal(1, "E: stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        check_frame("E", STACK_BASE - 32'd6, 16'hA700, E_NOP + 32'd2);
        if (dut.u_status_register.o_sr !== 16'h2700)
            $fatal(1, "E: entry SR mismatch (expected T cleared): %h", dut.u_status_register.o_sr);

        // --- F: trace and an interrupt at the same boundary ---------------------------
        f_base = dut.u_register_file.o_ssp;
        put_vector(9, V9B_TARGET);
        set_level(3'd3);                 // masked (I=7) until the traced MOVE D4,SR
        wait_pc(V27_TARGET);
        check_iack("F", 6, 3'd3);
        if (dut.u_register_file.o_ssp !== f_base - 32'd12)
            $fatal(1, "F: stack pointer mismatch: %h", dut.u_register_file.o_ssp);
        // Trace went first (frame 1, higher address), then the interrupt was taken
        // before the trace handler's first instruction (frame 2 stacks V9B_TARGET).
        check_frame("F trace",     f_base - 32'd6,  16'hA000, F_NEXT);
        check_frame("F interrupt", f_base - 32'd12, 16'h2000, V9B_TARGET);
        if (dut.u_register_file.o_d[7] !== 32'd0)
            $fatal(1, "F: trace handler ran before the interrupt was taken");
        wait_pc(V9B_TARGET + 32'd4);     // interrupt RTE'd into the trace handler
        if (dut.u_register_file.o_d[7] !== 32'd1)
            $fatal(1, "F: trace handler did not run after the interrupt returned");

        // --- G: user mode, interrupt from user mode, RTE back to user mode -------------
        if (user_fetches !== 0)
            $fatal(1, "G: user-program cycles seen while still in supervisor mode");
        wait_pc(V9B_TARGET + 32'h8);     // MOVE D1,SR (mask 7) has retired
        set_level(3'd6);                 // held off by the mask until the drop to user mode
        wait_pc(V30_TARGET);
        check_iack("G", 7, 3'd6);
        if (dut.u_register_file.o_ssp !== f_base - 32'd12)
            $fatal(1, "G: interrupt frame not on SSP: SSP=%h", dut.u_register_file.o_ssp);
        if (dut.u_register_file.o_usp !== USER_SP)
            $fatal(1, "G: USP disturbed by interrupt entry: %h", dut.u_register_file.o_usp);
        check_frame("G", f_base - 32'd12, 16'h0000, G_RET);
        if (dut.u_status_register.o_sr !== 16'h2600)
            $fatal(1, "G: entry SR mismatch (expected S=1, I=6): %h", dut.u_status_register.o_sr);
        wait_pc(G_RET + 32'd2);          // RTE returned; the user-mode NOP ran
        if (dut.u_status_register.o_s !== 1'b0)
            $fatal(1, "G: RTE did not return to user mode");
        if (dut.u_register_file.o_a7 !== USER_SP || dut.u_register_file.o_ssp !== f_base - 32'd6)
            $fatal(1, "G: A7/SSP after RTE: A7=%h SSP=%h",
                   dut.u_register_file.o_a7, dut.u_register_file.o_ssp);
        if (user_fetches == 0)
            $fatal(1, "G: no user-program (FC=010) cycles seen in user mode");

        $display("[mot_68000_interrupt_tb] PASS: autovector/vectored/spurious interrupts, masking per level, level-7 NMI edge, trace, trace+interrupt priority, and user/supervisor switching");
        $finish;
    end
endmodule : mot_68000_interrupt_tb
`default_nettype wire
