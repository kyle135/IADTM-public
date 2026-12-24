// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_tlb_tb.sv
// Module:  mips32_1_tlb_tb
// Directed check of the MIPS 4KEc-format TLB (FEAT-051 step 3) on the whole core.
// One program runs from an AHB-Lite ROM at 0xBFC0_0000 (kseg1). Data reads return
// their own physical address unless the word was written, so a load through the TLB
// shows the translation in its result. Every exception handler logs Cause, EPC,
// BadVAddr, EntryHi, Context, Status and its vector to RAM, steps EPC past the
// faulting instruction and returns.
//   T1  Config1.MMUSize-1 = TLB_N - 1
//   T2  write masks: Index, EntryHi, EntryLo0, EntryLo1, PageMask, Context
//   T3  Wired and Random: Wired = TLB_N - 2 keeps Random in the last two entries; MTC0 Random is ignored
//   T4  a dual entry (4 KB pages): the even page cacheable and writable, the odd page
//       uncached and clean. Loads from both pages, a store to the even page, and a
//       store to the odd page that takes TLB Modified (EntryHi.VPN2, Context.BadVPN2)
//   T5  8-bit ASID: another ASID misses (TLB Refill, refill vector)
//   T6  G: a global entry hits under any ASID; its invalid odd page takes TLBL at the
//       general vector
//   T7  PageMask 16 KB: the even/odd select is vaddr[14], the offset vaddr[13:0]
//   T8  TLBR returns EntryHi (VPN2, ASID), EntryLo0/1 (G from the entry) and PageMask
//   T9  TLBP: a hit inside a 16 KB pair, and a miss (Index.P)
//   T10 Machine Check: a TLBWI that duplicates another entry, and one that overlaps a
//       16 KB entry, take ExcCode 24 with Status.TS and leave the TLB unwritten;
//       rewriting the same entry and a different non-global ASID are allowed
//   T11 TLBWR with Wired = TLB_N - 2 writes one of the last two entries
//   T12 kseg2 is mapped; instruction fetch through the TLB (JALR to a kuseg alias of
//       the ROM)
//   T13 a data address error outranks the data TLB exceptions (MIPS32 PRA table 6.1):
//       a misaligned LW, SW, LL and SC to an unmapped page, LH to an invalid page and
//       SW to a clean page take AdEL/AdES at the general vector, not TLB Refill, TLBL
//       or Mod
//   T14 an interrupt taken on a fetch that missed the TLB uses the interrupt's vector,
//       not the refill vector: a JALR to an unmapped page with Status.IE set in its
//       delay slot and Int(0) held high. Each exception logged must have the vector
//       of its own ExcCode
//   T15 Config3.SP and PageGrain; the fields of 1 KB pages appear with ESP set and clear with it
//   With SMALL_PAGES = 1 only:
//   T16 1 KB pages: the even/odd select is vaddr[10], the offset vaddr[9:0], C per page
//   T17 refill (EntryHi.VPN2X, Context), an invalid and a clean 1 KB page
//   T18 TLBR and TLBP with VPN2X
//   T19 4 KB and 16 KB pages with ESP = 1, and an entry written with ESP = 0
//   T20 Machine Check for a 1 KB pair inside a 4 KB pair
//   T21 instruction fetch across a 1 KB page boundary
//   T22 ESP cleared again: 4 KB pages and the 4 KB formats
//   In every build:
//   T23 all TLB_N entries (16 or 32) in use at once: both pages of each, and TLBP
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_tlb_tb #(parameter bit SMALL_PAGES = 1'b0, parameter int TLB_N = 16,
                         parameter bit FULL = 1'b0,   // FULL: the other 4KEc options built too
                         parameter bit ADDRESS_PIPE = 1'b0); // loads and stores register their translation
    localparam logic [31:0] ROM_BASE  = 32'h1FC0_0000;
    localparam int          ROM_WORDS = 4096;
    localparam logic [31:0] LOG_PA    = 32'h0000_8000;   // exception log (kseg1 0xA000_8000)
    localparam logic [31:0] RES_PA    = 32'h0000_9000;   // results (kseg1 0xA000_9000)

    logic clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    int pass_count = 0, fail_count = 0;

    logic        i_HSEL, i_HWRITE, i_HREADY;
    logic [1:0]  i_HTRANS;
    logic [2:0]  i_HSIZE;
    logic [3:0]  i_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, i_HRDATA;
    logic        d_HSEL, d_HWRITE;
    logic [1:0]  d_HTRANS;
    logic [2:0]  d_HSIZE;
    logic [3:0]  d_HPROT;
    logic [31:0] d_HADDR, d_HWDATA, d_HRDATA;

    logic [31:0] rom [0:ROM_WORDS-1];
    logic [5:0]  irq = 6'b0;                    // hw_irq; T14 raises Int(0)
    logic [31:0] dmem [logic [31:0]];          // written words, by physical word address

    // Register numbers
    localparam int ZERO = 0, T0 = 8, T1 = 9, T2 = 10, T3 = 11, S0 = 16, S7 = 23, T9 = 25;
    localparam int K0 = 26, K1 = 27, RA = 31;
    // CP0 registers
    localparam int C_INDEX = 0, C_RANDOM = 1, C_LO0 = 2, C_LO1 = 3, C_CONTEXT = 4, C_PMASK = 5;
    localparam int C_WIRED = 6, C_BADV = 8, C_HI = 10, C_STATUS = 12, C_CAUSE = 13, C_EPC = 14;

    //-------------------------------------------------------------------------
    // Instruction ROM, no wait states
    //-------------------------------------------------------------------------
    logic        idph = 1'b0;
    logic [31:0] idph_addr = '0;
    assign i_HREADY = 1'b1;
    assign i_HRDATA = idph ? rom[((idph_addr - ROM_BASE) >> 2) % ROM_WORDS] : 32'h0;
    always @(posedge clk) begin
        idph      <= i_HSEL && i_HTRANS[1];
        idph_addr <= i_HADDR;
    end

    //-------------------------------------------------------------------------
    // Data memory: word accesses only. Each transfer is recorded (address, write,
    // HPROT) for the cacheability checks.
    //-------------------------------------------------------------------------
    typedef struct { logic [31:0] addr; bit write; logic [3:0] prot; } xfer_t;
    xfer_t xfers [$];
    logic        ddph = 1'b0, ddph_w = 1'b0;
    logic [31:0] ddph_addr = '0;
    function automatic logic [31:0] dread(input logic [31:0] pa);
        logic [31:0] wa = {pa[31:2], 2'b00};
        return dmem.exists(wa) ? dmem[wa] : wa;
    endfunction
    assign d_HRDATA = (ddph && !ddph_w) ? dread(ddph_addr) : 32'h0;
    always @(posedge clk) begin
        if (ddph && ddph_w) dmem[{ddph_addr[31:2], 2'b00}] = d_HWDATA;
        ddph      <= d_HSEL && d_HTRANS[1];
        ddph_w    <= d_HWRITE;
        ddph_addr <= d_HADDR;
        if (d_HSEL && d_HTRANS[1]) xfers.push_back('{d_HADDR, d_HWRITE, d_HPROT});
        // T14: a store to result slot 35 raises Int(0); the next store to the exception
        // log (the handler) drops it
        if (ddph && ddph_w && (ddph_addr == RES_PA + 32'(4 * 35))) irq <= 6'b000001;
        else if (ddph && ddph_w && (ddph_addr >= LOG_PA) && (ddph_addr < RES_PA)) irq <= 6'b0;
    end

    mips32_1 #(.A(32), .D(32), .O(5), .ADDRESS_PIPE(ADDRESS_PIPE), .SMALL_PAGES(SMALL_PAGES), .N(TLB_N),
               .EJTAG(FULL), .MIPS16(FULL), .SHADOW_SETS(FULL ? 4 : 1)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(1'b0),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA), .i_HRDATA(i_HRDATA),
        .i_HREADY(i_HREADY), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA),
        .d_HRDATA(d_HRDATA), .d_HREADY(1'b1), .d_HRESP(1'b0), .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq(irq), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .o_icache_invalidate(), .o_dcache_invalidate(),
        .o_iline_req(), .o_iline_addr(), .o_iline_cacheable(),
        .i_iline_hit(1'b0), .i_iline_data('0),
        .o_cop2_reg_adr(), .o_cop2_cn(), .o_cop2_wr(),
        .o_cop2_rd(), .o_cop2_wdat(), .i_cop2_rdat(32'h0),
        .o_cop2_cmd(), .o_cop2_cmd_valid(),
        .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),
        .o_isc_store(), .o_isc_addr(), .o_sleep(),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst());

    //-------------------------------------------------------------------------
    // Encoders and a small assembler
    //-------------------------------------------------------------------------
    function automatic logic [31:0] addiu(input int rt, rs, input logic [15:0] imm);
        return {6'h09, rs[4:0], rt[4:0], imm};
    endfunction
    function automatic logic [31:0] ori(input int rt, rs, input logic [15:0] imm);
        return {6'h0D, rs[4:0], rt[4:0], imm};
    endfunction
    function automatic logic [31:0] lui(input int rt, input logic [15:0] imm);
        return {6'h0F, 5'd0, rt[4:0], imm};
    endfunction
    function automatic logic [31:0] lw(input int rt, base, input logic [15:0] off);
        return {6'h23, base[4:0], rt[4:0], off};
    endfunction
    function automatic logic [31:0] sw(input int rt, base, input logic [15:0] off);
        return {6'h2B, base[4:0], rt[4:0], off};
    endfunction
    function automatic logic [31:0] lh(input int rt, base, input logic [15:0] off);
        return {6'h21, base[4:0], rt[4:0], off};
    endfunction
    function automatic logic [31:0] ll(input int rt, base, input logic [15:0] off);
        return {6'h30, base[4:0], rt[4:0], off};
    endfunction
    function automatic logic [31:0] sc(input int rt, base, input logic [15:0] off);
        return {6'h38, base[4:0], rt[4:0], off};
    endfunction
    function automatic logic [31:0] mtc0(input int rt, rd, input logic [2:0] sel = 3'd0);
        return {6'h10, 5'h04, rt[4:0], rd[4:0], 8'd0, sel};
    endfunction
    function automatic logic [31:0] mfc0(input int rt, rd, input logic [2:0] sel = 3'd0);
        return {6'h10, 5'h00, rt[4:0], rd[4:0], 8'd0, sel};
    endfunction
    function automatic logic [31:0] jr(input int rs);
        return {6'h00, rs[4:0], 15'd0, 6'h08};
    endfunction
    function automatic logic [31:0] jalr(input int rd, rs);
        return {6'h00, rs[4:0], 5'd0, rd[4:0], 5'd0, 6'h09};
    endfunction
    function automatic logic [31:0] jmp(input int to);
        return 32'h0800_0000 | (((32'hBFC0_0000 + 32'(to)) >> 2) & 32'h03FF_FFFF);
    endfunction
    localparam logic [31:0] NOP   = 32'h0000_0000;
    localparam logic [31:0] EHB   = 32'h0000_00C0;
    localparam logic [31:0] ERET  = 32'h4200_0018;
    localparam logic [31:0] TLBR  = 32'h4200_0001;
    localparam logic [31:0] TLBWI = 32'h4200_0002;
    localparam logic [31:0] TLBWR = 32'h4200_0006;
    localparam logic [31:0] TLBP  = 32'h4200_0008;

    int pc;                                   // byte offset from 0xBFC0_0000
    task automatic emit(input logic [31:0] w);
        rom[pc / 4] = w;
        pc += 4;
    endtask
    task automatic li(input int rt, input logic [31:0] v);
        emit(lui(rt, v[31:16]));
        emit(ori(rt, rt, v[15:0]));
    endtask
    task automatic setc0(input int rd, input logic [31:0] v, input logic [2:0] sel = 3'd0);
        li(T0, v);
        emit(mtc0(T0, rd, sel));
        emit(EHB);
    endtask
    // Result slot n: sw rt, 4n(s7)
    task automatic res(input int rt, input int n);
        emit(sw(rt, S7, 16'(4 * n)));
    endtask
    // TLBWI of one entry at index
    task automatic tlbwi_at(input int index, input logic [31:0] hi, lo0, lo1, pmask);
        setc0(C_HI,    hi);
        setc0(C_LO0,   lo0);
        setc0(C_LO1,   lo1);
        setc0(C_PMASK, pmask);
        setc0(C_INDEX, 32'(index));
        emit(TLBWI);
        emit(EHB);
    endtask
    // EntryLo: PFN[25:6], C[5:3], D, V, G
    function automatic logic [31:0] elo(input logic [19:0] pfn, input logic [2:0] c,
                                        input bit d, v, g);
        return {6'd0, pfn, c, d, v, g};
    endfunction

    // EntryLo with PageGrain.ESP = 1: PFN[27:6] = PA[31:10]
    function automatic logic [31:0] elo1k(input logic [31:0] pa, input logic [2:0] c,
                                          input bit d, v, g);
        return {4'd0, pa[31:10], c, d, v, g};
    endfunction

    // T23: the pair entry n maps; the frames run the other way, so no two entries agree
    function automatic logic [31:0] t23_va(input int n);
        return 32'h1000_0000 + 32'(n * 'h2000);
    endfunction
    function automatic logic [31:0] t23_pa(input int n);
        return 32'h0300_0000 - 32'(n * 'h1_2000);
    endfunction

    task automatic check(input bit cond, input string name);
        if (cond) begin
            pass_count++;
            $display("[PASS] %s", name);
        end else begin
            fail_count++;
            $display("[FAIL] %s", name);
        end
    endtask

    function automatic logic [31:0] gpr(input int r);
        return u_dut.u_registers.gpr[r];
    endfunction
    function automatic logic [31:0] rslot(input int n);
        return dread(RES_PA + 32'(4 * n));
    endfunction
    // Exception log entry e, field f: 0 Cause, 1 EPC, 2 BadVAddr, 3 EntryHi, 4 Context,
    // 5 Status, 6 vector
    function automatic logic [31:0] lg(input int e, f);
        logic [31:0] wa = LOG_PA + 32'(32 * e + 4 * f);
        return dmem.exists(wa) ? dmem[wa] : 32'h0;
    endfunction
    function automatic bit saw(input logic [31:0] pa, input bit wr, output logic [3:0] prot);
        foreach (xfers[i])
            if ((xfers[i].addr == pa) && (xfers[i].write == wr)) begin
                prot = xfers[i].prot;
                return 1'b1;
            end
        prot = 4'h0;
        return 1'b0;
    endfunction

    task automatic handler(input int at, input logic [15:0] id);
        pc = at;
        emit(mfc0(K0, C_CAUSE));   emit(sw(K0, K1, 16'd0));
        emit(mfc0(K0, C_EPC));     emit(sw(K0, K1, 16'd4));
        emit(mfc0(K0, C_BADV));    emit(sw(K0, K1, 16'd8));
        emit(mfc0(K0, C_HI));      emit(sw(K0, K1, 16'd12));
        emit(mfc0(K0, C_CONTEXT)); emit(sw(K0, K1, 16'd16));
        emit(mfc0(K0, C_STATUS));  emit(sw(K0, K1, 16'd20));
        emit(addiu(K0, ZERO, id)); emit(sw(K0, K1, 16'd24));
        emit(addiu(K1, K1, 16'd32));
        emit(mfc0(K0, C_EPC));
        emit(addiu(K0, K0, 16'd4));
        emit(mtc0(K0, C_EPC));
        emit(EHB);
        emit(ERET);
        emit(NOP);
    endtask

    // PCs of the instructions that fault, for the EPC checks
    int pc_mod, pc_refill, pc_inval, pc_mc_dup, pc_mc_ovl;
    int pc_ade [6];
    int pc_1k_miss, pc_1k_inval, pc_1k_mod, pc_1k_mc;

    initial begin
        foreach (rom[i]) rom[i] = NOP;
        pc = 0;
        emit(jmp(12'h400));
        emit(NOP);
        // Mapped-fetch routine (T12): reached at VA 0x0050_0100 through the TLB
        pc = 12'h100;
        emit(addiu(S0, ZERO, 16'h1234));
        emit(jr(RA));
        emit(NOP);
        handler(12'h200, 16'h0200);              // TLB refill (Status.BEV = 1)
        handler(12'h380, 16'h0380);              // general

        pc = 12'h400;
        setc0(C_STATUS, 32'h0040_0000);          // BEV; ERL, EXL clear: kuseg mapped
        li(K1, 32'hA000_8000);                   // exception log
        li(S7, 32'hA000_9000);                   // results

        // T1
        emit(mfc0(T1, 16, 3'd1)); res(T1, 0);
        // T2: write all ones, read back
        li(T2, 32'hFFFF_FFFF);
        emit(mtc0(T2, C_INDEX));   emit(EHB); emit(mfc0(T1, C_INDEX));   res(T1, 1);
        emit(mtc0(T2, C_HI));      emit(EHB); emit(mfc0(T1, C_HI));      res(T1, 2);
        emit(mtc0(T2, C_LO0));     emit(EHB); emit(mfc0(T1, C_LO0));     res(T1, 3);
        emit(mtc0(T2, C_LO1));     emit(EHB); emit(mfc0(T1, C_LO1));     res(T1, 4);
        emit(mtc0(T2, C_PMASK));   emit(EHB); emit(mfc0(T1, C_PMASK));   res(T1, 5);
        emit(mtc0(T2, C_CONTEXT)); emit(EHB); emit(mfc0(T1, C_CONTEXT)); res(T1, 6);
        // T3
        setc0(C_WIRED, 32'(TLB_N - 2));
        emit(mfc0(T1, C_WIRED));  res(T1, 7);
        emit(mfc0(T1, C_RANDOM)); res(T1, 8);
        emit(mfc0(T1, C_RANDOM)); res(T1, 9);
        emit(mtc0(ZERO, C_RANDOM)); emit(EHB);
        emit(mfc0(T1, C_RANDOM)); res(T1, 10);
        emit(mfc0(T1, C_RANDOM)); res(T1, 11);
        setc0(C_WIRED, 32'd0);

        // T4: entry 0, VPN2 0x0040_0000, ASID 5: even → PFN 0x00123 (C 3, D, V),
        // odd → PFN 0x00456 (C 2, clean, V)
        tlbwi_at(0, 32'h0040_0005, elo(20'h00123, 3'd3, 1, 1, 0), elo(20'h00456, 3'd2, 0, 1, 0), 32'h0);
        li(T3, 32'h0040_0000);
        emit(lw(T1, T3, 16'h0010));  res(T1, 12);          // even page
        emit(lw(T1, T3, 16'h1020));  res(T1, 13);          // odd page
        li(T1, 32'h5555_AAAA);
        emit(sw(T1, T3, 16'h0040));                        // even page, D = 1
        pc_mod = pc;
        emit(sw(T1, T3, 16'h1000));                        // odd page, D = 0: Mod
        // T5: ASID 6 misses
        setc0(C_HI, 32'h0000_0006);
        pc_refill = pc;
        emit(lw(T1, T3, 16'h0010));
        // T6: entry 1 global, VPN2 0x0080_0000: even → PFN 0x00777, odd invalid
        tlbwi_at(1, 32'h0080_0006, elo(20'h00777, 3'd3, 1, 1, 1), elo(20'h0, 3'd0, 0, 0, 1), 32'h0);
        setc0(C_HI, 32'h0000_0009);                        // ASID 9
        li(T3, 32'h0080_0000);
        emit(lw(T1, T3, 16'h0004));  res(T1, 14);
        pc_inval = pc;
        emit(lw(T1, T3, 16'h1004));                        // odd page, V = 0: TLBL
        // T7: entry 2, 16 KB pages at VPN2 0x0100_0000 (ASID 9): even → 0x0020_0000,
        // odd → 0x0030_0000
        tlbwi_at(2, 32'h0100_0009, elo(20'h00200, 3'd3, 1, 1, 0), elo(20'h00300, 3'd3, 1, 1, 0), 32'h0000_6000);
        li(T3, 32'h0100_0000);
        emit(lw(T1, T3, 16'h2ABC));  res(T1, 15);          // vaddr[14] = 0
        emit(lw(T1, T3, 16'h7FF0));  res(T1, 16);          // vaddr[14] = 1
        // T8: TLBR entry 2, then entry 1
        setc0(C_PMASK, 32'h0);
        setc0(C_INDEX, 32'd2);
        emit(TLBR); emit(EHB);
        emit(mfc0(T1, C_HI));    res(T1, 17);
        emit(mfc0(T1, C_LO0));   res(T1, 18);
        emit(mfc0(T1, C_LO1));   res(T1, 19);
        emit(mfc0(T1, C_PMASK)); res(T1, 20);
        setc0(C_INDEX, 32'd1);
        emit(TLBR); emit(EHB);
        emit(mfc0(T1, C_HI));    res(T1, 21);
        emit(mfc0(T1, C_LO0));   res(T1, 22);
        emit(mfc0(T1, C_LO1));   res(T1, 23);
        emit(mfc0(T1, C_PMASK)); res(T1, 24);
        // T9: TLBP
        setc0(C_HI, 32'h0100_4009);
        emit(TLBP); emit(EHB);
        emit(mfc0(T1, C_INDEX)); res(T1, 25);
        setc0(C_HI, 32'h0200_0009);
        emit(TLBP); emit(EHB);
        emit(mfc0(T1, C_INDEX)); res(T1, 26);
        // T10: a duplicate of entry 0 at index 3: Machine Check, entry 3 not written
        setc0(C_HI,    32'h0040_0005);
        setc0(C_LO0,   elo(20'h00999, 3'd3, 1, 1, 0));
        setc0(C_LO1,   elo(20'h0099A, 3'd3, 1, 1, 0));
        setc0(C_PMASK, 32'h0);
        setc0(C_INDEX, 32'd3);
        pc_mc_dup = pc;
        emit(TLBWI); emit(EHB);
        emit(TLBR);  emit(EHB);
        emit(mfc0(T1, C_LO0)); res(T1, 27);
        setc0(C_STATUS, 32'h0040_0000);                    // clear TS
        // ...the same entry rewritten in place: allowed
        tlbwi_at(0, 32'h0040_0005, elo(20'h00123, 3'd3, 1, 1, 0), elo(20'h00456, 3'd2, 0, 1, 0), 32'h0);
        // ...a 4 KB entry inside entry 2's 16 KB pair, at index 4: Machine Check
        setc0(C_HI,    32'h0100_2009);
        setc0(C_INDEX, 32'd4);
        pc_mc_ovl = pc;
        emit(TLBWI); emit(EHB);
        setc0(C_STATUS, 32'h0040_0000);                    // clear TS
        // ...entry 0's VPN2 under another ASID (not global), at index 5: allowed
        tlbwi_at(5, 32'h0040_0007, elo(20'h00888, 3'd3, 1, 1, 0), elo(20'h00889, 3'd3, 1, 1, 0), 32'h0);
        setc0(C_HI, 32'h0000_0007);
        li(T3, 32'h0040_0000);
        emit(lw(T1, T3, 16'h0008));  res(T1, 28);          // ASID 7: entry 5
        setc0(C_HI, 32'h0000_0005);
        emit(lw(T1, T3, 16'h0008));  res(T1, 29);          // ASID 5: entry 0
        // T11: TLBWR with Wired = 14
        setc0(C_WIRED, 32'(TLB_N - 2));
        setc0(C_HI,  32'h0300_0005);
        setc0(C_LO0, elo(20'h00ABC, 3'd3, 1, 1, 0));
        setc0(C_LO1, elo(20'h00ABD, 3'd3, 1, 1, 0));
        emit(TLBWR); emit(EHB);
        setc0(C_WIRED, 32'd0);
        li(T3, 32'h0300_0000);
        emit(lw(T1, T3, 16'h0008));  res(T1, 30);
        setc0(C_HI, 32'h0300_0005);
        emit(TLBP); emit(EHB);
        emit(mfc0(T1, C_INDEX)); res(T1, 31);
        // T12: kseg2, and a fetch through the TLB. Entry 6: VPN2 0xC000_0000 global,
        // odd page → PFN 0x00CC1. Entry 7: VPN2 0x0050_0000, even page → the ROM
        tlbwi_at(6, 32'hC000_0005, elo(20'h0, 3'd0, 0, 0, 1), elo(20'h00CC1, 3'd3, 1, 1, 1), 32'h0);
        li(T3, 32'hC000_1000);
        emit(lw(T1, T3, 16'h0004));  res(T1, 32);
        tlbwi_at(7, 32'h0050_0005, elo(20'h1FC00, 3'd2, 0, 1, 0), elo(20'h0, 3'd0, 0, 0, 0), 32'h0);
        li(T9, 32'h0050_0100);
        emit(jalr(RA, T9));
        emit(NOP);
        res(S0, 33);
        // T13: the log pointer first (no exception since T10), then six misaligned
        // accesses whose page would also fault: entries 5-10 of the log
        res(K1, 34);
        li(T3, 32'h0060_0000);                             // no entry
        pc_ade[0] = pc; emit(lw(T1, T3, 16'h0002));
        pc_ade[1] = pc; emit(sw(T1, T3, 16'h0001));
        li(T3, 32'h0080_1000);                             // entry 1's odd page, V = 0
        pc_ade[2] = pc; emit(lh(T1, T3, 16'h0005));
        li(T3, 32'h0040_1000);                             // entry 0's odd page, D = 0
        pc_ade[3] = pc; emit(sw(T1, T3, 16'h0002));
        li(T3, 32'h0060_0000);
        pc_ade[4] = pc; emit(ll(T1, T3, 16'h0006));
        pc_ade[5] = pc; emit(sc(T1, T3, 16'h000A));
        // T14: entry 8 maps 0x0070_2000 to ROM offset 0x1000 (jr ra); 0x0070_1FFC, the
        // word before it, has no entry. The handler returns to EPC + 4, into that page
        tlbwi_at(8, 32'h0070_2005, elo(20'h1FC01, 3'd2, 0, 1, 0), elo(20'h0, 3'd0, 0, 0, 0), 32'h0);
        setc0(C_STATUS, 32'h0040_0400);                    // IM2, IE clear
        res(ZERO, 35);                                     // Int(0) goes high
        li(T0, 32'h0040_0401);                             // IM2, IE
        li(T9, 32'h0070_1FFC);
        emit(jalr(RA, T9));
        emit(mtc0(T0, C_STATUS));
        setc0(C_STATUS, 32'h0040_0000);
        res(K1, 36);                                       // log pointer after T14
        emit(jmp(32'h1100));                               // T15 on
        emit(NOP);
        if (pc > 12'hFFC) $fatal(1, "program overlaps the T14 routine at 0x1000");
        pc = 32'h1000;                                     // T14: VA 0x0070_2000
        emit(jr(RA));   emit(NOP);
        emit(jr(RA));   emit(NOP);                         // if EPC + 4 skipped the first

        pc = 32'h1100;
        // T15: Config3 and PageGrain; the fields of 1 KB pages with ESP set, then cleared
        emit(mfc0(T1, 16, 3'd3)); res(T1, 64);
        li(T2, 32'hFFFF_FFFF);
        emit(mtc0(T2, C_PMASK, 3'd1));                     // PageGrain
        emit(mfc0(T1, C_PMASK, 3'd1)); res(T1, 65);        // the next instruction reads it
        emit(EHB);
        emit(mfc0(T1, C_PMASK, 3'd1)); res(T1, 66);
        emit(mtc0(T2, C_HI));    emit(EHB); emit(mfc0(T1, C_HI));    res(T1, 67);
        emit(mtc0(T2, C_LO0));   emit(EHB); emit(mfc0(T1, C_LO0));   res(T1, 68);
        emit(mtc0(T2, C_LO1));   emit(EHB); emit(mfc0(T1, C_LO1));   res(T1, 69);
        emit(mtc0(T2, C_PMASK)); emit(EHB); emit(mfc0(T1, C_PMASK)); res(T1, 70);
        emit(mtc0(ZERO, C_PMASK, 3'd1)); emit(EHB);
        emit(mfc0(T1, C_HI));    res(T1, 71);
        emit(mfc0(T1, C_LO0));   res(T1, 72);
        emit(mfc0(T1, C_LO1));   res(T1, 73);
        emit(mfc0(T1, C_PMASK)); res(T1, 74);
        if (SMALL_PAGES) begin
            setc0(C_PMASK, 32'h1000_0000, 3'd1);           // ESP = 1
            // T16: entry 9, 1 KB pages at 0x0090_0800 (even) and 0x0090_0C00 (odd)
            tlbwi_at(9, 32'h0090_0805, elo1k(32'h0123_4400, 3'd3, 1, 1, 0),
                        elo1k(32'h0067_8000, 3'd2, 1, 1, 0), 32'h0);
            li(T3, 32'h0090_0000);
            emit(lw(T1, T3, 16'h0804)); res(T1, 75);
            emit(lw(T1, T3, 16'h0FF8)); res(T1, 76);
            // T17: the pair above it has no entry, then an invalid and a clean page
            pc_1k_miss = pc;
            emit(lw(T1, T3, 16'h1404));
            tlbwi_at(10, 32'h0090_1005, elo1k(32'h0, 3'd0, 0, 0, 0),
                         elo1k(32'h0055_5C00, 3'd3, 0, 1, 0), 32'h0);
            emit(lw(T1, T3, 16'h1404)); res(T1, 77);
            pc_1k_inval = pc;
            emit(lw(T1, T3, 16'h13FC));
            pc_1k_mod = pc;
            emit(sw(T1, T3, 16'h1400));
            // T18: TLBR and TLBP
            setc0(C_INDEX, 32'd9);
            emit(TLBR); emit(EHB);
            emit(mfc0(T1, C_HI));    res(T1, 78);
            emit(mfc0(T1, C_LO0));   res(T1, 79);
            emit(mfc0(T1, C_LO1));   res(T1, 80);
            emit(mfc0(T1, C_PMASK)); res(T1, 81);
            setc0(C_HI, 32'h0090_0805); emit(TLBP); emit(EHB); emit(mfc0(T1, C_INDEX)); res(T1, 82);
            setc0(C_HI, 32'h0090_1005); emit(TLBP); emit(EHB); emit(mfc0(T1, C_INDEX)); res(T1, 83);
            setc0(C_HI, 32'h0090_1805); emit(TLBP); emit(EHB); emit(mfc0(T1, C_INDEX)); res(T1, 84);
            // T19: larger pages with ESP = 1. The PFN bits inside the page (set here) and
            // the VPN2X bits are ignored
            tlbwi_at(11, 32'h00A0_1805, elo1k(32'h0011_1C00, 3'd3, 1, 1, 0),
                         elo1k(32'h0022_2C00, 3'd3, 1, 1, 0), 32'h0000_1800);
            li(T3, 32'h00A0_0000);
            emit(lw(T1, T3, 16'h07FC)); res(T1, 85);
            emit(lw(T1, T3, 16'h1404)); res(T1, 86);
            tlbwi_at(13, 32'h00C0_0005, elo1k(32'h0020_0000, 3'd3, 1, 1, 0),
                         elo1k(32'h0030_0000, 3'd3, 1, 1, 0), 32'h0000_7800);
            li(T3, 32'h00C0_0000);
            emit(lw(T1, T3, 16'h2ABC)); res(T1, 87);
            emit(lw(T1, T3, 16'h7FF0)); res(T1, 88);
            setc0(C_INDEX, 32'd11);
            emit(TLBR); emit(EHB);
            emit(mfc0(T1, C_PMASK)); res(T1, 89);
            li(T3, 32'h0040_0000);
            emit(lw(T1, T3, 16'h0C08)); res(T1, 90);       // entry 0, written with ESP = 0
            // T20: a 1 KB pair inside entry 11's 4 KB pair: Machine Check
            setc0(C_HI,    32'h00A0_0805);
            setc0(C_PMASK, 32'h0);
            setc0(C_INDEX, 32'd12);
            pc_1k_mc = pc;
            emit(TLBWI); emit(EHB);
            setc0(C_STATUS, 32'h0040_0000);                // clear TS
            // T21: fetch across a 1 KB boundary into a page elsewhere in the ROM: VA
            // 0x00B0_03FC is ROM offset 0x1FFC, VA 0x00B0_0400 offset 0x1800
            tlbwi_at(12, 32'h00B0_0005, elo1k(32'h1FC0_1C00, 3'd2, 0, 1, 0),
                         elo1k(32'h1FC0_1800, 3'd2, 0, 1, 0), 32'h0);
            emit(addiu(S0, ZERO, 16'h0)); emit(addiu(S0 + 1, ZERO, 16'h0));
            li(T9, 32'h00B0_03FC);
            emit(jalr(RA, T9));
            emit(NOP);
            res(S0, 91); res(S0 + 1, 92);
            // T22: ESP back to 0: a TLBWI makes 4 KB pages, and TLBR hides the 1 KB fields
            setc0(C_PMASK, 32'h0, 3'd1);
            tlbwi_at(14, 32'h00D0_0005, elo(20'h00DAD, 3'd3, 1, 1, 0),
                         elo(20'h00BEE, 3'd3, 1, 1, 0), 32'h0);
            li(T3, 32'h00D0_0000);
            emit(lw(T1, T3, 16'h0C04)); res(T1, 93);
            emit(lw(T1, T3, 16'h1C04)); res(T1, 94);
            setc0(C_INDEX, 32'd11);
            emit(TLBR); emit(EHB);
            emit(mfc0(T1, C_HI));    res(T1, 95);
            emit(mfc0(T1, C_LO0));   res(T1, 96);
            emit(mfc0(T1, C_PMASK)); res(T1, 97);
        end
        emit(jmp(32'h2000));                               // T23
        emit(NOP);
        if (pc > 32'h1800) $fatal(1, "program overlaps the T21 routine at 0x1800");
        pc = 32'h1800;                                     // T21: VA 0x00B0_0400
        emit(addiu(S0 + 1, S0, 16'h0011));
        emit(jr(RA));   emit(NOP);
        pc = 32'h1FFC;                                     // T21: VA 0x00B0_03FC
        emit(addiu(S0, ZERO, 16'h5600));

        // T23: every entry in use at once: 4 KB pairs from 0x1000_0000, then a load from
        // each odd page and a TLBP of each pair
        pc = 32'h2000;
        for (int n = 0; n < TLB_N; n++)
            tlbwi_at(n, t23_va(n) | 32'h5, elo(20'(t23_pa(n) >> 12), 3'd3, 1, 1, 0),
                     elo(20'((t23_pa(n) >> 12) + 1), 3'd3, 1, 1, 0), 32'h0);
        for (int n = 0; n < TLB_N; n++) begin
            li(T3, t23_va(n));
            emit(lw(T1, T3, 16'h0024)); res(T1, 100 + 3 * n);
            emit(lw(T1, T3, 16'h1048)); res(T1, 101 + 3 * n);
            setc0(C_HI, t23_va(n) | 32'h5);
            emit(TLBP); emit(EHB);
            emit(mfc0(T1, C_INDEX)); res(T1, 102 + 3 * n);
        end
        res(K1, 98);                                       // log pointer at the end
        // Done
        li(T1, 32'h0000_D0D0);
        res(T1, 63);
        emit(32'h1000_FFFF);                               // b .
        emit(NOP);
        if (pc > 4 * ROM_WORDS) $fatal(1, "program longer than the ROM");
    end

    //-------------------------------------------------------------------------
    // Run and check
    //-------------------------------------------------------------------------
    initial begin
        logic [3:0] prot;
        logic [31:0] v;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        fork
            begin
                while (rslot(63) != 32'h0000_D0D0) @(posedge clk);
            end
            begin
                repeat (200000) @(posedge clk);
                $display("[FAIL] timeout: the program did not reach its end");
                fail_count++;
            end
        join_any
        disable fork;
        repeat (5) @(posedge clk);

        check(rslot(63) == 32'h0000_D0D0, "program reached its end");
        // T1
        check(rslot(0)[30:25] == 6'(TLB_N - 1), $sformatf("T1 Config1.MMUSize-1 = %0d (%08h)", TLB_N - 1, rslot(0)));
        // T2
        check(rslot(1) == 32'(TLB_N - 1), $sformatf("T2 Index writes its index bits only, P read-only (%08h)", rslot(1)));
        check(rslot(2) == 32'hFFFF_E0FF, $sformatf("T2 EntryHi = VPN2, ASID[7:0] (%08h)", rslot(2)));
        check(rslot(3) == 32'h03FF_FFFF, $sformatf("T2 EntryLo0 = PFN[25:6], C, D, V, G (%08h)", rslot(3)));
        check(rslot(4) == 32'h03FF_FFFF, $sformatf("T2 EntryLo1 likewise (%08h)", rslot(4)));
        check(rslot(5) == 32'h1FFF_E000, $sformatf("T2 PageMask = Mask[28:13] (%08h)", rslot(5)));
        check(rslot(6) == 32'hFF80_0000, $sformatf("T2 Context writes PTEBase only (%08h)", rslot(6)));
        // T3
        check(rslot(7) == 32'(TLB_N - 2), $sformatf("T3 Wired = %0d (%0d)", TLB_N - 2, rslot(7)));
        for (int n = 8; n <= 11; n++)
            check((rslot(n) == 32'(TLB_N - 2)) || (rslot(n) == 32'(TLB_N - 1)),
                  $sformatf("T3 Random read %0d is one of the last two entries (%0d)", n - 7, rslot(n)));
        // T4
        check(rslot(12) == 32'h0012_3010, $sformatf("T4 even page: 0x0040_0010 -> 0x0012_3010 (%08h)", rslot(12)));
        check(rslot(13) == 32'h0045_6020, $sformatf("T4 odd page: 0x0040_1020 -> 0x0045_6020 (%08h)", rslot(13)));
        check(saw(32'h0012_3010, 0, prot) && prot[3], "T4 even page (C = 3) is cacheable (HPROT[3])");
        check(saw(32'h0045_6020, 0, prot) && !prot[3], "T4 odd page (C = 2) is uncached");
        check(dread(32'h0012_3040) == 32'h5555_AAAA, "T4 store to the even page reached 0x0012_3040");
        check(!saw(32'h0045_6000, 1, prot), "T4 store to the clean odd page made no bus write");
        check(lg(0, 0)[6:2] == 5'd1,         $sformatf("T4 Mod: ExcCode = 1 (%08h)", lg(0, 0)));
        check(lg(0, 6) == 32'h380,           $sformatf("T4 Mod: general vector (%0h)", lg(0, 6)));
        check(lg(0, 1) == 32'hBFC0_0000 + 32'(pc_mod), $sformatf("T4 Mod: EPC = the store (%08h)", lg(0, 1)));
        check(lg(0, 2) == 32'h0040_1000,     $sformatf("T4 Mod: BadVAddr (%08h)", lg(0, 2)));
        check(lg(0, 3) == 32'h0040_0005,     $sformatf("T4 Mod: EntryHi = VPN2 0x0040_0000, ASID 5 kept (%08h)", lg(0, 3)));
        check(lg(0, 4) == 32'hFF80_2000,     $sformatf("T4 Mod: Context = PTEBase, BadVPN2 0x200 (%08h)", lg(0, 4)));
        // T5
        check(lg(1, 0)[6:2] == 5'd2,         $sformatf("T5 ASID 6: TLBL (%08h)", lg(1, 0)));
        check(lg(1, 6) == 32'h200,           $sformatf("T5 ASID 6: refill vector (%0h)", lg(1, 6)));
        check(lg(1, 1) == 32'hBFC0_0000 + 32'(pc_refill), $sformatf("T5 EPC = the load (%08h)", lg(1, 1)));
        check(lg(1, 3) == 32'h0040_0006,     $sformatf("T5 EntryHi = VPN2, ASID 6 (%08h)", lg(1, 3)));
        check(lg(1, 4) == 32'hFF80_2000,     $sformatf("T5 Context (%08h)", lg(1, 4)));
        // T6
        check(rslot(14) == 32'h0077_7004, $sformatf("T6 global entry under ASID 9 (%08h)", rslot(14)));
        check(lg(2, 0)[6:2] == 5'd2,         $sformatf("T6 invalid odd page: TLBL (%08h)", lg(2, 0)));
        check(lg(2, 6) == 32'h380,           $sformatf("T6 invalid: general vector (%0h)", lg(2, 6)));
        check(lg(2, 1) == 32'hBFC0_0000 + 32'(pc_inval), $sformatf("T6 EPC = the load (%08h)", lg(2, 1)));
        check(lg(2, 2) == 32'h0080_1004,     $sformatf("T6 BadVAddr (%08h)", lg(2, 2)));
        check(lg(2, 3) == 32'h0080_0009,     $sformatf("T6 EntryHi (%08h)", lg(2, 3)));
        check(lg(2, 4) == 32'hFF80_4000,     $sformatf("T6 Context (%08h)", lg(2, 4)));
        // T7
        check(rslot(15) == 32'h0020_2ABC, $sformatf("T7 16 KB even page: offset [13:0] (%08h)", rslot(15)));
        check(rslot(16) == 32'h0030_3FF0, $sformatf("T7 16 KB odd page: vaddr[14] selects (%08h)", rslot(16)));
        // T8
        check(rslot(17) == 32'h0100_0009, $sformatf("T8 TLBR entry 2: EntryHi (%08h)", rslot(17)));
        check(rslot(18) == elo(20'h00200, 3'd3, 1, 1, 0), $sformatf("T8 TLBR entry 2: EntryLo0 (%08h)", rslot(18)));
        check(rslot(19) == elo(20'h00300, 3'd3, 1, 1, 0), $sformatf("T8 TLBR entry 2: EntryLo1 (%08h)", rslot(19)));
        check(rslot(20) == 32'h0000_6000, $sformatf("T8 TLBR entry 2: PageMask 16 KB (%08h)", rslot(20)));
        check(rslot(21) == 32'h0080_0006, $sformatf("T8 TLBR entry 1: EntryHi (%08h)", rslot(21)));
        check(rslot(22) == elo(20'h00777, 3'd3, 1, 1, 1), $sformatf("T8 TLBR entry 1: EntryLo0, G (%08h)", rslot(22)));
        check(rslot(23) == elo(20'h0, 3'd0, 0, 0, 1),     $sformatf("T8 TLBR entry 1: EntryLo1, G (%08h)", rslot(23)));
        check(rslot(24) == 32'h0,         $sformatf("T8 TLBR entry 1: PageMask 4 KB (%08h)", rslot(24)));
        // T9
        check(rslot(25) == 32'd2,         $sformatf("T9 TLBP hit inside the 16 KB pair: Index = 2 (%08h)", rslot(25)));
        check(rslot(26)[31],              $sformatf("T9 TLBP miss: Index.P (%08h)", rslot(26)));
        // T10
        check(lg(3, 0)[6:2] == 5'd24,        $sformatf("T10 duplicate: Machine Check (%08h)", lg(3, 0)));
        check(lg(3, 6) == 32'h380,           $sformatf("T10 duplicate: general vector (%0h)", lg(3, 6)));
        check(lg(3, 1) == 32'hBFC0_0000 + 32'(pc_mc_dup), $sformatf("T10 EPC = the TLBWI (%08h)", lg(3, 1)));
        check(lg(3, 5)[21],                  $sformatf("T10 Status.TS set (%08h)", lg(3, 5)));
        check(rslot(27) == 32'h0,         $sformatf("T10 entry 3 not written (EntryLo0 %08h)", rslot(27)));
        check(lg(4, 0)[6:2] == 5'd24,        $sformatf("T10 overlap with a 16 KB entry: Machine Check (%08h)", lg(4, 0)));
        check(lg(4, 1) == 32'hBFC0_0000 + 32'(pc_mc_ovl), $sformatf("T10 EPC = the TLBWI (%08h)", lg(4, 1)));
        check(rslot(34) == 32'hA000_80A0,    $sformatf("T10 in-place rewrite and another ASID: no exception (log at %08h)", rslot(34)));
        check(rslot(28) == 32'h0088_8008, $sformatf("T10 ASID 7 uses entry 5 (%08h)", rslot(28)));
        check(rslot(29) == 32'h0012_3008, $sformatf("T10 ASID 5 still uses entry 0 (%08h)", rslot(29)));
        // T11
        check(rslot(30) == 32'h00AB_C008, $sformatf("T11 TLBWR entry translates (%08h)", rslot(30)));
        check((rslot(31) == 32'(TLB_N - 2)) || (rslot(31) == 32'(TLB_N - 1)), $sformatf("T11 TLBWR wrote one of the last two entries (%0d)", rslot(31)));
        // T12
        check(rslot(32) == 32'h00CC_1004, $sformatf("T12 kseg2 0xC000_1004 -> 0x00CC_1004 (%08h)", rslot(32)));
        check(rslot(33) == 32'h0000_1234, $sformatf("T12 fetch through the TLB ran the routine (s0 = %08h)", rslot(33)));
        // T13
        begin
            string       what [6] = '{"LW, no entry", "SW, no entry", "LH, invalid page",
                                      "SW, clean page", "LL, no entry", "SC, no entry"};
            logic [4:0]  code [6] = '{5'd4, 5'd5, 5'd4, 5'd5, 5'd4, 5'd5};
            logic [31:0] bad  [6] = '{32'h0060_0002, 32'h0060_0001, 32'h0080_1005,
                                      32'h0040_1002, 32'h0060_0006, 32'h0060_000A};
            for (int k = 0; k < 6; k++) begin
                check(lg(5 + k, 0)[6:2] == code[k],
                      $sformatf("T13 %s: %s, not a TLB exception (Cause %08h)", what[k],
                                code[k] == 5'd4 ? "AdEL" : "AdES", lg(5 + k, 0)));
                check(lg(5 + k, 6) == 32'h380,
                      $sformatf("T13 %s: general vector (%0h)", what[k], lg(5 + k, 6)));
                check((lg(5 + k, 1) == 32'hBFC0_0000 + 32'(pc_ade[k])) && (lg(5 + k, 2) == bad[k]),
                      $sformatf("T13 %s: EPC, BadVAddr (%08h, %08h)", what[k], lg(5 + k, 1), lg(5 + k, 2)));
            end
        end

        // T14
        begin
            int n;
            n = int'((rslot(36) - 32'hA000_8000) >> 5);
            check((n > 11) && (n < 128), $sformatf("T14 an exception was taken (log entries %0d..%0d)", 11, n - 1));
            for (int e = 11; (e < n) && (e < 128); e++) begin
                logic [4:0] c;
                c = lg(e, 0)[6:2];
                $display("       T14 log %0d: Cause %08h EPC %08h vector %0h", e, lg(e, 0), lg(e, 1), lg(e, 6));
                check(((c == 5'd0) && (lg(e, 6) == 32'h380)) || ((c == 5'd2) && (lg(e, 6) == 32'h200)),
                      $sformatf("T14 log %0d: ExcCode %0d has its own vector (%0h)", e, c, lg(e, 6)));
            end
        end

        // T15
        check(rslot(64) == (SMALL_PAGES ? 32'h30 : 32'h20), $sformatf("T15 Config3: VInt, SP = %0d (%08h)", SMALL_PAGES, rslot(64)));
        check(rslot(65) == (SMALL_PAGES ? 32'h1000_0000 : 32'h0), $sformatf("T15 PageGrain = ESP only, read by the next instruction (%08h)", rslot(65)));
        check(rslot(66) == (SMALL_PAGES ? 32'h1000_0000 : 32'h0), $sformatf("T15 PageGrain read again (%08h)", rslot(66)));
        check(rslot(67) == (SMALL_PAGES ? 32'hFFFF_F8FF : 32'hFFFF_E0FF), $sformatf("T15 EntryHi with ESP written 1 (%08h)", rslot(67)));
        check(rslot(68) == (SMALL_PAGES ? 32'h0FFF_FFFF : 32'h03FF_FFFF), $sformatf("T15 EntryLo0 with ESP written 1 (%08h)", rslot(68)));
        check(rslot(69) == (SMALL_PAGES ? 32'h0FFF_FFFF : 32'h03FF_FFFF), $sformatf("T15 EntryLo1 with ESP written 1 (%08h)", rslot(69)));
        check(rslot(70) == (SMALL_PAGES ? 32'h1FFF_F800 : 32'h1FFF_E000), $sformatf("T15 PageMask with ESP written 1 (%08h)", rslot(70)));
        check(rslot(71) == 32'hFFFF_E0FF, $sformatf("T15 ESP cleared: EntryHi.VPN2X = 0 (%08h)", rslot(71)));
        check(rslot(72) == 32'h03FF_FFFF, $sformatf("T15 ESP cleared: EntryLo0[27:26] = 0 (%08h)", rslot(72)));
        check(rslot(73) == 32'h03FF_FFFF, $sformatf("T15 ESP cleared: EntryLo1[27:26] = 0 (%08h)", rslot(73)));
        check(rslot(74) == 32'h1FFF_E000, $sformatf("T15 ESP cleared: PageMask.MaskX = 0 (%08h)", rslot(74)));
        if (!SMALL_PAGES)
            check(rslot(98) == rslot(36), "T15 no exception");
        else begin
            int e;
            logic [31:0] ctx;
            e   = int'((rslot(36) - 32'hA000_8000) >> 5);  // the first log entry after T14
            ctx = 32'hFF80_0000;
            check(rslot(98) == rslot(36) + 32'd128, $sformatf("T16-T22 four exceptions (log %08h -> %08h)", rslot(36), rslot(98)));
            // T16
            check(rslot(75) == 32'h0123_4404, $sformatf("T16 1 KB even page: 0x0090_0804 -> 0x0123_4404 (%08h)", rslot(75)));
            check(rslot(76) == 32'h0067_83F8, $sformatf("T16 1 KB odd page: 0x0090_0FF8 -> 0x0067_83F8 (%08h)", rslot(76)));
            check(saw(32'h0123_4404, 0, prot) && prot[3],  "T16 even page (C = 3) is cacheable");
            check(saw(32'h0067_83F8, 0, prot) && !prot[3], "T16 odd page (C = 2) is uncached");
            // T17
            check((lg(e, 0)[6:2] == 5'd2) && (lg(e, 6) == 32'h200), $sformatf("T17 next 1 KB pair: TLB Refill (%08h, %0h)", lg(e, 0), lg(e, 6)));
            check((lg(e, 1) == 32'hBFC0_0000 + 32'(pc_1k_miss)) && (lg(e, 2) == 32'h0090_1404), $sformatf("T17 refill: EPC, BadVAddr (%08h, %08h)", lg(e, 1), lg(e, 2)));
            check(lg(e, 3) == 32'h0090_1005, $sformatf("T17 refill: EntryHi with VPN2X = 10 (%08h)", lg(e, 3)));
            check(lg(e, 4) == (ctx | 32'h0000_4800), $sformatf("T17 refill: Context.BadVPN2 = VA[31:13] (%08h)", lg(e, 4)));
            check(rslot(77) == 32'h0055_5C04, $sformatf("T17 refilled odd page (%08h)", rslot(77)));
            check((lg(e+1, 0)[6:2] == 5'd2) && (lg(e+1, 6) == 32'h380) && (lg(e+1, 1) == 32'hBFC0_0000 + 32'(pc_1k_inval)), $sformatf("T17 invalid even page: TLBL, general vector (%08h, %0h, %08h)", lg(e+1, 0), lg(e+1, 6), lg(e+1, 1)));
            check((lg(e+2, 0)[6:2] == 5'd1) && (lg(e+2, 1) == 32'hBFC0_0000 + 32'(pc_1k_mod)) && (lg(e+2, 3) == 32'h0090_1005), $sformatf("T17 clean odd page: Mod, EntryHi (%08h, %08h, %08h)", lg(e+2, 0), lg(e+2, 1), lg(e+2, 3)));
            // T18
            check(rslot(78) == 32'h0090_0805, $sformatf("T18 TLBR: EntryHi with VPN2X (%08h)", rslot(78)));
            check(rslot(79) == elo1k(32'h0123_4400, 3'd3, 1, 1, 0), $sformatf("T18 TLBR: EntryLo0 (%08h)", rslot(79)));
            check(rslot(80) == elo1k(32'h0067_8000, 3'd2, 1, 1, 0), $sformatf("T18 TLBR: EntryLo1 (%08h)", rslot(80)));
            check(rslot(81) == 32'h0, $sformatf("T18 TLBR: PageMask 1 KB (%08h)", rslot(81)));
            check((rslot(82) == 32'd9) && (rslot(83) == 32'd10), $sformatf("T18 TLBP tells 1 KB pairs apart (%08h, %08h)", rslot(82), rslot(83)));
            check(rslot(84)[31], $sformatf("T18 TLBP miss on VPN2X (%08h)", rslot(84)));
            // T19
            check(rslot(85) == 32'h0011_17FC, $sformatf("T19 4 KB even page with ESP = 1 (%08h)", rslot(85)));
            check(rslot(86) == 32'h0022_2404, $sformatf("T19 4 KB odd page with ESP = 1 (%08h)", rslot(86)));
            check(rslot(87) == 32'h0020_2ABC, $sformatf("T19 16 KB even page with ESP = 1 (%08h)", rslot(87)));
            check(rslot(88) == 32'h0030_3FF0, $sformatf("T19 16 KB odd page with ESP = 1 (%08h)", rslot(88)));
            check(rslot(89) == 32'h0000_1800, $sformatf("T19 TLBR: PageMask 4 KB = MaskX 11 (%08h)", rslot(89)));
            check(rslot(90) == 32'h0012_3C08, $sformatf("T19 an entry written with ESP = 0 keeps its 4 KB pages (%08h)", rslot(90)));
            // T20
            check((lg(e+3, 0)[6:2] == 5'd24) && (lg(e+3, 1) == 32'hBFC0_0000 + 32'(pc_1k_mc)), $sformatf("T20 1 KB pair inside a 4 KB pair: Machine Check (%08h, %08h)", lg(e+3, 0), lg(e+3, 1)));
            // T21
            check((rslot(91) == 32'h0000_5600) && (rslot(92) == 32'h0000_5611), $sformatf("T21 fetch across a 1 KB boundary (s0 = %08h, s1 = %08h)", rslot(91), rslot(92)));
            // T22
            check(rslot(93) == 32'h00DA_DC04, $sformatf("T22 ESP = 0: 4 KB even page (%08h)", rslot(93)));
            check(rslot(94) == 32'h00BE_EC04, $sformatf("T22 ESP = 0: 4 KB odd page (%08h)", rslot(94)));
            check((rslot(95) == 32'h00A0_0005) && (rslot(96) == elo(20'h00111, 3'd3, 1, 1, 0)) && (rslot(97) == 32'h0), $sformatf("T22 ESP = 0: TLBR in the 4 KB formats (%08h, %08h, %08h)", rslot(95), rslot(96), rslot(97)));
        end

        // T23
        for (int n = 0; n < TLB_N; n++)
            check((rslot(100 + 3*n) == t23_pa(n) + 32'h24) && (rslot(101 + 3*n) == t23_pa(n) + 32'h1048)
                  && (rslot(102 + 3*n) == 32'(n)),
                  $sformatf("T23 entry %0d of %0d: both pages and TLBP (%08h, %08h, %08h)", n, TLB_N,
                            rslot(100 + 3*n), rslot(101 + 3*n), rslot(102 + 3*n)));

        $display("[mips32_1_tlb_tb] %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count == 0) $display("[mips32_1_tlb_tb] SIMULATION PASS");
        else                 $display("[mips32_1_tlb_tb] SIMULATION FAIL");
        $finish;
    end
endmodule
`default_nettype wire
