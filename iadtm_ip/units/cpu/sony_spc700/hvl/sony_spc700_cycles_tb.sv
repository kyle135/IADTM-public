// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

// Every opcode against the instruction table of the SNESdev wiki (SPC-700 instruction set
// page: bytes, cycles, cycles when a branch is taken). Each opcode runs with flags, memory
// and Y varied so branches go both ways, and the smallest and largest fetch-to-fetch
// counts are compared with the table. SLEEP and STOP must halt instead.
module sony_spc700_cycles_tb;
    localparam logic [15:0] PROG_ADR = 16'h0400;
    localparam logic [15:0] OP_ADR   = PROG_ADR + 16'd3;
    localparam int          BUDGET   = 64;

    // {bytes, cycles, cycles if a branch is taken}
    localparam int TABLE [0:255][0:2] = '{
        '{1, 2, 2},  // 00 NOP
        '{1, 8, 8},  // 01 TCALL n
        '{2, 4, 4},  // 02 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 03 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // 04 OR A, dp
        '{3, 4, 4},  // 05 OR A, !abs
        '{1, 3, 3},  // 06 OR A, (X)
        '{2, 6, 6},  // 07 OR A, [dp+X]
        '{2, 2, 2},  // 08 OR A, #imm
        '{3, 6, 6},  // 09 OR dp, dp
        '{3, 5, 5},  // 0A OR1 C, abs, bit
        '{2, 4, 4},  // 0B ASL dp
        '{3, 5, 5},  // 0C ASL !abs
        '{1, 4, 4},  // 0D PUSH PSW
        '{3, 6, 6},  // 0E TSET1 !abs
        '{1, 8, 8},  // 0F BRK
        '{2, 2, 4},  // 10 BPL rel
        '{1, 8, 8},  // 11 TCALL n
        '{2, 4, 4},  // 12 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 13 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // 14 OR A, dp+X
        '{3, 5, 5},  // 15 OR A, !abs+X
        '{3, 5, 5},  // 16 OR A, !abs+Y
        '{2, 6, 6},  // 17 OR A, [dp]+Y
        '{3, 5, 5},  // 18 OR dp, #imm
        '{1, 5, 5},  // 19 OR (X), (Y)
        '{2, 6, 6},  // 1A DECW dp
        '{2, 5, 5},  // 1B ASL dp+X
        '{1, 2, 2},  // 1C ASL A
        '{1, 2, 2},  // 1D DEC X
        '{3, 4, 4},  // 1E CMP X, !abs
        '{3, 6, 6},  // 1F JMP [!abs+X]
        '{1, 2, 2},  // 20 CLRP
        '{1, 8, 8},  // 21 TCALL n
        '{2, 4, 4},  // 22 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 23 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // 24 AND A, dp
        '{3, 4, 4},  // 25 AND A, !abs
        '{1, 3, 3},  // 26 AND A, (X)
        '{2, 6, 6},  // 27 AND A, [dp+X]
        '{2, 2, 2},  // 28 AND A, #imm
        '{3, 6, 6},  // 29 AND dp, dp
        '{3, 5, 5},  // 2A OR1 C, /abs, bit
        '{2, 4, 4},  // 2B ROL dp
        '{3, 5, 5},  // 2C ROL !abs
        '{1, 4, 4},  // 2D PUSH A
        '{3, 5, 7},  // 2E CBNE dp, rel
        '{2, 4, 4},  // 2F BRA rel
        '{2, 2, 4},  // 30 BMI rel
        '{1, 8, 8},  // 31 TCALL n
        '{2, 4, 4},  // 32 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 33 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // 34 AND A, dp+X
        '{3, 5, 5},  // 35 AND A, !abs+X
        '{3, 5, 5},  // 36 AND A, !abs+Y
        '{2, 6, 6},  // 37 AND A, [dp]+Y
        '{3, 5, 5},  // 38 AND dp, #imm
        '{1, 5, 5},  // 39 AND (X), (Y)
        '{2, 6, 6},  // 3A INCW dp
        '{2, 5, 5},  // 3B ROL dp+X
        '{1, 2, 2},  // 3C ROL A
        '{1, 2, 2},  // 3D INC X
        '{2, 3, 3},  // 3E CMP X, dp
        '{3, 8, 8},  // 3F CALL !abs
        '{1, 2, 2},  // 40 SETP
        '{1, 8, 8},  // 41 TCALL n
        '{2, 4, 4},  // 42 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 43 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // 44 EOR A, dp
        '{3, 4, 4},  // 45 EOR A, !abs
        '{1, 3, 3},  // 46 EOR A, (X)
        '{2, 6, 6},  // 47 EOR A, [dp+X]
        '{2, 2, 2},  // 48 EOR A, #imm
        '{3, 6, 6},  // 49 EOR dp, dp
        '{3, 4, 4},  // 4A AND1 C, abs, bit
        '{2, 4, 4},  // 4B LSR dp
        '{3, 5, 5},  // 4C LSR !abs
        '{1, 4, 4},  // 4D PUSH X
        '{3, 6, 6},  // 4E TCLR1 !abs
        '{2, 6, 6},  // 4F PCALL up
        '{2, 2, 4},  // 50 BVC rel
        '{1, 8, 8},  // 51 TCALL n
        '{2, 4, 4},  // 52 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 53 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // 54 EOR A, dp+X
        '{3, 5, 5},  // 55 EOR A, !abs+X
        '{3, 5, 5},  // 56 EOR A, !abs+Y
        '{2, 6, 6},  // 57 EOR A, [dp]+Y
        '{3, 5, 5},  // 58 EOR dp, #imm
        '{1, 5, 5},  // 59 EOR (X), (Y)
        '{2, 4, 4},  // 5A CMPW YA, dp
        '{2, 5, 5},  // 5B LSR dp+X
        '{1, 2, 2},  // 5C LSR A
        '{1, 2, 2},  // 5D MOV X, A
        '{3, 4, 4},  // 5E CMP Y, !abs
        '{3, 3, 3},  // 5F JMP !abs
        '{1, 2, 2},  // 60 CLRC
        '{1, 8, 8},  // 61 TCALL n
        '{2, 4, 4},  // 62 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 63 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // 64 CMP A, dp
        '{3, 4, 4},  // 65 CMP A, !abs
        '{1, 3, 3},  // 66 CMP A, (X)
        '{2, 6, 6},  // 67 CMP A, [dp+X]
        '{2, 2, 2},  // 68 CMP A, #imm
        '{3, 6, 6},  // 69 CMP dp, dp
        '{3, 4, 4},  // 6A AND1 C, /abs, bit
        '{2, 4, 4},  // 6B ROR dp
        '{3, 5, 5},  // 6C ROR !abs
        '{1, 4, 4},  // 6D PUSH Y
        '{3, 5, 7},  // 6E DBNZ dp, rel
        '{1, 5, 5},  // 6F RET
        '{2, 2, 4},  // 70 BVS rel
        '{1, 8, 8},  // 71 TCALL n
        '{2, 4, 4},  // 72 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 73 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // 74 CMP A, dp+X
        '{3, 5, 5},  // 75 CMP A, !abs+X
        '{3, 5, 5},  // 76 CMP A, !abs+Y
        '{2, 6, 6},  // 77 CMP A, [dp]+Y
        '{3, 5, 5},  // 78 CMP dp, #imm
        '{1, 5, 5},  // 79 CMP (X), (Y)
        '{2, 5, 5},  // 7A ADDW YA, dp
        '{2, 5, 5},  // 7B ROR dp+X
        '{1, 2, 2},  // 7C ROR A
        '{1, 2, 2},  // 7D MOV A, X
        '{2, 3, 3},  // 7E CMP Y, dp
        '{1, 6, 6},  // 7F RETI
        '{1, 2, 2},  // 80 SETC
        '{1, 8, 8},  // 81 TCALL n
        '{2, 4, 4},  // 82 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 83 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // 84 ADC A, dp
        '{3, 4, 4},  // 85 ADC A, !abs
        '{1, 3, 3},  // 86 ADC A, (X)
        '{2, 6, 6},  // 87 ADC A, [dp+X]
        '{2, 2, 2},  // 88 ADC A, #imm
        '{3, 6, 6},  // 89 ADC dp, dp
        '{3, 5, 5},  // 8A EOR1 C, abs, bit
        '{2, 4, 4},  // 8B DEC dp
        '{3, 5, 5},  // 8C DEC !abs
        '{2, 2, 2},  // 8D MOV Y, #imm
        '{1, 4, 4},  // 8E POP PSW
        '{3, 5, 5},  // 8F MOV dp, #imm
        '{2, 2, 4},  // 90 BCC rel
        '{1, 8, 8},  // 91 TCALL n
        '{2, 4, 4},  // 92 SET1/CLR1 dp, bit
        '{3, 5, 7},  // 93 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // 94 ADC A, dp+X
        '{3, 5, 5},  // 95 ADC A, !abs+X
        '{3, 5, 5},  // 96 ADC A, !abs+Y
        '{2, 6, 6},  // 97 ADC A, [dp]+Y
        '{3, 5, 5},  // 98 ADC dp, #imm
        '{1, 5, 5},  // 99 ADC (X), (Y)
        '{2, 5, 5},  // 9A SUBW YA, dp
        '{2, 5, 5},  // 9B DEC dp+X
        '{1, 2, 2},  // 9C DEC A
        '{1, 2, 2},  // 9D MOV X, SP
        '{1, 12, 12},  // 9E DIV YA, X
        '{1, 5, 5},  // 9F XCN A
        '{1, 3, 3},  // A0 EI
        '{1, 8, 8},  // A1 TCALL n
        '{2, 4, 4},  // A2 SET1/CLR1 dp, bit
        '{3, 5, 7},  // A3 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // A4 SBC A, dp
        '{3, 4, 4},  // A5 SBC A, !abs
        '{1, 3, 3},  // A6 SBC A, (X)
        '{2, 6, 6},  // A7 SBC A, [dp+X]
        '{2, 2, 2},  // A8 SBC A, #imm
        '{3, 6, 6},  // A9 SBC dp, dp
        '{3, 4, 4},  // AA MOV1 C, abs, bit
        '{2, 4, 4},  // AB INC dp
        '{3, 5, 5},  // AC INC !abs
        '{2, 2, 2},  // AD CMP Y, #imm
        '{1, 4, 4},  // AE POP A
        '{1, 4, 4},  // AF MOV (X)+, A
        '{2, 2, 4},  // B0 BCS rel
        '{1, 8, 8},  // B1 TCALL n
        '{2, 4, 4},  // B2 SET1/CLR1 dp, bit
        '{3, 5, 7},  // B3 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // B4 SBC A, dp+X
        '{3, 5, 5},  // B5 SBC A, !abs+X
        '{3, 5, 5},  // B6 SBC A, !abs+Y
        '{2, 6, 6},  // B7 SBC A, [dp]+Y
        '{3, 5, 5},  // B8 SBC dp, #imm
        '{1, 5, 5},  // B9 SBC (X), (Y)
        '{2, 5, 5},  // BA MOVW YA, dp
        '{2, 5, 5},  // BB INC dp+X
        '{1, 2, 2},  // BC INC A
        '{1, 2, 2},  // BD MOV SP, X
        '{1, 3, 3},  // BE DAS A
        '{1, 4, 4},  // BF MOV A, (X)+
        '{1, 3, 3},  // C0 DI
        '{1, 8, 8},  // C1 TCALL n
        '{2, 4, 4},  // C2 SET1/CLR1 dp, bit
        '{3, 5, 7},  // C3 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // C4 MOV dp, A
        '{3, 5, 5},  // C5 MOV !abs, A
        '{1, 4, 4},  // C6 MOV (X), A
        '{2, 7, 7},  // C7 MOV [dp+X], A
        '{2, 2, 2},  // C8 CMP X, #imm
        '{3, 5, 5},  // C9 MOV !abs, X
        '{3, 6, 6},  // CA MOV1 abs, bit, C
        '{2, 4, 4},  // CB MOV dp, Y
        '{3, 5, 5},  // CC MOV !abs, Y
        '{2, 2, 2},  // CD MOV X, #imm
        '{1, 4, 4},  // CE POP X
        '{1, 9, 9},  // CF MUL YA
        '{2, 2, 4},  // D0 BNE rel
        '{1, 8, 8},  // D1 TCALL n
        '{2, 4, 4},  // D2 SET1/CLR1 dp, bit
        '{3, 5, 7},  // D3 BBS/BBC dp, bit, rel
        '{2, 5, 5},  // D4 MOV dp+X, A
        '{3, 6, 6},  // D5 MOV !abs+X, A
        '{3, 6, 6},  // D6 MOV !abs+Y, A
        '{2, 7, 7},  // D7 MOV [dp]+Y, A
        '{2, 4, 4},  // D8 MOV dp, X
        '{2, 5, 5},  // D9 MOV dp+Y, X
        '{2, 5, 5},  // DA MOVW dp, YA: the wiki says 4; ares does five accesses (opcode, operand, read, two writes)
        '{2, 5, 5},  // DB MOV dp+X, Y
        '{1, 2, 2},  // DC DEC Y
        '{1, 2, 2},  // DD MOV A, Y
        '{3, 6, 8},  // DE CBNE dp+X, rel
        '{1, 3, 3},  // DF DAA A
        '{1, 2, 2},  // E0 CLRV
        '{1, 8, 8},  // E1 TCALL n
        '{2, 4, 4},  // E2 SET1/CLR1 dp, bit
        '{3, 5, 7},  // E3 BBS/BBC dp, bit, rel
        '{2, 3, 3},  // E4 MOV A, dp
        '{3, 4, 4},  // E5 MOV A, !abs
        '{1, 3, 3},  // E6 MOV A, (X)
        '{2, 6, 6},  // E7 MOV A, [dp+X]
        '{2, 2, 2},  // E8 MOV A, #imm
        '{3, 4, 4},  // E9 MOV X, !abs
        '{3, 5, 5},  // EA NOT1 abs, bit
        '{2, 3, 3},  // EB MOV Y, dp
        '{3, 4, 4},  // EC MOV Y, !abs
        '{1, 3, 3},  // ED NOTC
        '{1, 4, 4},  // EE POP Y
        '{1, 3, 3},  // EF SLEEP
        '{2, 2, 4},  // F0 BEQ rel
        '{1, 8, 8},  // F1 TCALL n
        '{2, 4, 4},  // F2 SET1/CLR1 dp, bit
        '{3, 5, 7},  // F3 BBS/BBC dp, bit, rel
        '{2, 4, 4},  // F4 MOV A, dp+X
        '{3, 5, 5},  // F5 MOV A, !abs+X
        '{3, 5, 5},  // F6 MOV A, !abs+Y
        '{2, 6, 6},  // F7 MOV A, [dp]+Y
        '{2, 3, 3},  // F8 MOV X, dp
        '{2, 4, 4},  // F9 MOV X, dp+Y
        '{3, 5, 5},  // FA MOV dp, dp
        '{2, 4, 4},  // FB MOV Y, dp+X
        '{1, 2, 2},  // FC INC Y
        '{1, 2, 2},  // FD MOV Y, A
        '{2, 4, 6},  // FE DBNZ Y, rel
        '{1, 2, 2}   // FF STOP
    };

    logic clk = 1'b0;
    logic rst_n = 1'b0;
    logic [7:0] ram [0:65535];
    wire  [15:0] adr;
    wire  [7:0]  wdat;
    wire         rd, wr;

    always #5 clk = ~clk;

    sony_spc700 dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_ce(1'b1), .i_dat(ram[adr]), .o_adr(adr), .o_dat(wdat),
        .o_rd(rd), .o_wr(wr)
    );

    always @(posedge clk) if (rst_n && wr) ram[adr] <= wdat;

    int pass_count = 0;
    int fail_count = 0;

    task automatic check(input string name, input int got, input int expected);
        if (got == expected) pass_count++;
        else begin
            fail_count++;
            $display("FAIL %s: got %0d expected %0d", name, got, expected);
        end
    endtask

    // Runs one variant. cycles is -1 if no second fetch arrives within the budget.
    task automatic run(input logic [7:0] op, input logic [7:0] psw, input logic [7:0] fill,
                       input logic [7:0] y, output int cycles, output int next_adr);
        int count = -1;
        cycles = -1;
        next_adr = -1;
        for (int i = 0; i < 65536; i++) ram[i] = fill;
        ram[16'hFFFE] = PROG_ADR[7:0];
        ram[16'hFFFF] = PROG_ADR[15:8];
        ram[16'h01F0] = psw;                       // Popped by the prelude (SP is $EF)
        ram[PROG_ADR + 16'd0] = 8'h8D;             // MOV Y,#y
        ram[PROG_ADR + 16'd1] = y;
        ram[PROG_ADR + 16'd2] = 8'h8E;             // POP PSW
        ram[OP_ADR] = op;
        rst_n = 1'b0;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;
        for (int i = 0; i < BUDGET + 16; i++) begin
            @(posedge clk);
            if (dut.r_state == dut.S_FETCH) begin
                if (count >= 0) begin
                    cycles = count;
                    next_adr = int'(adr);
                    break;
                end
                if (adr == OP_ADR) count = 0;
            end
            if (count >= 0) count++;
            if (count > BUDGET) break;
            @(negedge clk);
        end
    endtask

    function automatic logic is_flow(input logic [7:0] op);
        // Instructions that may not continue at the next byte.
        return (op[3:0] == 4'h0 && op[4]) || op[3:0] == 4'h1 || op[3:0] == 4'h3
            || op == 8'h2E || op == 8'hDE || op == 8'h6E || op == 8'hFE || op == 8'h0F
            || op == 8'h1F || op == 8'h2F || op == 8'h3F || op == 8'h4F || op == 8'h5F
            || op == 8'h6F || op == 8'h7F;
    endfunction

    initial begin
        logic [7:0] psws [0:1] = '{8'h00, 8'hCF};
        logic [7:0] fills [0:2] = '{8'h00, 8'hFF, 8'h01};
        logic [7:0] ys [0:1] = '{8'h00, 8'h01};
        for (int o = 0; o < 256; o++) begin
            automatic int lo = 1000, hi = -1, len = -1, c, a;
            automatic logic [7:0] op = 8'(o);
            for (int p = 0; p < 2; p++) for (int f = 0; f < 3; f++) for (int y = 0; y < 2; y++) begin
                run(op, psws[p], fills[f], ys[y], c, a);
                if (c >= 0) begin
                    if (c < lo) lo = c;
                    if (c > hi) hi = c;
                    if (a >= 0) len = a - int'(OP_ADR);
                end
            end
            if (op == 8'hEF || op == 8'hFF) begin
                check($sformatf("%02x halts", o), hi, -1);
            end
            else begin
                check($sformatf("%02x cycles", o), lo, TABLE[o][1]);
                check($sformatf("%02x cycles taken", o), hi, TABLE[o][2]);
                if (!is_flow(op)) check($sformatf("%02x bytes", o), len, TABLE[o][0]);
            end
        end
        $display("sony_spc700_cycles_tb: %0d PASS, %0d FAIL", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "sony_spc700_cycles_tb failed");
        $finish;
    end
endmodule
`default_nettype wire
