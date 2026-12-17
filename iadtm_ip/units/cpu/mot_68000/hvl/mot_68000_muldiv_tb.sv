// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
// Unit regression for mot_68000_muldiv: MULU/MULS/DIVU/DIVS against a reference model
// built from SystemVerilog's own arithmetic (whose / and % truncate toward zero with
// the remainder taking the dividend's sign, as the 68000 does). Edge cases first --
// zero and all-ones operands, -32768, $80000000, the overflow boundaries -- then
// 20,000 random operand pairs per operation, weighted towards small divisors and
// in-range quotients. Checks the result, overflow, N and Z, and that a divide takes
// 16 loop cycles and a multiply one.
module mot_68000_muldiv_tb;
    logic        clk, rst_n;
    logic        start;
    logic [ 1:0] op;
    logic [15:0] src;
    logic [31:0] dst;
    logic        busy, done, ovf, n, z;
    logic [31:0] result;
    int          errors;
    int          checks;
    int          fast_cycles;                   // Multiply / early overflow (first seen)
    logic [31:0] dvals [0:10];                  // Edge-case dividends / multiplicands
    logic [15:0] svals [0:6];                   // Edge-case divisors / multipliers

    mot_68000_muldiv dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_ce ( 1'b1 ), .i_start ( start ), .i_op ( op ),
        .i_src ( src ), .i_dst ( dst ), .o_busy ( busy ), .o_done ( done ),
        .o_result ( result ), .o_overflow ( ovf ), .o_n ( n ), .o_z ( z )
    );

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    task automatic run_one(input logic [1:0] o, input logic [31:0] d, input logic [15:0] s);
        longint dd, ss, q, r;
        logic [31:0] exp_res;
        logic        exp_ovf, exp_n, exp_z;
        logic        exp_fast;                  // Multiply, or a quotient magnitude >= 65536
        longint      mdd, mss;
        int          cycles;
        // reference
        exp_ovf = 1'b0;
        exp_res = 32'd0;
        case (o)
            2'b00: exp_res = d[15:0] * s;
            2'b01: exp_res = 32'($signed(d[15:0]) * $signed(s));
            2'b10: begin
                q = longint'(d) / longint'(s);
                r = longint'(d) % longint'(s);
                exp_ovf = (q > 64'hFFFF);
                exp_res = {r[15:0], q[15:0]};
            end
            default: begin
                dd = longint'($signed(d));
                ss = longint'($signed(s));
                q  = dd / ss;
                r  = dd % ss;
                exp_ovf = (q < -32768) || (q > 32767);
                exp_res = {r[15:0], q[15:0]};
            end
        endcase
        mdd = (o == 2'b11) ? ((dd < 0) ? -dd : dd) : longint'(d);
        mss = (o == 2'b11) ? ((ss < 0) ? -ss : ss) : longint'(s);
        exp_fast = !o[1] || ((mdd >> 16) >= mss);
        exp_n = o[1] ? exp_res[15] : exp_res[31];
        exp_z = o[1] ? (exp_res[15:0] == 16'd0) : (exp_res == 32'd0);
        // run
        @(negedge clk);
        op = o; src = s; dst = d; start = 1'b1;
        @(negedge clk);
        start = 1'b0;
        cycles = 1;
        while (!done) begin
            @(negedge clk);
            cycles++;
            if (cycles > 40) $fatal(1, "no completion for op %0d %h / %h", o, d, s);
        end
        checks++;
        if (ovf !== exp_ovf ||
            (!exp_ovf && (result !== exp_res || n !== exp_n || z !== exp_z))) begin
            errors++;
            if (errors <= 10)
                $display("MISMATCH op %0d dst %h src %h: got %h ovf %b n %b z %b, expected %h ovf %b n %b z %b",
                         o, d, s, result, ovf, n, z, exp_res, exp_ovf, exp_n, exp_z);
        end
        // a multiply, or a divide whose quotient magnitude can't fit in 16 bits, answers
        // at once; any other divide takes 17 more cycles (16 loop steps and the sign
        // fix-up, which is also where a signed quotient beyond -32768..32767 is caught)
        if (exp_fast) begin
            if (fast_cycles < 0) fast_cycles = cycles;
            if (cycles != fast_cycles)
                $fatal(1, "op %0d %h / %h took %0d cycles, expected %0d", o, d, s, cycles, fast_cycles);
        end else if (fast_cycles >= 0 && cycles != fast_cycles + 17) begin
            $fatal(1, "divide %h / %h took %0d cycles, expected %0d", d, s, cycles, fast_cycles + 17);
        end
    endtask

    initial begin
        logic [31:0] d;
        logic [15:0] s;
        rst_n = 1'b0; start = 1'b0; op = 2'b00; src = '0; dst = '0;
        errors = 0; checks = 0; fast_cycles = -1;
        repeat (2) @(negedge clk);
        rst_n = 1'b1;

        // edge cases
        begin
            dvals[0] = 32'h0;         dvals[1] = 32'h1;          dvals[2]  = 32'hFFFF;
            dvals[3] = 32'h10000;     dvals[4] = 32'h7FFF_FFFF;  dvals[5]  = 32'h8000_0000;
            dvals[6] = 32'hFFFF_FFFF; dvals[7] = 32'hFFFF_8000;  dvals[8]  = 32'h0000_8000;
            dvals[9] = 32'hFFFE_0001; dvals[10] = 32'h7FFF_0000;
            svals[0] = 16'h1;    svals[1] = 16'h2;    svals[2] = 16'h7;    svals[3] = 16'h7FFF;
            svals[4] = 16'h8000; svals[5] = 16'hFFFF; svals[6] = 16'hFFF9;
            for (int o = 0; o < 4; o++)
                foreach (dvals[i]) foreach (svals[j]) run_one(2'(o), dvals[i], svals[j]);
            // multiplies by zero
            run_one(2'b00, 32'h1234, 16'h0);
            run_one(2'b01, 32'hFFFF, 16'h0);
        end

        // random: 20,000 per op; divisors nonzero, dividends often scaled to fit
        for (int o = 0; o < 4; o++) begin
            for (int k = 0; k < 20000; k++) begin
                s = 16'($urandom);
                case (k % 4)
                    0: s = 16'($urandom_range(1, 16));
                    1: s = 16'($urandom);
                    default: ;
                endcase
                if (s == 16'd0) s = 16'd3;
                d = $urandom;
                if (k % 3 == 0) d = {16'($urandom_range(0, 3)), 16'($urandom)};     // small dividends
                if (k % 5 == 0) d = -d;
                run_one(2'(o), d, s);
            end
        end

        if (errors != 0) $fatal(1, "[mot_68000_muldiv_tb] %0d of %0d checks failed", errors, checks);
        $display("[mot_68000_muldiv_tb] PASS: MULU/MULS/DIVU/DIVS match the reference in %0d checks (edge cases + 80,000 random), overflow, N/Z, cycle counts", checks);
        $finish;
    end
endmodule : mot_68000_muldiv_tb
`default_nettype wire
