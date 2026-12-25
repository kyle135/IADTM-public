// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_fast_add_tb.sv
// Module:  mips32_1_fast_add_tb
// Random programs run on the core with FAST_ADD = 0 and 1 side by side: both must drive the
// same buses in every clock. The programs use what alu_fast_add adds for: ADD, SUB, ADDIU
// and the SLT family; CLZ and CLO; divisions; loads and stores from any base, with TLB and alignment faults; forward
// and backward branches; every trap; vectors at a random EBase; and both performance
// counters, read back into stores. The line port answers as an I-cache does, so the fetch unit
// looks the next line up.
// A run in which one of those exceptions never came fails.
//   +SEED=n picks the first program (PROGRAMS of them run)
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_fast_add_env #(parameter bit FAST = 1'b0) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         irq,
    input  wire [3:0]   perf_ext,
    input  wire [31:0]  rom [0:16383],
    output wire [183:0] buses                   // All three ports, every clock
);
    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    assign buses = {line_req, line_cacheable, line_req ? line_addr : 32'h0,
                    i_HSEL, i_HWRITE, i_HTRANS, i_HSIZE, i_HPROT, i_HADDR, i_HWDATA,
                    d_HSEL, d_HWRITE, d_HTRANS, d_HSIZE, d_HPROT, d_HADDR, d_HWDATA};

    // Instruction ROM: 64 KB, at every 64 KB of the address space
    logic        iph = 1'b0;
    logic [31:0] iadr = '0;
    always @(posedge clk) begin iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR; end

    // Seven lines of eight answer the line port in the next clock
    logic         line_req, line_cacheable, line_hit = 1'b0;
    logic [31:0]  line_addr;
    logic [127:0] line_data = '0;
    always @(posedge clk) begin
        line_hit <= line_req && line_cacheable && (line_addr[6:4] != 3'd5);
        for (int k = 0; k < 4; k++) line_data[32*k +: 32] <= rom[{line_addr[15:4], 2'(k)}];
    end

    // Data memory: 64 words, at every 256 bytes, one wait state on every other access
    logic        dph = 1'b0, dwr = 1'b0, dwait = 1'b0;
    logic [31:0] dadr = '0;
    logic [31:0] dmem [0:63];
    wire         d_HREADY = !(dph && dwait);
    always @(posedge clk) begin
        if (!rst_n) begin
            dph <= 1'b0; dwait <= 1'b0;
            for (int i = 0; i < 64; i++) dmem[i] <= 32'(i) * 32'h9E37_79B9;
        end
        else if (d_HREADY) begin
            if (dph && dwr) dmem[dadr[7:2]] <= d_HWDATA;
            dph <= d_HSEL && d_HTRANS[1]; dwr <= d_HWRITE; dadr <= d_HADDR;
            dwait <= d_HADDR[2];
        end
        else dwait <= 1'b0;
    end
    // The end mark: 0x600D600D to 0xA000_00FC
    wire ended = dph && dwr && d_HREADY && (dadr == 32'h0000_00FC) && (d_HWDATA == 32'h600D_600D);

    mips32_1 #(.A(32), .D(32), .O(5), .FPU_ENABLE(1'b0), .LINE_PORT(1'b1), .MULTIPLY_PIPE(1'b1), .ADDRESS_PIPE(1'b1), .FAST_ADD(FAST)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA),
        .i_HRDATA(iph ? rom[iadr[15:2]] : 32'h0), .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(),
        .d_HRDATA((dph && d_HREADY) ? dmem[dadr[7:2]] : 32'hDEAD_BEEF), .d_HREADY(d_HREADY), .d_HRESP(1'b0),
        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(),
        .perf_ext(perf_ext), .hw_irq({5'b0, irq}), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(line_req), .o_iline_addr(line_addr), .o_iline_cacheable(line_cacheable), .i_iline_hit(line_hit), .i_iline_data(line_data),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());
endmodule

module mips32_1_fast_add_tb;
    localparam int PROGRAMS = 40;               // programs per run
    localparam int LENGTH   = 3000;             // random instructions in each

    logic         clk = 1'b0, rst_n = 1'b0, irq = 1'b0;
    logic [3:0]   perf_ext = '0;
    logic [31:0]  rom [0:16383];
    wire  [183:0] ripple, fast;
    always #5 clk = ~clk;

    mips32_1_fast_add_env #(.FAST(1'b0)) u_ripple (.clk, .rst_n, .irq, .perf_ext, .rom, .buses(ripple));
    mips32_1_fast_add_env #(.FAST(1'b1)) u_fast   (.clk, .rst_n, .irq, .perf_ext, .rom, .buses(fast));

    int errors = 0, codes [0:31];
    longint cycles = 0;
    always @(posedge clk) if (rst_n) begin
        cycles <= cycles + 1;
        irq      <= u_ripple.u_dut.exception_req ? 1'b0 : irq || ($urandom_range(199) == 0);
        perf_ext <= 4'($urandom());
        if (u_ripple.u_dut.exception_req) codes[u_ripple.u_dut.exc_code]++;
        if ((ripple !== fast) && (errors == 0)) begin
            errors++;
            $display("[FAIL] clock %0d: d_HADDR %h and %h, d_HWDATA %h and %h, i_HADDR %h and %h", cycles,
                     u_ripple.d_HADDR, u_fast.d_HADDR, u_ripple.d_HWDATA, u_fast.d_HWDATA,
                     u_ripple.i_HADDR, u_fast.i_HADDR);
        end
    end

    int pc;                                     // next ROM word
    function automatic logic [31:0] r_type(input logic [5:0] op, input int rs, rt, rd, input logic [5:0] fn);
        return {op, 5'(rs), 5'(rt), 5'(rd), 5'd0, fn};
    endfunction
    function automatic logic [31:0] i_type(input logic [5:0] op, input int rs, rt, input logic [15:0] im);
        return {op, 5'(rs), 5'(rt), im};
    endfunction
    function automatic logic [31:0] cp0(input bit write, input int rt, rd, sel);
        return {6'h10, write ? 5'h04 : 5'h00, 5'(rt), 5'(rd), 8'd0, 3'(sel)};
    endfunction
    task automatic put(input logic [31:0] w); rom[pc] = w; pc++; endtask
    task automatic li(input int rt, input logic [31:0] v);
        put(i_type(6'h0F, 0, rt, v[31:16])); put(i_type(6'h0D, rt, rt, v[15:0]));
    endtask
    function automatic logic [31:0] operand();  // the values where signs and carries go wrong
        case ($urandom_range(11))
            0: return 32'h0000_0000;
            1: return 32'hFFFF_FFFF;
            2: return 32'h8000_0000;
            3: return 32'h7FFF_FFFF;
            4: return 32'h0000_FFFF;
            5, 6, 7: return 32'hA000_0000 | 32'($urandom_range(255) & ~3);  // data addresses
            8: return 32'h9FFF_FF00;
            default: return $urandom();
        endcase
    endfunction
    function automatic logic [15:0] immediate();
        return $urandom_range(1) ? 16'($urandom()) : 16'(4 * $urandom_range(16)) - 16'd32;
    endfunction

    task automatic one();
        int s = $urandom_range(7) + 8, t = $urandom_range(7) + 8, d = $urandom_range(7) + 8;
        case ($urandom_range(21))
            0:       put(r_type(6'h00, s, t, d, 6'h20));                                  // ADD
            1:       put(r_type(6'h00, s, t, d, 6'h21));                                  // ADDU
            2:       put(r_type(6'h00, s, t, d, 6'h22));                                  // SUB
            3, 4:    put(r_type(6'h00, s, t, d, 6'h23));                                  // SUBU
            5:       put(r_type(6'h00, s, t, d, 6'h2A));                                  // SLT
            6:       put(r_type(6'h00, s, t, d, 6'h2B));                                  // SLTU
            7:       put(i_type($urandom_range(1) ? 6'h0A : 6'h0B, s, d, immediate()));   // SLTI, SLTIU
            8:       put(i_type($urandom_range(1) ? 6'h08 : 6'h09, s, d, immediate()));   // ADDI, ADDIU
            9:       begin                                                                // TGE to TNE
                         logic [5:0] fn [6] = '{6'h30, 6'h31, 6'h32, 6'h33, 6'h34, 6'h36};
                         put(r_type(6'h00, s, t, 0, fn[$urandom_range(5)]));
                     end
            10:      begin                                                                // TGEI to TNEI
                         int rt [6] = '{8, 9, 10, 11, 12, 14};
                         put(i_type(6'h01, s, rt[$urandom_range(5)], immediate()));
                     end
            11, 12:  put(i_type(6'h23, s, d, immediate()));                               // LW
            13, 14:  put(i_type(6'h2B, s, t, immediate()));                               // SW
            15:      begin                                                                // LB, SB
                         put(i_type($urandom_range(1) ? 6'h20 : 6'h28, s, d, immediate()));
                     end
            16:      begin                                                                // a counter, stored
                         put(cp0(1'b0, d, 25, $urandom_range(1) ? 1 : 3));
                         put(i_type(6'h2B, 16, d, 16'd64));
                     end
            17, 18:  begin                                                                // a branch over n words
                         int n = $urandom_range(40);
                         put(i_type($urandom_range(1) ? 6'h04 : 6'h05, s, t, 16'(n + 1)));
                         put(r_type(6'h00, s, t, d, 6'h23));
                         for (int i = 0; i < n; i++) put(i_type(6'h0E, d, d, 16'(i)));
                     end
            19:      begin                                                                // DIV, DIVU
                         put(r_type(6'h00, s, t, 0, $urandom_range(1) ? 6'h1A : 6'h1B));
                         put(r_type(6'h00, 0, 0, d, 6'h12)); put(i_type(6'h2B, 16, d, 16'd80));
                         put(r_type(6'h00, 0, 0, d, 6'h10)); put(i_type(6'h2B, 16, d, 16'd84));
                     end
            20:      begin                                                                // CLZ, CLO of 0 to 32
                         put({6'h00, 5'd0, 5'(s), 5'(d), 5'($urandom()), $urandom_range(1) ? 6'h02 : 6'h03});  // SRL, SRA
                         put(r_type(6'h1C, d, t, t, $urandom_range(1) ? 6'h20 : 6'h21));
                         put(i_type(6'h2B, 16, t, 16'd88));
                     end
            default: begin                                                                // out and back
                         int n = $urandom_range(20);
                         put(i_type(6'h04, 0, 0, 16'(n + 3))); put(32'h0);
                         put(i_type(6'h04, 0, 0, 16'(n + 3))); put(32'h0);               // 2: on, past the branch
                         for (int i = 0; i < n; i++) put(i_type(6'h0E, d, d, 16'(i)));
                         put(i_type(6'h04, 0, 0, -16'(n + 3))); put(32'h0);              // back to 2
                     end
        endcase
    endtask

    task automatic handler(input int at);       // Notes EPC and Cause, skips the instruction unless interrupted
        pc = at;
        put(cp0(1'b0, 26, 14, 0)); put(i_type(6'h2B, 16, 26, 16'd68));
        put(cp0(1'b0, 27, 13, 0)); put(i_type(6'h2B, 16, 27, 16'd72));
        put(i_type(6'h0C, 27, 27, 16'h007C));   // ExcCode
        put(i_type(6'h04, 27, 0, 16'd2)); put(32'h0);
        put(i_type(6'h09, 26, 26, 16'd4));
        put(cp0(1'b1, 26, 14, 0)); put(32'h0); put(32'h0); put(32'h0);
        put(32'h4200_0018);                     // ERET
    endtask

    task automatic build();
        logic [31:0] ebase = 32'h8000_8000 | (32'($urandom()) & 32'h1FFF_7000);
        for (int i = 0; i < 16384; i++) rom[i] = 32'h0;
        handler(int'(ebase[15:2]));                             // TLB refill
        handler(int'(ebase[15:2]) + 'h60);                      // general
        handler(int'(ebase[15:2]) + 'h80);                      // interrupt, Cause.IV = 1
        pc = 0;
        if ($urandom_range(3)) begin li(8, 32'h9FC0_0010); put(32'h0100_0008); put(32'h0); end  // to kseg0, cacheable
        else repeat (4) put(32'h0);
        li(16, 32'hA000_0000);                                  // data memory, kseg1
        li(26, ebase);         put(cp0(1'b1, 26, 15, 1));
        li(26, 32'h0080_0000); put(cp0(1'b1, 26, 13, 0));
        li(26, $urandom_range(1) ? 32'hFFFF_FF00 : $urandom()); put(cp0(1'b1, 26, 25, 1));
        li(26, $urandom());    put(cp0(1'b1, 26, 25, 3));
        li(26, 32'h0000_000F | (32'($urandom_range(7)) << 5)); put(cp0(1'b1, 26, 25, 0));
        li(26, 32'h0000_000F | (32'($urandom_range(7)) << 5)); put(cp0(1'b1, 26, 25, 2));
        for (int i = 0; i < 8; i++) li(i + 8, operand());
        li(26, 32'h0000_0401); put(cp0(1'b1, 26, 12, 0));       // Status: BEV = 0, IM2, IE
        put(32'h0); put(32'h0); put(32'h0);
        for (int i = 0; (i < LENGTH) && (pc < 'h1E00); i++) begin
            if ($urandom_range(5) == 0) li($urandom_range(7) + 8, operand());
            one();
        end
        for (int i = 0; i < 8; i++) put(i_type(6'h2B, 16, i + 8, 16'(i * 4)));
        li(8, 32'h600D_600D); put(i_type(6'h2B, 16, 8, 16'd252));
        put(32'h1000_FFFF); put(32'h0);
        assert (pc < 'h2000) else $fatal(1, "the program runs into the handlers");
    endtask

    int seed = 1;
    initial begin
        void'($value$plusargs("SEED=%d", seed));
        process::self().srandom(seed);
        for (int p = 0; (p < PROGRAMS) && (errors == 0); p++) begin
            build();
            rst_n = 1'b0; repeat (5) @(negedge clk); rst_n = 1'b1;
            for (int i = 0; !u_ripple.ended && (errors == 0); i++) begin
                @(negedge clk);
                if (i == 400_000) begin errors++; $display("[FAIL] program %0d does not end", p); end
            end
        end
        $display("%0d clocks alike; exceptions Int %0d, TLBL %0d, TLBS %0d, AdEL %0d, AdES %0d, Ov %0d, Tr %0d",
                 cycles, codes[0], codes[2], codes[3], codes[4], codes[5], codes[12], codes[13]);
        foreach (codes[i]) if ((i inside {0, 2, 3, 4, 5, 12, 13}) && (codes[i] == 0) && (errors == 0)) begin
            errors++; $display("[FAIL] no exception with code %0d", i);
        end
        if (errors == 0) $display("SIMULATION PASS");
        else $fatal(1, "SIMULATION FAIL");
        $finish;
    end
endmodule
`default_nettype wire
