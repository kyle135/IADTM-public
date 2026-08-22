//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module alu_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer N     = 32,
    parameter integer O     = $clog2(N)
);
    import uvm_pkg::*;
    import mips32_1_hdl_pkg::*;
    import alu_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local Parameters
    //-------------------------------------------------------------------------
    localparam MAX_DELAY=150;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit clk  = 1'b1;
    int unsigned error_count = 0;

    // Clock
    always #5 clk = ~clk;

    // Helper: build R-type instruction
    function automatic logic [31:0] make_rtype(
        input logic [5:0] funct,
        input logic [4:0] rs,
        input logic [4:0] rt,
        input logic [4:0] rd,
        input logic [4:0] shamt
    );
        make_rtype = {6'h00, rs, rt, rd, shamt, funct};
    endfunction

    // Apply one R-type arithmetic/logical (non-shift) test
    task automatic do_rtype_arith_logical(input logic [5:0] funct);
        logic [31:0] a_val, b_val;
        logic signed [31:0] sa, sb, sres;
        logic [31:0] ures;
        logic [63:0] wide;
        logic [31:0] instr;
        logic [4:0] rs, rt, rd;
        rs = $urandom_range(1,31);
        rt = $urandom_range(1,31);
        rd = $urandom_range(1,31);
        a_val = $urandom();
        b_val = $urandom();
        alu_intf.GPR_a = a_val;
        alu_intf.GPR_b = b_val;
        alu_intf.GPR_c = 32'h0;
        instr = make_rtype(funct, rs, rt, rd, 5'd0);
        alu_intf.Instruction = instr;
        alu_intf.program_counter += 4;

        // Compute expected
        sa = a_val; sb = b_val;
        case (funct)
            6'h20: sres = sa + sb;       // ADD
            6'h21: sres = sa + sb;       // ADDU (ignore overflow)
            6'h22: sres = sa - sb;       // SUB
            6'h23: sres = sa - sb;       // SUBU
            6'h24: sres = sa & sb;       // AND
            6'h25: sres = sa | sb;       // OR
            6'h26: sres = sa ^ sb;       // XOR
            6'h27: sres = ~(sa | sb);    // NOR
            6'h2A: sres = (sa < sb);     // SLT
            6'h2B: sres = ($unsigned(a_val) < $unsigned(b_val)); // SLTU
            default: sres = 'x;
        endcase
        ures = sres;

        // Wait one cycle for DUT
        @(posedge clk);

        // Determine which GPR*_val asserted and fetch data
        logic [31:0] got;
        int val_count = 0;
        if (alu_intf.GPR_a_val) begin got = alu_intf.GPR_a_dat; val_count++; end
        if (alu_intf.GPR_b_val) begin got = alu_intf.GPR_b_dat; val_count++; end
        if (alu_intf.GPR_c_val) begin got = alu_intf.GPR_c_dat; val_count++; end

        if (val_count != 1 || got !== ures) begin
            error_count++;
            $display("[%0t] RTYPE funct=0x%02h a=0x%08h b=0x%08h exp=0x%08h got=0x%08h vals=%0d",
                     $time, funct, a_val, b_val, ures, got, val_count);
        end

        // Basic flag checks (overflow & zero) where meaningful
        if (funct inside {6'h20,6'h21,6'h22,6'h23}) begin
            logic overflow_exp;
            if (funct inside {6'h20,6'h22}) begin
                // Signed overflow detection
                logic signed [31:0] ssum = (funct inside {6'h20,6'h21}) ? (sa + sb) : (sa - sb);
                overflow_exp = ((sa[31] == ( (funct inside {6'h20,6'h21}) ? sb[31] : (~sb)[31])) &&
                                (ssum[31] != sa[31]));
            end else overflow_exp = 1'b0;
            if (alu_intf.SPR_o_val !== overflow_exp) begin
                error_count++;
                $display("[%0t] OVERFLOW mismatch funct=0x%02h exp=%0b got=%0b",
                    $time, funct, overflow_exp, alu_intf.SPR_o_val);
            end
        end
        if (alu_intf.SPR_z_val !== (ures==32'h0)) begin
            error_count++;
            $display("[%0t] ZERO flag mismatch funct=0x%02h exp=%0b got=%0b",
                $time, funct, (ures==32'h0), alu_intf.SPR_z_val);
        end
    endtask

    // Shift operations
    task automatic do_shift(input logic [5:0] funct);
        logic [31:0] src, exp;
        logic [4:0] shamt;
        logic [31:0] instr;
        shamt = $urandom_range(0,31);
        src   = $urandom();
        alu_intf.GPR_b = src; // rt source
        alu_intf.GPR_a = 32'h0;
        alu_intf.GPR_c = 32'h0;
        instr = make_rtype(funct, 5'd0, 5'd2, 5'd3, shamt); // rs=0 per spec for shifts
        alu_intf.Instruction = instr;
        alu_intf.program_counter += 4;

        case (funct)
            6'h00: exp = src << shamt;                       // SLL
            6'h02: exp = src >> shamt;                       // SRL
            6'h03: exp = $signed(src) >>> shamt;             // SRA
            default: exp = 'x;
        endcase

        @(posedge clk);

        logic [31:0] got;
        if (alu_intf.GPR_a_val) got = alu_intf.GPR_a_dat;
        if (alu_intf.GPR_b_val) got = alu_intf.GPR_b_dat;
        if (alu_intf.GPR_c_val) got = alu_intf.GPR_c_dat;

        if (got !== exp) begin
            error_count++;
            $display("[%0t] SHIFT funct=0x%02h shamt=%0d src=0x%08h exp=0x%08h got=0x%08h",
                     $time, funct, shamt, src, exp, got);
        end
    endtask

    // multiply / divide
    task automatic do_mult_div(input logic [5:0] funct);
        logic [31:0] a_val, b_val;
        logic signed [31:0] sa, sb;
        logic signed [63:0] sprod;
        logic [63:0] uprod;
        logic signed [31:0] squot, srem;
        logic [31:0] uquot, urem;
        logic [31:0] instr;
        a_val = $urandom();
        b_val = $urandom();
        // avoid divide by zero for DIV/DIVU
        if (funct inside {6'h1A,6'h1B} && b_val == 0) b_val = 32'h1;

        alu_intf.GPR_a = a_val;
        alu_intf.GPR_b = b_val;
        alu_intf.GPR_c = 32'h0;
        instr = make_rtype(funct, 5'd1, 5'd2, 5'd0, 5'd0);
        alu_intf.Instruction = instr;
        alu_intf.program_counter += 4;

        sa = a_val; sb = b_val;
        sprod = sa * sb;
        uprod = $unsigned(a_val) * $unsigned(b_val);
        squot = sa / sb; srem = sa % sb;
        uquot = $unsigned(a_val) / $unsigned(b_val);
        urem  = $unsigned(a_val) % $unsigned(b_val);

        @(posedge clk);

        case (funct)
            6'h18: begin // MULT
                if (alu_intf.SPR_h_dat !== sprod[63:32] || alu_intf.SPR_l_dat !== sprod[31:0]) begin
                    error_count++;
                    $display("[%0t] MULT a=0x%08h b=0x%08h expHI=0x%08h expLO=0x%08h gotHI=0x%08h gotLO=0x%08h",
                        $time, a_val, b_val, sprod[63:32], sprod[31:0], alu_intf.SPR_h_dat, alu_intf.SPR_l_dat);
                end
            end
            6'h19: begin // MULTU
                if (alu_intf.SPR_h_dat !== uprod[63:32] || alu_intf.SPR_l_dat !== uprod[31:0]) begin
                    error_count++;
                    $display("[%0t] MULTU a=0x%08h b=0x%08h expHI=0x%08h expLO=0x%08h gotHI=0x%08h gotLO=0x%08h",
                        $time, a_val, b_val, uprod[63:32], uprod[31:0], alu_intf.SPR_h_dat, alu_intf.SPR_l_dat);
                end
            end
            6'h1A: begin // DIV
                if (alu_intf.SPR_h_dat !== srem[31:0] || alu_intf.SPR_l_dat !== squot[31:0]) begin
                    error_count++;
                    $display("[%0t] DIV a=0x%08h b=0x%08h expREM=0x%08h expQUO=0x%08h gotHI=0x%08h gotLO=0x%08h",
                        $time, a_val, b_val, srem[31:0], squot[31:0], alu_intf.SPR_h_dat, alu_intf.SPR_l_dat);
                end
            end
            6'h1B: begin // DIVU
                if (alu_intf.SPR_h_dat !== urem || alu_intf.SPR_l_dat !== uquot) begin
                    error_count++;
                    $display("[%0t] DIVU a=0x%08h b=0x%08h expREM=0x%08h expQUO=0x%08h gotHI=0x%08h gotLO=0x%08h",
                        $time, a_val, b_val, urem, uquot, alu_intf.SPR_h_dat, alu_intf.SPR_l_dat);
                end
            end
        endcase
    endtask

    //---------------------------------------------------------------------------------------------
    // UVM Test Bench Components
    //---------------------------------------------------------------------------------------------
    //    ALUConfig    alu_cfg;               // The alu Confgiuration Object.
    ALUInterface alu_intf(clk);         // Interface to connect DUT to UVM test

    //---------------------------------------------------------------------------------------------
    // UVM Test Start / Random alu Instruction Tests
    //---------------------------------------------------------------------------------------------
    initial begin
        $dumpfile("alu.vcd");
        $dumpvars(0, alu_tb);
        $dumpon;

        alu_intf.rst_n = 1'b0;
        repeat (5) @(posedge clk);
        alu_intf.rst_n = 1'b1;

        // Arithmetic / Logical funct list (excluding shifts, mult/div)
        logic [5:0] arith_log_list[] = '{6'h20,6'h21,6'h22,6'h23,6'h24,6'h25,6'h26,6'h27,6'h2A,6'h2B};
        logic [5:0] shift_list[]     = '{6'h00,6'h02,6'h03};
        logic [5:0] mult_div_list[]  = '{6'h18,6'h19,6'h1A,6'h1B};

        int iterations = 50;

        // Arithmetic/Logical
        foreach (arith_log_list[i]) begin
            repeat (iterations) do_rtype_arith_logical(arith_log_list[i]);
        end

        // Shifts
        foreach (shift_list[i]) begin
            repeat (iterations) do_shift(shift_list[i]);
        end

        // multiply / divide
        foreach (mult_div_list[i]) begin
            repeat (iterations) do_mult_div(mult_div_list[i]);
        end

        $display("alu randomized test complete. Errors=%0d", error_count);
        if (error_count==0) $display("PASS");
        else $display("FAIL");
        #20;
        $finish;
    end

endmodule : alu_tb

