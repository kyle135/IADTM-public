// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_tlb_write_tb.sv
// Module:  mips32_1_tlb_write_tb
// Random programs of TLB writes on the core with TLB_WRITE_PIPE = 0 and 1: both must make the
// same stores in the same order. The entries come from few pages, ASIDs and page sizes, so
// many overlap one in the TLB and take a Machine Check, and many replace one they overlap. The
// CP0 registers are written right before the TLBWI or TLBWR, and writes follow each other.
// Every write is followed by a TLBP, and at times a TLBR or a load or store through the TLB,
// whose results are stored. Interrupts come at random, most of them on a TLB write; the
// instruction then runs again.
// Wired is 15 in every second program, so Random is too: its count depends on the clocks a
// program takes. In the others Random moves in every clock and the stores are not compared.
// In all of them each core's Machine Check is compared with the TLB's contents in the clock in
// which the write commits or not.
//   +SEED=n picks the first program (PROGRAMS of them run)
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_tlb_write_env #(parameter bit PIPE = 1'b0) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         irq_en,
    input  wire [31:0]  rom [0:16383]
);
    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic        irq = 1'b0;
    logic [63:0] stores [$];                    // {address, data} in program order
    int          irqs = 0, checks = 0, on_write = 0, wrong = 0;
    // Entries that the CP0 entry overlaps now, less the one that the write replaces now
    wire [15:0]  others = u_dut.g_mmu.u_immu.w_overlap & ~(16'd1 << u_dut.tlb_index[3:0]);
    always @(negedge clk)
        if (rst_n && u_dut.tlb_we && u_dut.ex_valid && !u_dut.ex_hold && (u_dut.exc_mcheck != (others != 16'd0))) begin
            wrong <= wrong + 1;
            if (wrong == 0) $display("[FAIL] TLB_WRITE_PIPE %0d: Machine Check %b, overlaps %h", PIPE, u_dut.exc_mcheck, others);
        end
    // An interrupt at random, most often with a TLB write in EX; lowered once taken
    always @(posedge clk) begin
        if (!rst_n) irq <= 1'b0;
        else if (u_dut.exception_req) begin
            if (u_dut.exc_int) begin irq <= 1'b0; irqs <= irqs + 1; end
            if (u_dut.exc_int && u_dut.tlb_we && u_dut.ex_valid) on_write <= on_write + 1;
            if (u_dut.exc_code == 5'd24) checks <= checks + 1;
        end
        else if (irq_en && ($urandom_range((u_dut.tlb_we && u_dut.ex_valid) ? 7 : 199) == 0)) irq <= 1'b1;
    end

    // Instruction ROM: 64 KB, at every 64 KB of the address space. Seven lines of eight answer
    // the line port, as an I-cache does, so that a TLB write can follow the MTC0 or the TLB
    // write before it in the next clock.
    logic         line_req, line_cacheable, line_hit = 1'b0;
    logic [31:0]  line_addr;
    logic [127:0] line_data = '0;
    always @(posedge clk) begin
        line_hit <= line_req && line_cacheable && ($urandom_range(7) != 0);
        for (int k = 0; k < 4; k++) line_data[32*k +: 32] <= rom[{line_addr[15:4], 2'(k)}];
    end
    int in_a_row = 0;                           // TLB writes in the clock after a CP0 write left EX
    logic cp0_left = 1'b0;
    always @(posedge clk) begin
        cp0_left <= u_dut.ex_valid && !u_dut.ex_hold && !u_dut.exception_req && ((u_dut.ex_cp0_en && u_dut.ex_cp0_we) || u_dut.tlb_we);
        if (rst_n && cp0_left && u_dut.ex_valid && u_dut.tlb_we) in_a_row <= in_a_row + 1;
    end
    logic        iph = 1'b0;
    logic [31:0] iadr = '0;
    always @(posedge clk) begin iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR; end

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
            if (dph && dwr) begin
                dmem[dadr[7:2]] <= d_HWDATA;
                stores.push_back({dadr, d_HWDATA});
            end
            dph <= d_HSEL && d_HTRANS[1]; dwr <= d_HWRITE; dadr <= d_HADDR;
            dwait <= d_HADDR[2];
        end
        else dwait <= 1'b0;
    end
    // The end mark: 0x600D600D to 0xA000_00FC
    wire ended = dph && dwr && d_HREADY && (dadr == 32'h0000_00FC) && (d_HWDATA == 32'h600D_600D);

    mips32_1 #(.A(32), .D(32), .O(5), .FPU_ENABLE(1'b0), .LINE_PORT(1'b1), .MULTIPLY_PIPE(1'b1), .ADDRESS_PIPE(1'b1), .TLB_WRITE_PIPE(PIPE)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA),
        .i_HRDATA(iph ? rom[iadr[15:2]] : 32'h0), .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(),
        .d_HRDATA((dph && d_HREADY) ? dmem[dadr[7:2]] : 32'hDEAD_BEEF), .d_HREADY(d_HREADY), .d_HRESP(1'b0),
        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(),
        .perf_ext(4'h0), .hw_irq({5'b0, irq}), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(line_req), .o_iline_addr(line_addr), .o_iline_cacheable(line_cacheable), .i_iline_hit(line_hit), .i_iline_data(line_data),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(), .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0),
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());
endmodule

module mips32_1_tlb_write_tb;
    localparam int PROGRAMS = 40;               // programs per run
    localparam int LENGTH   = 400;              // TLB writes in each

    logic         clk = 1'b0, rst_n = 1'b0, irq_en = 1'b0;
    logic [31:0]  rom [0:16383];
    always #5 clk = ~clk;

    mips32_1_tlb_write_env #(.PIPE(1'b0)) u_one (.clk, .rst_n, .irq_en, .rom);
    mips32_1_tlb_write_env #(.PIPE(1'b1)) u_two (.clk, .rst_n, .irq_en, .rom);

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

    task automatic note(input int rt); put(i_type(6'h2B, 16, rt, 16'(4 * $urandom_range(15)))); endtask
    // Two pages of 4 KB in each of eight pairs, some of them next to each other
    function automatic logic [31:0] vpn(); return 32'h0040_0000 | (32'($urandom_range(7)) << 13); endfunction
    function automatic logic [31:0] entrylo();
        return (32'($urandom_range(255)) << 6) | 32'h10 | (32'($urandom_range(3)) << 1) | 32'($urandom_range(5) == 0);
    endfunction

    task automatic one();
        logic [31:0] mask [3] = '{32'h0, 32'h0000_6000, 32'h0001_E000};
        bit g = ($urandom_range(5) == 0);
        if ($urandom_range(3) == 0) begin li(8, mask[$urandom_range(2)]); put(cp0(1'b1, 8, 5, 0)); end
        li(9,  (entrylo() & ~32'h1) | 32'(g)); li(10, (entrylo() & ~32'h1) | 32'(g));
        li(11, vpn() | 32'($urandom_range(2))); put(i_type(6'h09, 0, 12, 16'($urandom_range(15))));
        case ($urandom_range(3))                                // any of the registers last
            0: begin put(cp0(1'b1, 9, 2, 0)); put(cp0(1'b1, 10, 3, 0)); put(cp0(1'b1, 12, 0, 0)); put(cp0(1'b1, 11, 10, 0)); end
            1: begin put(cp0(1'b1, 11, 10, 0)); put(cp0(1'b1, 9, 2, 0)); put(cp0(1'b1, 10, 3, 0)); put(cp0(1'b1, 12, 0, 0)); end
            2: begin put(cp0(1'b1, 12, 0, 0)); put(cp0(1'b1, 11, 10, 0)); put(cp0(1'b1, 10, 3, 0)); put(cp0(1'b1, 9, 2, 0)); end
            3: put(cp0(1'b1, 12, 0, 0));                        // the entry before, at another index
        endcase
        put($urandom_range(3) ? 32'h4200_0002 : 32'h4200_0006); // TLBWI, TLBWR
        if ($urandom_range(3) == 0) begin                       // and at once at another index
            put(32'h4200_0006);
        end
        put(32'h4200_0008);                                     // TLBP
        put(32'h0); put(cp0(1'b0, 13, 0, 0)); note(13);
        if ($urandom_range(2) == 0) begin                       // TLBR
            put(cp0(1'b1, 12, 0, 0)); put(32'h0); put(32'h4200_0001); put(32'h0); put(32'h0);
            put(cp0(1'b0, 13, 10, 0)); note(13); put(cp0(1'b0, 13, 2, 0)); note(13);
        end
        if ($urandom_range(1)) begin                            // through the TLB
            li(14, vpn() | (32'($urandom_range(1)) << 12) | 32'(4 * $urandom_range(15)));
            put(i_type($urandom_range(1) ? 6'h23 : 6'h2B, 14, 13, 16'd0)); note(13);
        end
    endtask

    task automatic handler(input int at);       // Notes Cause and EPC and skips the instruction, unless interrupted
        pc = at;
        put(cp0(1'b0, 27, 13, 0)); put(i_type(6'h0C, 27, 27, 16'h007C));   // ExcCode
        put(i_type(6'h04, 27, 0, 16'd7)); put(cp0(1'b0, 26, 14, 0));
        put(i_type(6'h2B, 16, 27, 16'd68)); put(i_type(6'h2B, 16, 26, 16'd72));
        put(i_type(6'h09, 26, 26, 16'd4));
        put(cp0(1'b1, 26, 14, 0)); put(32'h0); put(32'h0); put(32'h0);
        put(32'h4200_0018);                     // ERET
    endtask

    task automatic build(input bit pinned);
        logic [31:0] ebase = 32'h8000_F000;
        for (int i = 0; i < 16384; i++) rom[i] = 32'h0;
        handler(int'(ebase[15:2]));                             // TLB refill
        handler(int'(ebase[15:2]) + 'h60);                      // general
        pc = 0;
        li(8, 32'h9FC0_0010); put(32'h0100_0008); put(32'h0);  // JR to kseg0, which is cacheable
        put(32'h0);
        li(16, 32'hA000_0000);                                  // data memory, kseg1
        li(26, ebase); put(cp0(1'b1, 26, 15, 1));
        put(i_type(6'h09, 0, 26, pinned ? 16'd15 : 16'd0)); put(cp0(1'b1, 26, 6, 0));   // Wired
        put(cp0(1'b1, 0, 13, 0)); put(cp0(1'b1, 0, 5, 0));
        for (int i = 8; i < 16; i++) li(i, 32'h0);
        li(26, 32'h0000_0401); put(cp0(1'b1, 26, 12, 0));       // Status: BEV = 0, IM2, IE
        put(32'h0); put(32'h0); put(32'h0);
        for (int i = 0; i < LENGTH; i++) one();
        li(8, 32'h600D_600D); put(i_type(6'h2B, 16, 8, 16'd252));
        put(32'h1000_FFFF); put(32'h0);
        assert (pc < 'h3C00) else $fatal(1, "the program runs into the handlers");
    endtask

    int  errors = 0, seed = 1, total = 0;
    bit  end_one, end_two;
    initial begin
        void'($value$plusargs("SEED=%d", seed));
        process::self().srandom(seed);
        for (int p = 0; (p < PROGRAMS) && (errors == 0); p++) begin
            build(!p[0]);
            rst_n = 1'b0; irq_en = 1'b0; end_one = 1'b0; end_two = 1'b0;
            repeat (5) @(negedge clk);
            u_one.stores.delete(); u_two.stores.delete();
            rst_n = 1'b1;
            for (int i = 0; !(end_one && end_two) && (errors == 0); i++) begin
                @(negedge clk);
                irq_en = (i > 200);
                end_one |= u_one.ended; end_two |= u_two.ended;
                if (i == 200_000) begin errors++; $display("[FAIL] program %0d does not end", p); end
            end
            repeat (3) @(negedge clk);
            errors += u_one.wrong + u_two.wrong;
            if (p[0]) continue;                                 // Random moved
            total += u_one.stores.size();
            if (u_one.stores.size() != u_two.stores.size()) begin
                errors++; $display("[FAIL] program %0d: %0d and %0d stores", p, u_one.stores.size(), u_two.stores.size());
            end
            foreach (u_one.stores[i]) if ((i < u_two.stores.size()) && (u_one.stores[i] != u_two.stores[i])) begin
                errors++;
                $display("[FAIL] program %0d: store %0d is %h to %h, and %h to %h", p, i, u_one.stores[i][31:0],
                         u_one.stores[i][63:32], u_two.stores[i][31:0], u_two.stores[i][63:32]);
                break;                                          // the rest follow from it
            end
        end
        $display("%0d stores alike; Machine Checks %0d and %0d; interrupts %0d and %0d, on a TLB write %0d and %0d; writes right after another CP0 write %0d and %0d", total,
                 u_one.checks, u_two.checks, u_one.irqs, u_two.irqs, u_one.on_write, u_two.on_write, u_one.in_a_row, u_two.in_a_row);
        if ((errors == 0) && ((u_two.checks < 100) || (u_two.on_write < 100) || (u_two.in_a_row < 100))) begin
            errors++; $display("[FAIL] too few Machine Checks, interrupts on a TLB write or writes in a row");
        end
        if (errors == 0) $display("SIMULATION PASS");
        else $fatal(1, "SIMULATION FAIL");
        $finish;
    end
endmodule
`default_nettype wire
