//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_decoder_tb.sv
//  Module:      ricoh_5a22_decoder_tb
//  Description:
//      Gate 2 directed testbench. Checks all 256 opcodes (mnemonic + addressing
//      mode) against the WDC 65C816 opcode matrix, instruction lengths in every
//      M/X width combination, operand-width and cycle-shape flags on spot opcodes,
//      structural flag invariants over the full opcode space, and the fetch path
//      (instruction register -> decoder).
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ricoh_5a22_decoder_tb;

`include "ricoh_5a22_defs.svh"

    logic        clk;
    logic        rst_n;
    logic        ir_load;
    logic [7:0]  ir_data;
    logic [7:0]  ir_opcode;
    logic        ir_valid;

    logic [7:0]  opcode;
    logic        acc8, idx8;
    logic [6:0]  mn;
    logic [4:0]  am;
    logic [2:0]  width_sel;
    logic [1:0]  op_bytes;
    logic [2:0]  len;
    logic        mem_read, mem_write, rmw, branch, jump, call, ret, trap, push, pull, uses_dp;

    int          fails;
    string       exp_tbl [256];

    // Decoder is driven by the instruction register to exercise the fetch path.
    ricoh_5a22_instruction_register u_ir (
        .i_clk(clk), .i_rst_n(rst_n), .i_load(ir_load), .i_data(ir_data),
        .o_opcode(ir_opcode), .o_ir_valid(ir_valid)
    );

    ricoh_5a22_decoder dut (
        .i_opcode(opcode), .i_acc8(acc8), .i_idx8(idx8),
        .o_mnemonic(mn), .o_addr_mode(am), .o_width_sel(width_sel), .o_op_bytes(op_bytes),
        .o_len(len), .o_mem_read(mem_read), .o_mem_write(mem_write), .o_rmw(rmw),
        .o_branch(branch), .o_jump(jump), .o_call(call), .o_return(ret), .o_trap(trap),
        .o_push(push), .o_pull(pull), .o_uses_dp(uses_dp)
    );

    always #5 clk = ~clk;

    // Mnemonic IDs are alphabetical, three characters each (filled in the initial block).
    string mn_names;

    function automatic string mn_name(input logic [6:0] id);
        int i;
        i = int'(id) * 3;
        return mn_names.substr(i, i + 2);
    endfunction

    function automatic string am_name(input logic [4:0] id);
        case (id)
            AM_IMP:      return "imp";
            AM_ACC:      return "acc";
            AM_IMM_M:    return "#m";
            AM_IMM_X:    return "#x";
            AM_IMM_8:    return "#8";
            AM_REL:      return "rel";
            AM_RELL:     return "rell";
            AM_STK:      return "stk";
            AM_STK_ABS:  return "pea";
            AM_STK_RELL: return "per";
            AM_ABSI:     return "(abs)";
            AM_ABSIX:    return "(abs,x)";
            AM_ABSIL:    return "[abs]";
            AM_BM:       return "bm";
            AM_DP:       return "dp";
            AM_DPX:      return "dp,x";
            AM_DPY:      return "dp,y";
            AM_DPI:      return "(dp)";
            AM_DPIX:     return "(dp,x)";
            AM_DPIY:     return "(dp),y";
            AM_DPIL:     return "[dp]";
            AM_DPILY:    return "[dp],y";
            AM_ABS:      return "abs";
            AM_ABSX:     return "abs,x";
            AM_ABSY:     return "abs,y";
            AM_ABSL:     return "long";
            AM_ABSLX:    return "long,x";
            AM_SR:       return "sr";
            AM_SRIY:     return "(sr),y";
            AM_STK_DPI:  return "pei";
            default:     return "???";
        endcase
    endfunction

    // Operand bytes per WDC datasheet "Bytes" column (opcode excluded), by mode token.
    function automatic int exp_op_bytes(input string tok, input bit acc8_f, input bit idx8_f);
        case (tok)
            "imp", "acc", "stk":                                   return 0;
            "#m":                                                  return acc8_f ? 1 : 2;
            "#x":                                                  return idx8_f ? 1 : 2;
            "#8", "rel", "dp", "dp,x", "dp,y", "(dp)", "(dp,x)",
            "(dp),y", "[dp]", "[dp],y", "sr", "(sr),y", "pei":     return 1;
            "rell", "pea", "per", "(abs)", "(abs,x)", "[abs]",
            "bm", "abs", "abs,x", "abs,y":                         return 2;
            "long", "long,x":                                      return 3;
            default:                                               return -1;
        endcase
    endfunction

    task automatic row(input int base,
        input string s0,  input string s1,  input string s2,  input string s3,
        input string s4,  input string s5,  input string s6,  input string s7,
        input string s8,  input string s9,  input string sA,  input string sB,
        input string sC,  input string sD,  input string sE,  input string sF);
        exp_tbl[base+0]  = s0;  exp_tbl[base+1]  = s1;  exp_tbl[base+2]  = s2;  exp_tbl[base+3]  = s3;
        exp_tbl[base+4]  = s4;  exp_tbl[base+5]  = s5;  exp_tbl[base+6]  = s6;  exp_tbl[base+7]  = s7;
        exp_tbl[base+8]  = s8;  exp_tbl[base+9]  = s9;  exp_tbl[base+10] = sA;  exp_tbl[base+11] = sB;
        exp_tbl[base+12] = sC;  exp_tbl[base+13] = sD;  exp_tbl[base+14] = sE;  exp_tbl[base+15] = sF;
    endtask

    task automatic check(input bit cond, input string msg);
        if (!cond) begin
            fails = fails + 1;
            $display("FAIL: %s", msg);
        end
    endtask

    // Decode one opcode with the given flags and settle.
    task automatic apply(input logic [7:0] op, input bit a8, input bit i8);
        opcode = op;
        acc8   = a8;
        idx8   = i8;
        #1;
    endtask

    task automatic fill_matrix;
        row(8'h00, "BRK #8", "ORA (dp,x)", "COP #8", "ORA sr", "TSB dp", "ORA dp", "ASL dp", "ORA [dp]",
                   "PHP stk", "ORA #m", "ASL acc", "PHD stk", "TSB abs", "ORA abs", "ASL abs", "ORA long");
        row(8'h10, "BPL rel", "ORA (dp),y", "ORA (dp)", "ORA (sr),y", "TRB dp", "ORA dp,x", "ASL dp,x", "ORA [dp],y",
                   "CLC imp", "ORA abs,y", "INC acc", "TCS imp", "TRB abs", "ORA abs,x", "ASL abs,x", "ORA long,x");
        row(8'h20, "JSR abs", "AND (dp,x)", "JSL long", "AND sr", "BIT dp", "AND dp", "ROL dp", "AND [dp]",
                   "PLP stk", "AND #m", "ROL acc", "PLD stk", "BIT abs", "AND abs", "ROL abs", "AND long");
        row(8'h30, "BMI rel", "AND (dp),y", "AND (dp)", "AND (sr),y", "BIT dp,x", "AND dp,x", "ROL dp,x", "AND [dp],y",
                   "SEC imp", "AND abs,y", "DEC acc", "TSC imp", "BIT abs,x", "AND abs,x", "ROL abs,x", "AND long,x");
        row(8'h40, "RTI stk", "EOR (dp,x)", "WDM #8", "EOR sr", "MVP bm", "EOR dp", "LSR dp", "EOR [dp]",
                   "PHA stk", "EOR #m", "LSR acc", "PHK stk", "JMP abs", "EOR abs", "LSR abs", "EOR long");
        row(8'h50, "BVC rel", "EOR (dp),y", "EOR (dp)", "EOR (sr),y", "MVN bm", "EOR dp,x", "LSR dp,x", "EOR [dp],y",
                   "CLI imp", "EOR abs,y", "PHY stk", "TCD imp", "JML long", "EOR abs,x", "LSR abs,x", "EOR long,x");
        row(8'h60, "RTS stk", "ADC (dp,x)", "PER per", "ADC sr", "STZ dp", "ADC dp", "ROR dp", "ADC [dp]",
                   "PLA stk", "ADC #m", "ROR acc", "RTL stk", "JMP (abs)", "ADC abs", "ROR abs", "ADC long");
        row(8'h70, "BVS rel", "ADC (dp),y", "ADC (dp)", "ADC (sr),y", "STZ dp,x", "ADC dp,x", "ROR dp,x", "ADC [dp],y",
                   "SEI imp", "ADC abs,y", "PLY stk", "TDC imp", "JMP (abs,x)", "ADC abs,x", "ROR abs,x", "ADC long,x");
        row(8'h80, "BRA rel", "STA (dp,x)", "BRL rell", "STA sr", "STY dp", "STA dp", "STX dp", "STA [dp]",
                   "DEY imp", "BIT #m", "TXA imp", "PHB stk", "STY abs", "STA abs", "STX abs", "STA long");
        row(8'h90, "BCC rel", "STA (dp),y", "STA (dp)", "STA (sr),y", "STY dp,x", "STA dp,x", "STX dp,y", "STA [dp],y",
                   "TYA imp", "STA abs,y", "TXS imp", "TXY imp", "STZ abs", "STA abs,x", "STZ abs,x", "STA long,x");
        row(8'hA0, "LDY #x", "LDA (dp,x)", "LDX #x", "LDA sr", "LDY dp", "LDA dp", "LDX dp", "LDA [dp]",
                   "TAY imp", "LDA #m", "TAX imp", "PLB stk", "LDY abs", "LDA abs", "LDX abs", "LDA long");
        row(8'hB0, "BCS rel", "LDA (dp),y", "LDA (dp)", "LDA (sr),y", "LDY dp,x", "LDA dp,x", "LDX dp,y", "LDA [dp],y",
                   "CLV imp", "LDA abs,y", "TSX imp", "TYX imp", "LDY abs,x", "LDA abs,x", "LDX abs,y", "LDA long,x");
        row(8'hC0, "CPY #x", "CMP (dp,x)", "REP #8", "CMP sr", "CPY dp", "CMP dp", "DEC dp", "CMP [dp]",
                   "INY imp", "CMP #m", "DEX imp", "WAI imp", "CPY abs", "CMP abs", "DEC abs", "CMP long");
        row(8'hD0, "BNE rel", "CMP (dp),y", "CMP (dp)", "CMP (sr),y", "PEI pei", "CMP dp,x", "DEC dp,x", "CMP [dp],y",
                   "CLD imp", "CMP abs,y", "PHX stk", "STP imp", "JML [abs]", "CMP abs,x", "DEC abs,x", "CMP long,x");
        row(8'hE0, "CPX #x", "SBC (dp,x)", "SEP #8", "SBC sr", "CPX dp", "SBC dp", "INC dp", "SBC [dp]",
                   "INX imp", "SBC #m", "NOP imp", "XBA imp", "CPX abs", "SBC abs", "INC abs", "SBC long");
        row(8'hF0, "BEQ rel", "SBC (dp),y", "SBC (dp)", "SBC (sr),y", "PEA pea", "SBC dp,x", "INC dp,x", "SBC [dp],y",
                   "SED imp", "SBC abs,y", "PLX stk", "XCE imp", "JSR (abs,x)", "SBC abs,x", "INC abs,x", "SBC long,x");
    endtask

    initial begin
        string got;
        string tok;
        int    n;
        int    nrmw;
        int    nflow;

        clk     = 1'b0;
        rst_n   = 1'b0;
        ir_load = 1'b0;
        ir_data = 8'h00;
        fails   = 0;
        mn_names = {
            "ADCANDASLBCCBCSBEQBITBMIBNEBPLBRABRKBRLBVCBVSCLCCLDCLICLVCMPCOPCPXCPYDECDEXDEYEOR",
            "INCINXINYJMLJMPJSLJSRLDALDXLDYLSRMVNMVPNOPORAPEAPEIPERPHAPHBPHDPHKPHPPHXPHYPLAPLB",
            "PLDPLPPLXPLYREPROLRORRTIRTLRTSSBCSECSEDSEISEPSTASTPSTXSTYSTZTAXTAYTCDTCSTDCTRBTSB",
            "TSCTSXTXATXSTXYTYATYXWAIWDMXBAXCE"
        };
        fill_matrix();

        // --- Full opcode matrix: mnemonic and addressing mode ---
        for (n = 0; n < 256; n++) begin
            apply(n[7:0], 1'b1, 1'b1);
            got = {mn_name(mn), " ", am_name(am)};
            if (got != exp_tbl[n]) begin
                fails = fails + 1;
                $display("FAIL: opcode %02h decoded as '%s', expected '%s'", n[7:0], got, exp_tbl[n]);
            end
        end

        // --- Instruction lengths in all four M/X combinations ---
        for (n = 0; n < 256; n++) begin
            tok = exp_tbl[n].substr(4, exp_tbl[n].len() - 1);
            for (int f = 0; f < 4; f++) begin
                apply(n[7:0], f[0], f[1]);
                if (int'(len) != 1 + exp_op_bytes(tok, f[0], f[1])) begin
                    fails = fails + 1;
                    $display("FAIL: opcode %02h len=%0d acc8=%0d idx8=%0d (%s)",
                             n[7:0], len, f[0], f[1], exp_tbl[n]);
                end
            end
        end

        // --- Operand width and cycle-shape spot checks (acc8=idx8=1) ---
        apply(8'hAD, 1'b1, 1'b1);   // LDA abs
        check(width_sel == W_M && mem_read && !mem_write && !rmw && !uses_dp, "LDA abs");
        apply(8'h8D, 1'b1, 1'b1);   // STA abs
        check(!mem_read && mem_write && !rmw, "STA abs");
        apply(8'hEE, 1'b1, 1'b1);   // INC abs
        check(mem_read && mem_write && rmw && width_sel == W_M, "INC abs is RMW");
        apply(8'h1A, 1'b1, 1'b1);   // INC A
        check(!mem_read && !mem_write && !rmw, "INC A touches no memory");
        apply(8'hA5, 1'b1, 1'b1);   // LDA dp
        check(uses_dp, "LDA dp uses direct page");
        apply(8'hA7, 1'b1, 1'b1);   // LDA [dp]
        check(uses_dp && mem_read, "LDA [dp] uses direct page");
        apply(8'hAF, 1'b1, 1'b1);   // LDA long
        check(!uses_dp && mem_read && op_bytes == 2'd3, "LDA long does not use direct page");
        apply(8'hA2, 1'b1, 1'b1);   // LDX #
        check(width_sel == W_X && !mem_read, "LDX # width follows X, no memory access");
        apply(8'h4C, 1'b1, 1'b1);   // JMP abs
        check(jump && !mem_read && !call, "JMP abs");
        apply(8'h6C, 1'b1, 1'b1);   // JMP (abs)
        check(jump && !mem_read, "JMP (abs) pointer fetch is not a data read");
        apply(8'h22, 1'b1, 1'b1);   // JSL
        check(call && !jump && !mem_read, "JSL");
        apply(8'h6B, 1'b1, 1'b1);   // RTL
        check(ret && !call, "RTL");
        apply(8'h00, 1'b1, 1'b1);   // BRK
        check(trap && !branch, "BRK");
        apply(8'h82, 1'b1, 1'b1);   // BRL
        check(branch && len == 3'd3, "BRL");
        apply(8'hD4, 1'b1, 1'b1);   // PEI
        check(push && mem_read && !mem_write && uses_dp && width_sel == W_16, "PEI");
        apply(8'hF4, 1'b1, 1'b1);   // PEA
        check(push && !mem_read && width_sel == W_16, "PEA");
        apply(8'hFA, 1'b1, 1'b1);   // PLX
        check(pull && !push && width_sel == W_X, "PLX");
        apply(8'h8B, 1'b1, 1'b1);   // PHB
        check(push && width_sel == W_8, "PHB");
        apply(8'h54, 1'b1, 1'b1);   // MVN
        check(mem_read && mem_write && width_sel == W_NONE && len == 3'd3, "MVN");
        apply(8'h5B, 1'b1, 1'b1);   // TCD
        check(width_sel == W_16, "TCD is 16-bit regardless of M");
        apply(8'hAA, 1'b1, 1'b1);   // TAX
        check(width_sel == W_X, "TAX width follows X");
        apply(8'h8A, 1'b1, 1'b1);   // TXA
        check(width_sel == W_M, "TXA width follows M");
        apply(8'hEB, 1'b1, 1'b1);   // XBA
        check(width_sel == W_8, "XBA");
        apply(8'hEA, 1'b1, 1'b1);   // NOP
        check(width_sel == W_NONE && !mem_read && !mem_write && !branch, "NOP");

        // --- Structural invariants over every opcode ---
        nrmw  = 0;
        nflow = 0;
        for (n = 0; n < 256; n++) begin
            apply(n[7:0], 1'b1, 1'b1);
            if (rmw && !(mem_read && mem_write))
                check(1'b0, $sformatf("opcode %02h: RMW must read and write", n[7:0]));
            if (branch && (jump || call || ret || trap))
                check(1'b0, $sformatf("opcode %02h: branch overlaps another flow class", n[7:0]));
            if (push && pull)
                check(1'b0, $sformatf("opcode %02h: push and pull both set", n[7:0]));
            if (len < 3'd1 || len > 3'd4)
                check(1'b0, $sformatf("opcode %02h: length %0d out of range", n[7:0], len));
            if (rmw) nrmw++;
            if (jump || call) nflow++;
        end
        // ASL/LSR/ROL/ROR/INC/DEC x 4 memory modes + TSB/TRB x 2 modes
        check(nrmw == 28,  $sformatf("RMW opcode count %0d != 28", nrmw));
        // JMP 4C/6C/7C, JML 5C/DC, JSR 20/FC, JSL 22
        check(nflow == 8,  $sformatf("JMP/JML/JSR/JSL opcode count %0d != 8", nflow));

        // --- Fetch path: instruction register -> decoder ---
        #20 rst_n = 1'b1;
        @(posedge clk); #1;
        check(ir_opcode == 8'hEA && !ir_valid, "IR reset state");
        @(negedge clk);
        ir_load = 1'b1;
        ir_data = 8'hA9;            // LDA #imm
        @(posedge clk); #1;
        ir_load = 1'b0;
        check(ir_valid && ir_opcode == 8'hA9, "IR captured opcode");
        apply(ir_opcode, 1'b1, 1'b1);
        check(mn == MN_LDA && am == AM_IMM_M && len == 3'd2, "IR->decoder LDA # (8-bit)");
        apply(ir_opcode, 1'b0, 1'b1);
        check(len == 3'd3, "IR->decoder LDA # (16-bit)");

        if (fails == 0)
            $display("[PASS] ricoh_5a22_decoder_tb");
        else
            $display("[FAIL] ricoh_5a22_decoder_tb: %0d failures", fails);

        $finish(fails == 0 ? 0 : 1);
    end

endmodule

`default_nettype wire
