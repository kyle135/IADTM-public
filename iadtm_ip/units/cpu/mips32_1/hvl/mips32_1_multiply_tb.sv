// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_multiply_tb.sv
// Module:  mips32_1_multiply_tb
// Random programs of multiplies, divides and moves, run on the core built with
// MULTIPLY_PIPE = 0 and 1 and checked against a model in the bench. Each program is
// straight-line code from an AHB-Lite ROM at 0xBFC0_0000: MULT, MULTU, MUL, MADD, MADDU,
// MSUB, MSUBU, DIV, DIVU, MFHI, MFLO, MTHI, MTLO, ADDU, XOR, LW, SW and BEQ with a delay slot,
// on eight registers, so most instructions read what the one or two before them wrote.
// The model works the program out as it is written, and every store is compared (address,
// data and order), as are the registers, Hi and Lo at the end.
// Interrupts come at random. The handler counts them and returns, so an instruction one
// lands on runs again, and a multiply must not have written anything the first time.
//   +SEED=n picks the first program (PROGRAMS of them run)
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_multiply_env #(parameter bit PIPE = 1'b0) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         irq_en,
    input  wire [31:0]  rom [0:4095]
);
    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic        irq = 1'b0;

    // Instruction ROM, no wait states
    logic        iph = 1'b0;
    logic [31:0] iadr = '0;
    always @(posedge clk) begin iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR; end

    // Data memory: 64 words, one wait state on every other access
    logic        dph = 1'b0, dwr = 1'b0, dwait = 1'b0;
    logic [31:0] dadr = '0;
    logic [31:0] dmem [0:63];
    wire         d_HREADY = !(dph && dwait);
    logic [63:0] stores [$];                    // {address, data} in program order
    always @(posedge clk) begin
        if (!rst_n) begin
            dph <= 1'b0; dwait <= 1'b0;
            for (int i = 0; i < 64; i++) dmem[i] <= 32'(i) * 32'h9E37_79B9;
        end
        else if (d_HREADY) begin
            if (dph && dwr) begin
                dmem[dadr[7:2]] <= d_HWDATA;
                stores.push_back({dadr, d_HWDATA});
            end
            dph <= d_HSEL && d_HTRANS[1]; dwr <= d_HWRITE; dadr <= d_HADDR;
            dwait <= d_HADDR[2];
        end
        else dwait <= 1'b0;
    end

    // Raised at random, most often with a multiply in EX; lowered once taken
    int unsigned cycles = 0, irqs = 0, on_mul = 0, mul_cycles = 0;
    wire mul_in_ex = u_dut.ex_valid && ((u_dut.ex_instruction[31:26] == 6'h1C)
                     || ((u_dut.ex_instruction[31:26] == 6'h00) && (u_dut.ex_instruction[5:1] == 5'h0C)));
    always @(posedge clk) begin
        if (!rst_n) irq <= 1'b0;
        else begin
            if (u_dut.exception_req) begin
                irq <= 1'b0; irqs <= irqs + 1;
                if (mul_in_ex) on_mul <= on_mul + 1;
            end
            else if (irq_en && ($urandom_range(79) == 0)) irq <= 1'b1;
            if (irq_en) cycles <= cycles + 1;
            if (mul_in_ex) mul_cycles <= mul_cycles + 1;
        end
    end

    mips32_1 #(.A(32), .D(32), .O(5), .FPU_ENABLE(1'b0), .MULTIPLY_PIPE(PIPE)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA),
        .i_HRDATA(iph ? rom[iadr[13:2]] : 32'h0), .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(),
        .d_HRDATA((dph && d_HREADY) ? dmem[dadr[7:2]] : 32'hDEAD_BEEF), .d_HREADY(d_HREADY), .d_HRESP(1'b0),
        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(),
        .perf_ext(4'h0), .hw_irq({5'b0, irq}), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(), .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());
endmodule

