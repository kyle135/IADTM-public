// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Real bus-backed integration regression for the instructions that need an extension
// word or a memory operand beyond Gate 7's fixed set, driven by the CPU's own
// autonomous fetch/retire pipeline (same conventions as mot_68000_interrupt_tb.sv).
// Every vector the test doesn't use points at BAD, and reaching BAD fails the test --
// so an extension word wrongly executed as an opcode, or a spurious trap, is caught.
//   SR  ANDI/ORI/EORI #data,SR in supervisor mode (results checked, the last one
//       dropping to user mode), then each of the three in user mode traps through
//       vector 8 with its own address stacked and SR unmodified
//   CHK every source form -- #<data>, (An), (An)+, -(An), (d16,An), (d8,An,Xn),
//       (xxx).W, (xxx).L, (d16,PC), (d8,PC,Xn) -- trapping and in-bounds, with
//       vector 6's handler a bare RTE. A monitor logs every vector-6 entry (stacked
//       PC and SR, A0), and the log must match the expected trap list exactly.
//       Operand reads must be supervisor data space, or program space for PC-relative.
//   AE  CHK (A1),D0 with A1 odd: address error (vector 3), long frame, no read
//   BE  CHK (xxx).L,D0 at an unmapped address: bus error (vector 2), long frame
module mot_68000_operand_tb;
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
    localparam logic [31:0] USER_SP    = 32'h00007000;
    localparam logic [31:0] MAIN       = 32'h00001000;
    localparam logic [31:0] V2_TARGET  = 32'h00002200; // bus error: ADDQ.L #8,A7; RTE
    localparam logic [31:0] V3_TARGET  = 32'h00002300; // address error: ADDQ.L #8,A7; RTE
    localparam logic [31:0] V6_TARGET  = 32'h00002600; // CHK: RTE
    localparam logic [31:0] BAD        = 32'h00002F00;
    localparam logic [31:0] DATA       = 32'h00006000; // CHK operand table
    localparam logic [31:0] PCREL_DATA = 32'h00006010; // (d16,PC) target
    localparam logic [31:0] POISON_ADR = 32'h00008000; // unmapped: /BERR

    // Code layout, filled in while the program is assembled.
    logic [31:0] at;
    logic [31:0] a_ori, a_andi, a_eori, a_andi_s, a_user_nop;
    logic [31:0] a_u1, a_u2, a_u3, p2, p3, p4;
    logic [31:0] a_island, a_ae_chk, a_be_chk, a_done;
    logic [31:0] exp_pc [0:15];
    logic [15:0] exp_sr [0:15];
    logic [31:0] exp_a0 [0:15];
    int          n_exp;
    logic [31:0] ssp_p4;
    logic [15:0] sr_before;

    // Vector-6 entry log.
    logic [31:0] log_pc [0:31];
    logic [15:0] log_sr [0:31];
    logic [31:0] log_a0 [0:31];
    int          n_log;
    logic [31:0] r_pc_prev;

    // Operand-read function-code observations.
    logic        seen_pcrel_read, seen_island_read;
    logic        ae_window;                        // Address-error phase: no operand read allowed
    logic        r_as_prev;

    assign halt_n  = 1'bz;
    assign berr_n  = !(!as_n && ({adr, 1'b0} == POISON_ADR[23:0]));
    assign dtack_n = as_n || !berr_n;
    assign vpa_n   = 1'b1;
    assign dat = (!as_n && rd_wr_n) ? mem[adr[15:1]] : 16'hzzzz;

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
        .i_vpa_n      ( vpa_n      )
    );

    always_ff @(posedge clk) begin
        if (!as_n && !rd_wr_n) mem[adr[15:1]] <= dat;
    end

    always @(posedge clk) begin
        if (dut.u_program_counter.o_pc === BAD)
            $fatal(1, "an unexpected exception vector was taken (PC reached BAD)");
    end

    // Log each entry into the CHK handler: the frame at SSP, and A0 at that moment.
    always @(posedge clk) begin
        r_pc_prev <= dut.u_program_counter.o_pc;
        if (rst_n && dut.u_program_counter.o_pc === V6_TARGET && r_pc_prev !== V6_TARGET) begin
            log_pc[n_log] <= {mem[(dut.u_register_file.o_ssp >> 1) + 1],
                              mem[(dut.u_register_file.o_ssp >> 1) + 2]};
            log_sr[n_log] <= mem[dut.u_register_file.o_ssp >> 1];
            log_a0[n_log] <= dut.u_register_file.o_a[0];
            n_log         <= n_log + 1;
        end
    end

    // Every read in the operand table is a supervisor data-space access, except the
    // PC-relative target, which is program space; so is the (d8,PC,Xn) data island.
    // The odd address of the address-error phase must never be read at all.
    always @(posedge clk) begin
        r_as_prev <= !as_n;
        if (!as_n && !r_as_prev && rd_wr_n) begin
            if ({adr, 1'b0} >= DATA[23:0] && {adr, 1'b0} < DATA[23:0] + 24'h20) begin
                if ({adr, 1'b0} == PCREL_DATA[23:0]) begin
                    if (fc !== 3'b110)
                        $fatal(1, "PC-relative operand read in FC %b, expected 110", fc);
                    seen_pcrel_read <= 1'b1;
                end else if (fc !== 3'b101) begin
                    $fatal(1, "operand read at %h in FC %b, expected 101", {adr, 1'b0}, fc);
                end
            end
            if ({adr, 1'b0} == a_island[23:0] + 24'd6) begin
                if (fc !== 3'b110)
                    $fatal(1, "(d8,PC,Xn) operand read in FC %b, expected 110", fc);
                seen_island_read <= 1'b1;
            end
            if (ae_window && {adr, 1'b0} >= DATA[23:0] && {adr, 1'b0} < DATA[23:0] + 24'h20)
                $fatal(1, "CHK with an odd operand address read memory at %h", {adr, 1'b0});
        end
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
            if (timeout > 5000)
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

    // Record the CHK at `at` as expected to trap: the stacked PC is the next
    // instruction, `words` long from here.
    task automatic expect_trap(input int words, input logic [15:0] sr, input logic [31:0] a0);
        exp_pc[n_exp] = at + 2*words;
        exp_sr[n_exp] = sr;
        exp_a0[n_exp] = a0;
        n_exp++;
    endtask

    task automatic check_short(input string name, input logic [31:0] ssp,
                               input logic [15:0] sr, input logic [31:0] pc);
        if (dut.u_register_file.o_ssp !== ssp)
            $fatal(1, "%s SSP mismatch: %h expected %h", name, dut.u_register_file.o_ssp, ssp);
        if (mem[ssp>>1] !== sr)
            $fatal(1, "%s stacked SR mismatch: %h expected %h", name, mem[ssp>>1], sr);
        if ({mem[(ssp>>1)+1], mem[(ssp>>1)+2]} !== pc)
            $fatal(1, "%s stacked PC mismatch: %h%h expected %h", name,
                   mem[(ssp>>1)+1], mem[(ssp>>1)+2], pc);
    endtask

    task automatic check_long(input string name, input logic [31:0] ssp,
                              input logic [15:0] status, input logic [31:0] access,
                              input logic [15:0] ir, input logic [15:0] sr,
                              input logic [31:0] pc);
        if (dut.u_register_file.o_ssp !== ssp)
            $fatal(1, "%s SSP mismatch: %h expected %h", name, dut.u_register_file.o_ssp, ssp);
        if (mem[ssp>>1] !== status || {mem[(ssp>>1)+1], mem[(ssp>>1)+2]} !== access ||
            mem[(ssp>>1)+3] !== ir || mem[(ssp>>1)+4] !== sr ||
            {mem[(ssp>>1)+5], mem[(ssp>>1)+6]} !== pc)
            $fatal(1, "%s long frame mismatch: %h %h%h %h %h %h%h, expected %h %h %h %h %h",
                   name, mem[ssp>>1], mem[(ssp>>1)+1], mem[(ssp>>1)+2], mem[(ssp>>1)+3],
                   mem[(ssp>>1)+4], mem[(ssp>>1)+5], mem[(ssp>>1)+6],
                   status, access, ir, sr, pc);
    endtask

    initial begin
        rst_n     = 1'b0;
        br_n      = 1'b1;
        bgack_n   = 1'b1;
        ipl_n     = 3'b111;
        n_exp     = 0;
        n_log     = 0;
        r_pc_prev = '0;
        r_as_prev = 1'b0;
        seen_pcrel_read  = 1'b0;
        seen_island_read = 1'b0;
        ae_window        = 1'b0;

        for (int i = 0; i < 32768; i++) mem[i] = 16'h4E71;
        for (int v = 0; v < 256; v++) put_vector(v, BAD);
        put_vector(0, STACK_BASE);
        put_vector(1, MAIN);
        put_vector(2, V2_TARGET);
        put_vector(3, V3_TARGET);
        put_vector(6, V6_TARGET);
        mem[V2_TARGET[15:1]]     = 16'h508F; // ADDQ.L #8,A7  (drop the long frame's extra 8 bytes)
        mem[V2_TARGET[15:1] + 1] = 16'h4E73; // RTE
        mem[V3_TARGET[15:1]]     = 16'h508F; // ADDQ.L #8,A7
        mem[V3_TARGET[15:1] + 1] = 16'h4E73; // RTE
        mem[V6_TARGET[15:1]]     = 16'h4E73; // RTE

        // CHK operand table.
        mem[(DATA >> 1) + 0] = 16'd100;      // $6000
        mem[(DATA >> 1) + 1] = 16'd5;        // $6002
        mem[(DATA >> 1) + 2] = 16'd7;        // $6004
        mem[(DATA >> 1) + 3] = 16'd1000;     // $6006
        mem[(DATA >> 1) + 4] = 16'd16;       // $6008
        mem[(PCREL_DATA >> 1) + 0] = 16'd32;     // $6010: the right (d16,PC) target
        mem[(PCREL_DATA >> 1) + 1] = 16'h7FFF;   // $6012: what an off-by-one base would read

        // ---------------- SR immediate ops ----------------
        at = MAIN;
        emit(16'h7A70);                      // MOVEQ #$70,D5
        emit(16'hE14D);                      // LSL.W #8,D5       D5 = $7000
        emit(16'h2045);                      // MOVEA.L D5,A0
        emit(16'h4E60);                      // MOVE A0,USP
        emit(16'h7C00);                      // MOVEQ #0,D6       user-mode SR value
        a_ori = at;      emit(16'h007C); emit(16'h0015); // ORI  #$0015,SR  -> $2715
        a_andi = at;     emit(16'h027C); emit(16'hFAFF); // ANDI #$FAFF,SR  -> $2215
        a_eori = at;     emit(16'h0A7C); emit(16'h0005); // EORI #$0005,SR  -> $2210
        a_andi_s = at;   emit(16'h027C); emit(16'hDFFF); // ANDI #$DFFF,SR  -> $0210 (user)
        a_user_nop = at; emit(16'h4E71);
        a_u1 = at;       emit(16'h007C); emit(16'h2000); // ORI  #$2000,SR in user mode: trap
        emit(16'h4AFC);                      // ILLEGAL: must never be reached
        p2 = at;
        emit(16'h46C6);                      // MOVE D6,SR        back to user mode
        a_u2 = at;       emit(16'h027C); emit(16'h0000); // ANDI #$0000,SR in user mode: trap
        emit(16'h4AFC);
        p3 = at;
        emit(16'h46C6);                      // MOVE D6,SR
        a_u3 = at;       emit(16'h0A7C); emit(16'h2000); // EORI #$2000,SR in user mode: trap
        emit(16'h4AFC);
        put_vector(8, p2);

        // ---------------- CHK, every source form ----------------
        p4 = at;
        emit(16'h41F8); emit(16'h6000);      // LEA ($6000).W,A0
        emit(16'h7202);                      // MOVEQ #2,D1       index for (d8,An,Xn)/(d8,PC,Xn)
        emit(16'h7065);                      // MOVEQ #101,D0
        expect_trap(2, 16'h2000, DATA);
        emit(16'h41BC); emit(16'd100);       // CHK #100,D0       101 > 100: trap
        emit(16'h7005);                      // MOVEQ #5,D0
        emit(16'h41BC); emit(16'h4AFC);      // CHK #$4AFC,D0     in bounds (and $4AFC is ILLEGAL)
        emit(16'h70FF);                      // MOVEQ #-1,D0
        emit(16'h7400);                      // MOVEQ #0,D2       N=0, Z=1 going in
        expect_trap(1, 16'h2008, DATA);      //                   CHK sets N and clears Z, V
                                             //                   and C (as MAME's 68000 and
                                             //                   the SingleStepTests): SR $2008
        emit(16'h4190);                      // CHK (A0),D0       -1 < 0: trap
        emit(16'h7032);                      // MOVEQ #50,D0      (flags now clear)
        emit(16'h4190);                      // CHK (A0),D0       50 <= 100: in bounds
        emit(16'h4198);                      // CHK (A0)+,D0      reads $6000=100: in bounds, A0=$6002
        expect_trap(1, 16'h2000, DATA + 32'd4);
        emit(16'h4198);                      // CHK (A0)+,D0      reads $6002=5: trap, A0=$6004
        expect_trap(1, 16'h2000, DATA + 32'd2);
        emit(16'h41A0);                      // CHK -(A0),D0      A0=$6002, reads 5: trap
        emit(16'h41A0);                      // CHK -(A0),D0      A0=$6000, reads 100: in bounds
        // A7 forms: the read's completion must not put back the pre-adjust A7. The word
        // below the three stacked frames is untouched memory ($4E71, in bounds); the
        // word at SSP is the EORI frame's stacked SR ($0000, which would trap).
        emit(16'h41A7);                      // CHK -(A7),D0      SSP-2: in bounds
        emit(16'h419F);                      // CHK (A7)+,D0      same word: in bounds, SSP back
        expect_trap(2, 16'h2000, DATA);
        emit(16'h41A8); emit(16'h0002);      // CHK (2,A0),D0     reads $6002=5: trap
        expect_trap(2, 16'h2000, DATA);
        emit(16'h41B0); emit(16'h1002);      // CHK (2,A0,D1.W),D0  reads $6004=7: trap
        emit(16'h41B8); emit(16'h6006);      // CHK ($6006).W,D0  reads 1000: in bounds
        expect_trap(3, 16'h2000, DATA);
        emit(16'h41B9); emit(16'h0000); emit(16'h6008); // CHK ($6008).L,D0  reads 16: trap
        // (d16,PC): the base is the address of the extension word.
        expect_trap(2, 16'h2000, DATA);
        emit(16'h41BA); emit(16'(PCREL_DATA - at));     // CHK (PCREL_DATA,PC),D0  reads 32: trap
        // (d8,PC,Xn): opcode, extension, BRA.S over a 2-word data island.
        a_island = at;
        expect_trap(2, 16'h2000, DATA);
        emit(16'h41BB); emit(16'h1002);      // CHK (2,PC,D1.W),D0  EA = island+2+2+2
        emit(16'h6004);                      // BRA.S past the island
        emit(16'd48);                        // island+6: 48 < 50: trap
        emit(16'h7FFF);                      // island+8: what an off-by-one base would read

        // ---------------- address error and bus error ----------------
        emit(16'h43F8); emit(16'h6001);      // LEA ($6001).W,A1  odd
        a_ae_chk = at;
        emit(16'h4191);                      // CHK (A1),D0       address error
        a_be_chk = at;
        emit(16'h41B9); emit(POISON_ADR[31:16]); emit(POISON_ADR[15:0]); // CHK (POISON).L,D0
        a_done = at;
        emit(16'h4E71);

        repeat (3) tick;
        rst_n = 1'b1;

        // --- SR immediate ops, supervisor mode ---------------------------------------
        wait_pc(a_andi);
        if (dut.u_status_register.o_sr !== 16'h2715)
            $fatal(1, "ORI to SR: SR=%h expected 2715", dut.u_status_register.o_sr);
        wait_pc(a_eori);
        if (dut.u_status_register.o_sr !== 16'h2215)
            $fatal(1, "ANDI to SR: SR=%h expected 2215", dut.u_status_register.o_sr);
        wait_pc(a_andi_s);
        if (dut.u_status_register.o_sr !== 16'h2210)
            $fatal(1, "EORI to SR: SR=%h expected 2210", dut.u_status_register.o_sr);
        wait_pc(a_user_nop);
        if (dut.u_status_register.o_sr !== 16'h0210)
            $fatal(1, "ANDI to SR (clear S): SR=%h expected 0210", dut.u_status_register.o_sr);
        if (dut.u_register_file.o_a7 !== USER_SP)
            $fatal(1, "ANDI to SR (clear S): A7=%h, expected USP %h", dut.u_register_file.o_a7, USER_SP);

        // --- ... and each one traps in user mode, stacking its own address ------------
        wait_pc(p2);
        put_vector(8, p3);
        check_short("ORI to SR (user)", STACK_BASE - 32'd6, 16'h0210, a_u1);
        if (dut.u_status_register.o_sr !== 16'h2210)
            $fatal(1, "ORI to SR (user) modified SR: %h", dut.u_status_register.o_sr);
        wait_pc(p3);
        put_vector(8, p4);
        check_short("ANDI to SR (user)", STACK_BASE - 32'd12, 16'h0000, a_u2);
        if (dut.u_status_register.o_sr !== 16'h2000)
            $fatal(1, "ANDI to SR (user) modified SR: %h", dut.u_status_register.o_sr);
        wait_pc(p4);
        check_short("EORI to SR (user)", STACK_BASE - 32'd18, 16'h0000, a_u3);
        if (dut.u_status_register.o_sr !== 16'h2000)
            $fatal(1, "EORI to SR (user) modified SR: %h", dut.u_status_register.o_sr);
        ssp_p4 = STACK_BASE - 32'd18;

        // --- CHK address error: odd operand address, never read -------------------
        wait_pc(a_ae_chk);
        sr_before = dut.u_status_register.o_sr;
        ae_window = 1'b1;
        wait_pc(V3_TARGET);
        ae_window = 1'b0;
        // status: R/W=1 (read), I/N=0, FC=101 (supervisor data); bits 15-5 are the
        // IR's, as the 68000 leaves them
        check_long("CHK address error", ssp_p4 - 32'd14, 16'h4195, 32'h00006001, 16'h4191,
                   sr_before, a_ae_chk + 32'd2);
        if (dut.u_register_file.o_a[1] !== 32'h00006001)
            $fatal(1, "CHK address error changed A1: %h", dut.u_register_file.o_a[1]);

        // --- CHK bus error on the operand read --------------------------------------
        wait_pc(a_be_chk);
        sr_before = dut.u_status_register.o_sr;
        wait_pc(V2_TARGET);
        check_long("CHK bus error", ssp_p4 - 32'd14, 16'h41B5, POISON_ADR, 16'h41B9,
                   sr_before, a_be_chk + 32'd6);

        wait_pc(a_done + 32'd2);
        if (dut.u_register_file.o_ssp !== ssp_p4)
            $fatal(1, "SSP not restored after the CHK section: %h expected %h",
                   dut.u_register_file.o_ssp, ssp_p4);
        if (dut.u_register_file.o_a[0] !== DATA)
            $fatal(1, "A0 after the (An)+/-(An) cases: %h expected %h",
                   dut.u_register_file.o_a[0], DATA);

        // --- the vector-6 log must be exactly the expected traps ------------------------
        if (n_log !== n_exp)
            $fatal(1, "CHK trapped %0d times, expected %0d", n_log, n_exp);
        for (int i = 0; i < n_exp; i++) begin
            if (log_pc[i] !== exp_pc[i] || log_sr[i] !== exp_sr[i] || log_a0[i] !== exp_a0[i])
                $fatal(1, "CHK trap %0d: stacked PC %h SR %h A0 %h, expected %h %h %h", i,
                       log_pc[i], log_sr[i], log_a0[i], exp_pc[i], exp_sr[i], exp_a0[i]);
        end
        if (!seen_pcrel_read || !seen_island_read)
            $fatal(1, "a PC-relative operand read never happened (d16: %b, d8: %b)",
                   seen_pcrel_read, seen_island_read);

        $display("[mot_68000_operand_tb] PASS: ANDI/ORI/EORI to SR (supervisor results, user-mode privilege traps), CHK #imm and all memory source forms (%0d traps, in-bounds cases, (An)+/-(An) updates, data/program FC), CHK address and bus error frames", n_log);
        $finish;
    end
endmodule : mot_68000_operand_tb
`default_nettype wire