module mips32_1_multiply_tb;
    localparam int PROGRAMS = 40;               // programs per run
    localparam int LENGTH   = 1500;             // random instructions in each

    logic clk = 1'b0, rst_n = 1'b0, irq_en = 1'b0;
    always #5 clk = ~clk;

    logic [31:0] rom [0:4095];
    mips32_1_multiply_env #(.PIPE(1'b0)) u_one   (.clk, .rst_n, .irq_en, .rom);
    mips32_1_multiply_env #(.PIPE(1'b1)) u_three (.clk, .rst_n, .irq_en, .rom);

    //-------------------------------------------------------------------------
    // The model: registers $8-$15 (index 0-7), Hi, Lo and the data memory
    //-------------------------------------------------------------------------
    logic [31:0] g [0:7];
    logic [31:0] hi, lo, mem [0:63];
    logic [63:0] want [$];
    int          pc;                            // next ROM word
    int          errors = 0, kinds [0:16];

    function automatic logic [31:0] r_type(input logic [5:0] op, input int rs, rt, rd, input logic [5:0] fn);
        return {op, 5'(rs), 5'(rt), 5'(rd), 5'd0, fn};
    endfunction
    function automatic logic [31:0] i_type(input logic [5:0] op, input int rs, rt, input logic [15:0] im);
        return {op, 5'(rs), 5'(rt), im};
    endfunction
    task automatic put(input logic [31:0] w); rom[pc] = w; pc++; endtask
    task automatic li(input int rt, input logic [31:0] v);
        put(i_type(6'h0F, 0, rt, v[31:16])); put(i_type(6'h0D, rt, rt, v[15:0]));
    endtask
    function automatic logic [31:0] operand();  // the values where signs and carries go wrong
        case ($urandom_range(9))
            0: return 32'h0000_0000;
            1: return 32'hFFFF_FFFF;
            2: return 32'h8000_0000;
            3: return 32'h7FFF_FFFF;
            4: return 32'h0000_FFFF;
            5: return 32'hFFFF_0000;
            6: return 32'h0001_0000;
            default: return $urandom();
        endcase
    endfunction

    // One random instruction, written to the ROM and worked out in the model
    task automatic one(input bit slot);
        int k = $urandom_range(slot ? 14 : 16);
        int s = $urandom_range(7), t = $urandom_range(7), d = $urandom_range(7);
        int m = $urandom_range(63);
        logic signed [63:0] ps = 64'(signed'(g[s])) * 64'(signed'(g[t]));
        logic        [63:0] pu = 64'(g[s]) * 64'(g[t]);
        if ((k inside {7, 8}) && ((g[t] == 0) || ($urandom_range(2) != 0))) k = 0;   // divides are long
        if ((k == 7) && (g[t] == 32'hFFFF_FFFF)) k = 1;                             // and may overflow
        kinds[k]++;
        case (k)
            0:  begin put(r_type(6'h1C, s+8, t+8, 0, 6'h00)); {hi, lo} = {hi, lo} + ps; end      // MADD
            1:  begin put(r_type(6'h1C, s+8, t+8, 0, 6'h01)); {hi, lo} = {hi, lo} + pu; end      // MADDU
            2:  begin put(r_type(6'h1C, s+8, t+8, 0, 6'h04)); {hi, lo} = {hi, lo} - ps; end      // MSUB
            3:  begin put(r_type(6'h1C, s+8, t+8, 0, 6'h05)); {hi, lo} = {hi, lo} - pu; end      // MSUBU
            4:  begin put(r_type(6'h00, s+8, t+8, 0, 6'h18)); {hi, lo} = ps; end                 // MULT
            5:  begin put(r_type(6'h00, s+8, t+8, 0, 6'h19)); {hi, lo} = pu; end                 // MULTU
            6:  begin put(r_type(6'h1C, s+8, t+8, d+8, 6'h02)); g[d] = ps[31:0]; end             // MUL
            7:  begin put(r_type(6'h00, s+8, t+8, 0, 6'h1A));                                    // DIV
                      lo = signed'(g[s]) / signed'(g[t]); hi = signed'(g[s]) % signed'(g[t]); end
            8:  begin put(r_type(6'h00, s+8, t+8, 0, 6'h1B)); lo = g[s] / g[t]; hi = g[s] % g[t]; end // DIVU
            9:  begin put(r_type(6'h00, 0, 0, d+8, 6'h10)); g[d] = hi; end                       // MFHI
            10: begin put(r_type(6'h00, 0, 0, d+8, 6'h12)); g[d] = lo; end                       // MFLO
            11: if ($urandom_range(1)) begin put(r_type(6'h00, s+8, 0, 0, 6'h11)); hi = g[s]; end // MTHI
                else                   begin put(r_type(6'h00, s+8, 0, 0, 6'h13)); lo = g[s]; end // MTLO
            12: begin put(r_type(6'h00, s+8, t+8, d+8, 6'h21)); g[d] = g[s] + g[t]; end          // ADDU
            13: begin put(i_type(6'h23, 16, d+8, 16'(m*4))); g[d] = mem[m]; end                  // LW
            14: begin put(i_type(6'h2B, 16, t+8, 16'(m*4))); mem[m] = g[t];                      // SW
                      want.push_back({32'(m*4), g[t]}); end
            15: begin put(i_type(6'h0E, s+8, d+8, 16'(m))); g[d] = g[s] ^ 32'(m); end            // XORI
            16: begin                                    // BEQ over one word, which must not run
                      bit taken = (g[s] == g[t]);
                      put(i_type(6'h04, s+8, t+8, 16'd2));
                      one(1'b1);
                      if (taken) put(r_type(6'h1C, s+8, t+8, d+8, 6'h02));   // a MUL on the wrong path
                      else       one(1'b1);
                end
        endcase
    endtask

    int done_pc;
    task automatic build();
        pc = 0;
        for (int i = 0; i < 4096; i++) rom[i] = 32'h0;
        want.delete();
        for (int i = 0; i < 64; i++) mem[i] = 32'(i) * 32'h9E37_79B9;
        li(16, 32'hA000_0000);                                  // data memory, kseg1
        li(26, 32'h0040_0400); put({6'h10, 5'h04, 5'd26, 5'd12, 11'd0});   // Status: BEV, IM2, ERL = EXL = 0
        put(32'h0); put(32'h0);
        for (int i = 0; i < 8; i++) begin g[i] = operand(); li(i+8, g[i]); end
        put(r_type(6'h00, 8, 0, 0, 6'h11)); hi = g[0];
        put(r_type(6'h00, 9, 0, 0, 6'h13)); lo = g[1];
        li(26, 32'h0040_0401); put({6'h10, 5'h04, 5'd26, 5'd12, 11'd0});   // ... and IE
        // The vector at 0x380 is in the way of the program: it jumps over the handler
        while (pc < 32'hD0) one(1'b0);
        while (pc < 32'hDE) put(32'h0);
        put({6'h02, 26'h3F0_00E8}); put(32'h0);                 // J 0xBFC0_03A0
        pc = 32'hE0;                                            // 0xBFC0_0380, the general vector
        put(i_type(6'h09, 27, 27, 16'd1));                      // k1 counts the interrupts
        put(32'h0); put(32'h0); put(32'h4200_0018);             // ERET
        pc = 32'hE8;
        for (int i = 0; i < LENGTH; i++) begin
            if ($urandom_range(15) == 0) begin                  // a fresh operand
                int r = $urandom_range(7);
                g[r] = operand(); li(r+8, g[r]);
            end
            one(1'b0);
        end
        for (int i = 0; i < 8; i++) begin                       // every register to memory
            put(i_type(6'h2B, 16, i+8, 16'(i*4))); mem[i] = g[i]; want.push_back({32'(i*4), g[i]});
        end
        put(r_type(6'h00, 0, 0, 8, 6'h10)); put(i_type(6'h2B, 16, 8, 16'd32)); want.push_back({32'd32, hi});
        put(r_type(6'h00, 0, 0, 8, 6'h12)); put(i_type(6'h2B, 16, 8, 16'd36)); want.push_back({32'd36, lo});
        put(i_type(6'h2B, 16, 0, 16'd252)); want.push_back({32'd252, 32'd0});   // the end mark
        put(32'h1000_FFFF); put(32'h0);
    endtask

    task automatic compare(input string name, ref logic [63:0] got [$]);
        if (got.size() != want.size()) begin
            errors++; $display("[FAIL] %s: %0d stores, %0d expected", name, got.size(), want.size());
        end
        foreach (want[i]) if ((i < got.size()) && (got[i] != want[i])) begin
            errors++;
            $display("[FAIL] %s: store %0d is %h to %h, expected %h to %h", name, i,
                     got[i][31:0], got[i][63:32], want[i][31:0], want[i][63:32]);
            break;                                              // the rest follow from it
        end
    endtask

    int seed = 1, total = 0;
    logic [31:0] sum = '0;                      // of the programs, to tell seeds apart
    initial begin
        void'($value$plusargs("SEED=%d", seed));
        process::self().srandom(seed);
        for (int p = 0; p < PROGRAMS; p++) begin
            build();
            foreach (rom[i]) sum = {sum[30:0], sum[31]} ^ rom[i];
            rst_n = 1'b0; irq_en = 1'b0;
            u_one.stores.delete(); u_three.stores.delete();
            repeat (5) @(negedge clk);
            rst_n = 1'b1;
            irq_en = (p % 4) != 0;                              // every fourth program without
            fork
                wait ((u_one.stores.size() >= want.size()) && (u_three.stores.size() >= want.size()));
                repeat (60000) @(posedge clk);
            join_any
            disable fork;
            repeat (20) @(negedge clk);
            compare($sformatf("program %0d, MULTIPLY_PIPE = 0", p), u_one.stores);
            compare($sformatf("program %0d, MULTIPLY_PIPE = 1", p), u_three.stores);
            total += want.size();
        end
        for (int k = 0; k <= 16; k++) if (kinds[k] == 0) begin
            errors++; $display("[FAIL] instruction kind %0d never ran", k);
        end
        if ((u_one.on_mul == 0) || (u_three.on_mul == 0)) begin
            errors++; $display("[FAIL] no interrupt landed on a multiply");
        end
        $display("Programs %h: %0d stores checked on each core; interrupts %0d and %0d, on a multiply %0d and %0d",
                 sum, total, u_one.irqs, u_three.irqs, u_one.on_mul, u_three.on_mul);
        if (errors == 0) $display("[TEST] SIMULATION PASS");
        else $fatal(1, "mips32_1_multiply_tb: %0d errors", errors);
        $finish;
    end
endmodule
`default_nettype wire
