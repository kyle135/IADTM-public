// Author: Kyle D. Gilsdorf
// ============================================================================
// File:    mips32_1_address_tb.sv
// Module:  mips32_1_address_tb
// Random programs of loads and stores, run on the core built with ADDRESS_PIPE = 0 and 1
// and checked against a model in the bench. Each program is straight-line code from an
// AHB-Lite ROM at 0xBFC0_0000: LB, LBU, LH, LHU, LW, LWL, LWR, SB, SH, SW, SWL, SWR, LL, SC,
// ADDU, XORI and BEQ with a delay slot, on eight registers, so most instructions read what
// the one or two before them wrote. The addresses are in kseg1, kseg0 and eight kuseg pages
// that each program maps at random: valid, valid but clean, invalid, or in no TLB entry.
// Some are formed or loaded by the instruction before, some are misaligned, and the program
// changes a TLB entry now and then. An entry is global or belongs to an ASID, and the ASID
// changes too (MTC0 or TLBR, with no EHB behind it). A data watchpoint on some doublewords
// moves about; its access must raise Watch and not reach the bus.
// The exception handler stores EPC, Cause and BadVAddr and returns past the instruction.
// The model works the program out as it is written. Every store on the bus is compared
// (address, the word it leaves, and order), as are the registers at the end and the number
// of reads, so an access that should have faulted is seen.
// In three programs of four, interrupts come at random and so does ll_invalidate. An SC may
// then fail where the model has it succeed, but it must store exactly when it returns 1,
// and never when an ll_invalidate came between the LL's data and the SC's address phase.
//   +SEED=n picks the first program (PROGRAMS of them run)
// ============================================================================
`timescale 1ns/1ps
`default_nettype none

module mips32_1_address_env #(parameter bit PIPE = 1'b0) (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         disturb,                // interrupts and ll_invalidate at random
    input  wire [31:0]  rom [0:4095]
);
    logic        i_HSEL, i_HWRITE, d_HSEL, d_HWRITE;
    logic [1:0]  i_HTRANS, d_HTRANS;
    logic [2:0]  i_HSIZE, d_HSIZE;
    logic [3:0]  i_HPROT, d_HPROT;
    logic [31:0] i_HADDR, i_HWDATA, d_HADDR, d_HWDATA;
    logic        irq = 1'b0, inval = 1'b0;

    // Instruction ROM, no wait states
    logic        iph = 1'b0;
    logic [31:0] iadr = '0;
    always @(posedge clk) begin iph <= i_HSEL && i_HTRANS[1]; iadr <= i_HADDR; end

    // Data memory: 16 pages of 16 words, with 0-3 wait states. Read data is wrong in a wait
    // state, and an address outside the 16 pages is an error.
    logic        dph = 1'b0, dwr = 1'b0;
    logic [1:0]  dwait = '0, dsz = '0;
    logic [31:0] dadr = '0;
    logic [31:0] dmem [0:255];
    wire  [7:0]  widx = {dadr[15:12], dadr[5:2]};
    wire         d_HREADY = !(dph && (dwait != 0));
    logic [63:0] stores [$];                    // {word address, the word after it} in order
    int unsigned reads = 0, bad_adr = 0;
    logic [31:0] lanes, after;
    always_comb begin
        case (dsz)
            2'd0:    lanes = 32'h0000_00FF << {dadr[1:0], 3'b000};
            2'd1:    lanes = dadr[1] ? 32'hFFFF_0000 : 32'h0000_FFFF;
            default: lanes = 32'hFFFF_FFFF;
        endcase
        after = (dmem[widx] & ~lanes) | (d_HWDATA & lanes);
    end
    always @(posedge clk) begin
        if (!rst_n) begin
            dph <= 1'b0; dwait <= '0; reads <= 0; bad_adr <= 0;
            for (int i = 0; i < 256; i++) dmem[i] <= rom[3840 + i];
        end
        else if (d_HREADY) begin
            if (dph && dwr) begin
                dmem[widx] <= after;
                stores.push_back({dadr[31:2], 2'b00, after});
            end
            dph <= d_HSEL && d_HTRANS[1]; dwr <= d_HWRITE; dadr <= d_HADDR; dsz <= d_HSIZE[1:0];
            dwait <= ($urandom_range(1) != 0) ? 2'd0 : 2'($urandom_range(3));
            if (d_HSEL && d_HTRANS[1]) begin
                if (!d_HWRITE) reads <= reads + 1;
                if ((d_HADDR[31:16] != 16'h0010) || (d_HADDR[11:6] != '0)) bad_adr <= bad_adr + 1;
            end
        end
        else dwait <= dwait - 2'd1;
    end

    // The link as the bus and ll_invalidate show it: an SC's address phase must not come
    // after an ll_invalidate that followed the LL's data
    wire         ex_ll = u_dut.ex_valid && (u_dut.ex_instruction[31:26] == 6'h30);
    wire         ex_sc = u_dut.ex_valid && (u_dut.ex_instruction[31:26] == 6'h38);
    logic        link = 1'b0, sc_seen = 1'b0;
    int unsigned irqs = 0, stale = 0, invals = 0, inval_on_sc = 0;
    always @(posedge clk) begin
        if (!rst_n) begin irq <= 1'b0; inval <= 1'b0; link <= 1'b0; sc_seen <= 1'b0; end
        else begin
            if (u_dut.exception_req) begin irq <= 1'b0; if (irq && u_dut.exc_int) irqs <= irqs + 1; end
            else if (disturb && ($urandom_range(99) == 0)) irq <= 1'b1;
            // Mostly in the clocks where an SC is in EX, which is where it can go wrong
            inval <= disturb && ($urandom_range(ex_sc ? 3 : 99) == 0);
            if (inval) begin invals <= invals + 1; if (ex_sc && !sc_seen) inval_on_sc <= inval_on_sc + 1; end
            sc_seen <= ex_sc && (sc_seen || (d_HSEL && d_HTRANS[1] && d_HWRITE && d_HREADY));
            if (ex_sc && !sc_seen && d_HSEL && d_HTRANS[1] && d_HWRITE && d_HREADY && !link) stale <= stale + 1;
            if (inval)                                             link <= 1'b0;
            else if (ex_ll && dph && !dwr && d_HREADY)             link <= 1'b1;
        end
    end

    mips32_1 #(.A(32), .D(32), .O(5), .FPU_ENABLE(1'b0), .ADDRESS_PIPE(PIPE)) u_dut (
        .i_clk(clk), .i_rst_n(rst_n), .ll_invalidate(inval),
        .i_HSEL(i_HSEL), .i_HWRITE(i_HWRITE), .i_HTRANS(i_HTRANS), .i_HSIZE(i_HSIZE),
        .i_HPROT(i_HPROT), .i_HADDR(i_HADDR), .i_HWDATA(i_HWDATA),
        .i_HRDATA(iph ? rom[iadr[13:2]] : 32'h0), .i_HREADY(1'b1), .i_HRESP(1'b0),
        .d_HSEL(d_HSEL), .d_HWRITE(d_HWRITE), .d_HTRANS(d_HTRANS), .d_HSIZE(d_HSIZE),
        .d_HPROT(d_HPROT), .d_HADDR(d_HADDR), .d_HWDATA(d_HWDATA), .d_HWSTRB(),
        .d_HRDATA((dph && d_HREADY) ? dmem[widx] : 32'hDEAD_BEEF), .d_HREADY(d_HREADY), .d_HRESP(1'b0),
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

module mips32_1_address_tb;
    localparam int PROGRAMS = 40;               // programs per run
    localparam int LENGTH   = 1200;             // random steps in each
    localparam int LOG      = 8'hF0;            // the word the handler and the SC results go to
    localparam int KINDS    = 22;

    logic clk = 1'b0, rst_n = 1'b0, disturb = 1'b0;
    always #5 clk = ~clk;

    logic [31:0] rom [0:4095];                  // its last 256 words are the data memory at reset
    mips32_1_address_env #(.PIPE(1'b0)) u_one (.clk, .rst_n, .disturb, .rom);
    mips32_1_address_env #(.PIPE(1'b1)) u_two (.clk, .rst_n, .disturb, .rom);

    //-------------------------------------------------------------------------
    // The model: registers $8-$15 (index 0-7), the data memory, the pages and the link
    //-------------------------------------------------------------------------
    typedef enum {STORE, SC_STORE, SC_RESULT} want_t;
    typedef enum {VALID, CLEAN, INVALID, MISSING} page_t;
    typedef struct {want_t kind; logic [31:0] adr; logic [31:0] dat;} item_t;
    logic [31:0] g [0:7];
    logic [31:0] mem [0:255];
    item_t       want [$];
    page_t       state [0:7];
    int          frame [0:7];                   // physical page of each virtual page
    logic        global_e [0:2];                // each entry's G bit and ASID
    logic [7:0]  asid_e [0:2], asid;            // and EntryHi's
    logic [31:0] watchlo, watchhi, bad;         // the watchpoint, and BadVAddr
    logic        link;
    logic [7:0]  link_adr;
    int          pc;                            // next ROM word
    int          errors = 0, kinds [0:KINDS-1], codes [0:31];

    function automatic logic [31:0] r_type(input logic [5:0] op, input int rs, rt, rd, input logic [5:0] fn);
        return {op, 5'(rs), 5'(rt), 5'(rd), 5'd0, fn};
    endfunction
    function automatic logic [31:0] i_type(input logic [5:0] op, input int rs, rt, input logic [15:0] im);
        return {op, 5'(rs), 5'(rt), im};
    endfunction
    function automatic logic [31:0] cp0(input logic [4:0] op, input int rt, rd);   // MFC0 = 0, MTC0 = 4
        return {6'h10, op, 5'(rt), 5'(rd), 11'd0};
    endfunction
    task automatic put(input logic [31:0] w); rom[pc] = w; pc++; endtask
    task automatic li(input int rt, input logic [31:0] v);
        put(i_type(6'h0F, 0, rt, v[31:16])); put(i_type(6'h0D, rt, rt, v[15:0]));
    endtask
    function automatic logic [31:0] phys(input int w); return 32'h0010_0000 | {16'h0, 4'(w >> 4), 6'h0, 4'(w), 2'b00}; endfunction
    task automatic store(input int w, input logic [31:0] v, input want_t kind = STORE);
        mem[w] = v; want.push_back('{kind, phys(w), v}); link = 1'b0;
    endtask

    // Entry n of the TLB maps virtual pages 2n and 2n+1; an entry left out is never written.
    // A changed entry must not be one that an earlier program state still duplicates.
    task automatic map(input int n);
        logic [31:0] lo [0:1];
        for (int i = 0; i < 2; i++)
            lo[i] = {6'h0, 20'(20'h00100 + frame[2*n+i]), 3'd2, state[2*n+i] == VALID, state[2*n+i] != INVALID, global_e[n]};
        li(24, 32'(n));               put(cp0(5'h04, 24, 0));           // Index
        li(24, 32'(n << 13) | 32'(asid_e[n])); put(cp0(5'h04, 24, 10)); // EntryHi
        li(24, lo[0]);                put(cp0(5'h04, 24, 2));
        li(24, lo[1]);                put(cp0(5'h04, 24, 3));
        put(32'h0000_00C0);           put(32'h4200_0002);               // EHB, TLBWI
        if ($urandom_range(1)) put(32'h0000_00C0);                      // EHB
        asid = asid_e[n];
    endtask
    function automatic logic [7:0] some_asid();                         // three, two of them one bit apart
        case ($urandom_range(2)) 0: return 8'h15; 1: return 8'h95; default: return 8'hEA; endcase
    endfunction
    function automatic page_t reach(input int page);                    // a kuseg page as the ASID sees it
        if ((page < 6) && !global_e[page >> 1] && (asid_e[page >> 1] != asid)) return MISSING;
        return state[page];
    endfunction
    function automatic bit watched(input bit wr, input logic [31:0] va);
        return (wr ? watchlo[0] : watchlo[1]) && (((va ^ watchlo) & ~(watchhi & 32'hFF8) & 32'hFFFF_FFF8) == 0)
               && (watchhi[30] || (watchhi[23:16] == asid));
    endfunction
    task automatic pages(input int n);          // what entry n will map
        global_e[n] = 1'($urandom_range(1)); asid_e[n] = some_asid();
        for (int i = 0; i < 2; i++) begin
            case ($urandom_range(5))
                0:       state[2*n+i] = CLEAN;
                1:       state[2*n+i] = INVALID;
                default: state[2*n+i] = VALID;
            endcase
            frame[2*n+i] = $urandom_range(14);
        end
    endtask

    // A virtual address: its base register and offset, and the word it reaches
    task automatic address(input logic [5:0] low, output int base, output int ofs, output logic [31:0] va,
                           output int w, output page_t st);
        int seg = $urandom_range(5), page;
        page = $urandom_range(7);
        base = (seg == 0) ? 16 : (seg == 1) ? 17 : 18;                  // kseg1, kseg0, else kuseg
        va   = (seg == 0) ? 32'hA010_0000 : (seg == 1) ? 32'h8010_0000 : 32'h0;
        ofs  = (page << 12) | 32'(low);
        va   = va + 32'(ofs);
        w    = (((seg < 2) ? page : frame[page]) << 4) | 32'(low[5:2]);
        st   = (seg < 2) ? VALID : reach(page);
        // The base may come from the instruction before: formed by it or loaded by it
        case ($urandom_range(3))
            0: begin put(i_type(6'h09, base, 19, 16'(ofs))); base = 19; ofs = 0; end    // ADDIU
            1: begin                                    // SW and LW of the base register
                put(i_type(6'h2B, 21, base, 16'd4));
                store(LOG+1, va - 32'(ofs));
                put(i_type(6'h23, 21, 19, 16'd4)); base = 19;
            end
            default: ;
        endcase
    endtask

    // An exception at the instruction just written: what the handler stores
    task automatic fault(input int code, input logic [31:0] va);
        codes[code]++;
        store(LOG,   32'hBFC0_0000 + 32'((pc-1)*4));
        store(LOG+2, 32'(code << 2));
        if (code != 23) bad = va;                                       // Watch leaves BadVAddr
        store(LOG+3, bad);
        link = 1'b0;
    endtask
    // 0, or the exception that an access makes
    function automatic int access(input bit wr, input bit misaligned, input page_t st);
        if (misaligned)     return wr ? 5 : 4;
        if (st == MISSING)  return wr ? 3 : 2;
        if (st == INVALID)  return wr ? 3 : 2;
        if (wr && (st == CLEAN)) return 1;
        return 0;
    endfunction

    // One random step, written to the ROM and worked out in the model. In a delay slot
    // (slot) it is one instruction that does not fault.
    task automatic one(input bit slot);
        int s = $urandom_range(7), t = $urandom_range(7), d = $urandom_range(7);
        int k = slot ? $urandom_range(1) : $urandom_range(KINDS-1);
        int base, ofs, w, code, sh;
        logic [31:0] va, v, m;
        logic [5:0]  low;
        logic [5:0]  op;
        logic [1:0]  b;
        page_t       st;
        bit          wr, mis;
        kinds[k]++;
        low = 6'($urandom_range(59));                                   // word 15 is for LL and SC
        case (k)
            0: begin put(r_type(6'h00, s+8, t+8, d+8, 6'h21)); g[d] = g[s] + g[t]; end          // ADDU
            1: begin put(i_type(6'h0E, s+8, d+8, 16'(low))); g[d] = g[s] ^ 32'(low); end        // XORI
            2: begin                                                    // BEQ over one word
                bit taken = (g[s] == g[t]);
                put(i_type(6'h04, s+8, t+8, 16'd2));
                one(1'b1);
                if (taken) put(i_type(6'h2B, 21, t+8, 16'd16));         // a store on the wrong path
                else       one(1'b1);
            end
            3: begin                                                    // a TLB entry changes
                int n = $urandom_range(2);
                pages(n); map(n);
            end
            4: begin int r = $urandom_range(7); g[r] = $urandom(); li(r+8, g[r]); end
            20: begin                                                   // the watchpoint moves
                logic [31:0] seg;
                int          clear;
                case ($urandom_range(3)) 0: seg = 32'hA010_0000; 1: seg = 32'h8010_0000; default: seg = 32'h0; endcase
                watchhi = {1'b0, $urandom_range(3) != 0, 6'h0, some_asid(), 4'h0,
                           ($urandom_range(3) != 0) ? 6'h3F : 6'h0, 6'($urandom_range(63) << 3)};
                watchlo = seg | 32'($urandom_range(7) << 12) | 32'($urandom_range(7) << 3) | 32'($urandom_range(3));
                // One address bit is compared and is 0, which leaves out the words of LL and SC
                clear = $urandom_range(5, 3); watchhi[clear] = 1'b0; watchlo[clear] = 1'b0;
                li(24, watchhi); put(cp0(5'h04, 24, 19));
                li(24, watchlo); put(cp0(5'h04, 24, 18));
            end
            21: begin                                                   // the ASID changes
                if ($urandom_range(3) == 0) begin                       // by TLBR
                    int n = $urandom_range(2);
                    li(24, 32'(n)); put(cp0(5'h04, 24, 0));
                    put(32'h0000_00C0); put(32'h4200_0001);
                    asid = asid_e[n];
                end else begin
                    asid = some_asid();
                    li(24, 32'($urandom_range(7) << 13) | 32'(asid)); put(cp0(5'h04, 24, 10));
                end
            end
            18, 19: begin                                               // LL, a few steps, SC
                int  p = $urandom_range(14);
                bit  seg = 1'($urandom_range(1));
                logic [31:0] unit = seg ? 32'hA010_003C : 32'h8010_003C;
                // LL through kseg0 or kseg1; its value is the model's only if every SC is
                li(20, unit + 32'(p << 12));
                put(i_type(6'h30, 20, 24, 16'd0)); link = 1'b1; link_adr = 8'((p << 4) | 15);
                if ($urandom_range(2) == 0) one(1'b0);
                else repeat ($urandom_range(2)) one(1'b1);
                // SC to the same word through some page that maps it, or to another
                w = (p << 4) | 15; va = 32'h8010_003C + 32'(p << 12); st = VALID;
                if ($urandom_range(3) != 0) begin
                    int q = $urandom_range(7);
                    if (frame[q] != p) for (int i = 0; i < 8; i++) if (frame[i] == p) q = i;
                    if ((frame[q] == p) || ($urandom_range(3) == 0)) begin
                        va = 32'h3C + 32'(q << 12); w = (frame[q] << 4) | 15; st = reach(q);
                    end
                end
                mis = ($urandom_range(15) == 0);
                va  = va + 32'(mis);
                li(20, va);
                put(r_type(6'h00, s+8, 0, 25, 6'h21));                  // ADDU $25, $s, $0
                put(i_type(6'h38, 20, 25, 16'd0));
                code = access(1'b1, mis, st);
                if (code != 0) begin
                    fault(code, va);                                    // the register keeps its value
                    put(i_type(6'h2B, 21, 25, 16'd16)); store(LOG+4, g[s]);
                end else begin
                    bit ok = link && (link_adr == 8'(w));
                    if (ok) store(w, g[s], SC_STORE);
                    put(i_type(6'h2B, 21, 25, 16'd16)); store(LOG+4, 32'(ok), SC_RESULT);
                end
            end
            default: begin                                              // the other loads and stores
                case (k)
                    5:  op = 6'h20;  6:  op = 6'h24;  7:  op = 6'h21;  8:  op = 6'h25;  // LB LBU LH LHU
                    9, 10: op = 6'h23; 11: op = 6'h22; 12: op = 6'h26;                  // LW LWL LWR
                    13: op = 6'h28;  14: op = 6'h29;  15: op = 6'h2B;                   // SB SH SW
                    16: op = 6'h2A;  default: op = 6'h2E;                               // SWL SWR
                endcase
                if ($urandom_range(15) != 0) begin                      // seldom misaligned
                    if (op inside {6'h21, 6'h25, 6'h29}) low[0]   = 1'b0;
                    if (op inside {6'h23, 6'h2B})        low[1:0] = 2'b00;
                end
                wr  = op[3];
                mis = ((op inside {6'h21, 6'h25, 6'h29}) && low[0]) || ((op inside {6'h23, 6'h2B}) && (low[1:0] != 0));
                address(low, base, ofs, va, w, st);
                put(i_type(op, base, t+8, 16'(ofs)));
                code = watched(wr, va) ? 23 : access(wr, mis, st);
                if (code != 0) fault(code, va);
                else begin
                    b = low[1:0]; sh = 8*b; m = mem[w]; v = g[t];
                    case (op)
                        6'h20: g[t] = 32'(signed'(8'(m >> sh)));
                        6'h24: g[t] = 32'(8'(m >> sh));
                        6'h21: g[t] = 32'(signed'(16'(m >> sh)));
                        6'h25: g[t] = 32'(16'(m >> sh));
                        6'h23: g[t] = m;
                        6'h22: g[t] = (m << (24-sh)) | (v & ~(32'hFFFF_FFFF << (24-sh)));
                        6'h26: g[t] = (m >> sh) | (v & ~(32'hFFFF_FFFF >> sh));
                        6'h28: store(w, (m & ~(32'hFF << sh)) | ((v & 32'hFF) << sh));
                        6'h29: store(w, (m & ~(32'hFFFF << sh)) | ((v & 32'hFFFF) << sh));
                        6'h2B: store(w, v);
                        6'h2A: begin                                    // SWL: bytes 0 to b
                            m = (m & ~(32'hFFFF_FFFF >> (24-sh))) | (v >> (24-sh));
                            if (b == 2) store(w, (mem[w] & 32'hFFFF_0000) | (m & 32'h0000_FFFF));   // two beats
                            store(w, m);
                        end
                        default: begin                                  // SWR: bytes b to 3
                            m = (m & ~(32'hFFFF_FFFF << sh)) | (v << sh);
                            if (b == 1) store(w, (mem[w] & 32'hFFFF_00FF) | (m & 32'h0000_FF00));
                            store(w, m);
                        end
                    endcase
                end
            end
        endcase
    endtask

    task automatic build();
        pc = 0;
        for (int i = 0; i < 4096; i++) rom[i] = 32'h0;
        want.delete(); link = 1'b0; asid = 8'h0; bad = 32'h0; watchlo = 32'h0; watchhi = 32'h0;
        for (int i = 0; i < 256; i++) begin mem[i] = $urandom(); rom[3840 + i] = mem[i]; end
        li(16, 32'hA010_0000);                                          // kseg1
        li(17, 32'h8010_0000);                                          // kseg0
        li(18, 32'h0000_0000);                                          // kuseg
        li(21, 32'hA010_F000);                                          // the log
        li(26, 32'h0040_0400); put(cp0(5'h04, 26, 12));                 // Status: BEV, IM2, ERL = EXL = 0
        put(cp0(5'h04, 0, 5));                                          // PageMask: 4 KB
        put({6'h02, 26'h3F0_0100}); put(32'h0);                         // J over the vectors
        if (pc > 32'h80) $fatal(1, "the set-up runs into the refill vector");
        pc = 32'h80;                                                    // 0xBFC0_0200, TLB refill
        put({6'h02, 26'h3F0_00E0}); put(32'h0);
        pc = 32'hE0;                                                    // 0xBFC0_0380, the general vector
        put(cp0(5'h00, 27, 13)); put(i_type(6'h0C, 27, 27, 16'h007C));  // k1 = ExcCode
        put(i_type(6'h04, 27, 0, 16'd9)); put(cp0(5'h00, 26, 14));      // an interrupt: ERET
        put(i_type(6'h2B, 21, 26, 16'd0));                              // EPC, Cause and BadVAddr
        put(i_type(6'h2B, 21, 27, 16'd8));
        put(cp0(5'h00, 27, 8)); put(i_type(6'h2B, 21, 27, 16'd12));
        put(i_type(6'h09, 26, 26, 16'd4)); put(cp0(5'h04, 26, 14));     // past the instruction
        put(32'h0000_00C0); put(32'h0);
        put(32'h4200_0018);
        pc = 32'h100;
        // Entries 3-15 match nothing the program uses (VPN2 = 16 + n)
        for (int n = 3; n < 16; n++) begin
            li(24, 32'(n));               put(cp0(5'h04, 24, 0));
            li(24, 32'((16 + n) << 13));  put(cp0(5'h04, 24, 10));
            put(cp0(5'h04, 0, 2)); put(cp0(5'h04, 0, 3)); put(32'h0000_00C0); put(32'h4200_0002);
        end
        for (int n = 0; n < 3; n++) begin pages(n); map(n); end
        state[6] = MISSING; state[7] = MISSING; frame[6] = 0; frame[7] = 0;
        for (int i = 0; i < 8; i++) begin g[i] = $urandom(); li(i+8, g[i]); end
        li(26, 32'h0040_0401); put(cp0(5'h04, 26, 12));                 // ... and IE
        for (int i = 0; (i < LENGTH) && (pc < 3700); i++) one(1'b0);
        for (int i = 0; i < 8; i++) begin                               // every register to memory
            put(i_type(6'h2B, 21, i+8, 16'(16 + i*4))); store(LOG+4+i, g[i]);
        end
        put(i_type(6'h2B, 21, 0, 16'd60)); store(LOG+15, 32'd0);        // the end mark
        put(32'h1000_FFFF); put(32'h0);
        if (pc > 3840) $fatal(1, "the program runs into the data");
    endtask

    int sc_ok [0:1], sc_lost [0:1];             // SCs that stored, and that the model had storing but did not
    task automatic compare(input int core, input bit loose, ref logic [63:0] got [$]);
        int  n = 0;
        bit  ok = 1'b0;
        logic [31:0] v;
        foreach (want[i]) begin
            v = want[i].dat;
            if (want[i].kind == SC_STORE) begin
                ok = (n < got.size()) && (got[n] == {want[i].adr, v});
                if (!ok && loose) begin sc_lost[core]++; continue; end  // its result must be 0
                sc_ok[core]++;
            end
            else if (want[i].kind == SC_RESULT) begin v = 32'(ok); ok = 1'b0; end
            if ((n >= got.size()) || (got[n] != {want[i].adr, v})) begin
                errors++;
                if (n >= got.size()) $display("[FAIL] ADDRESS_PIPE = %0d: only %0d stores", core, n);
                else $display("[FAIL] ADDRESS_PIPE = %0d: store %0d is %h to %h, expected %h to %h", core, n,
                              got[n][31:0], got[n][63:32], v, want[i].adr);
                return;                                                 // the rest follow from it
            end
            n++;
        end
        if (got.size() != n) begin
            errors++; $display("[FAIL] ADDRESS_PIPE = %0d: %0d stores, %0d expected", core, got.size(), n);
        end
    endtask

    int seed = 1, total = 0;
    logic [31:0] sum = '0;                      // of the programs, to tell seeds apart
    logic [31:0] endmark = 32'h0010_F03C;
    initial begin
        void'($value$plusargs("SEED=%d", seed));
        process::self().srandom(seed);
        for (int p = 0; p < PROGRAMS; p++) begin
            build();
            foreach (rom[i]) sum = {sum[30:0], sum[31]} ^ rom[i];
            rst_n = 1'b0; disturb = 1'b0;
            repeat (5) @(negedge clk);
            u_one.stores.delete(); u_two.stores.delete();
            rst_n = 1'b1;
            disturb = (p % 4) != 0;                                     // every fourth program without
            fork
                wait ((u_one.stores.size() > 0) && (u_two.stores.size() > 0)
                      && (u_one.stores[$][63:32] == endmark) && (u_two.stores[$][63:32] == endmark));
                repeat (100000) @(posedge clk);
            join_any
            disable fork;
            repeat (20) @(negedge clk);
            compare(0, disturb, u_one.stores);
            compare(1, disturb, u_two.stores);
            if (u_one.reads != u_two.reads) begin
                errors++; $display("[FAIL] program %0d: %0d and %0d reads", p, u_one.reads, u_two.reads);
            end
            if ((u_one.bad_adr != 0) || (u_two.bad_adr != 0)) begin
                errors++; $display("[FAIL] program %0d: accesses outside the memory: %0d and %0d", p, u_one.bad_adr, u_two.bad_adr);
            end
            total += want.size();
        end
        if ((u_one.stale != 0) || (u_two.stale != 0)) begin
            errors++; $display("[FAIL] SCs that stored after an ll_invalidate: %0d and %0d", u_one.stale, u_two.stale);
        end
        for (int k = 0; k < KINDS; k++) if (kinds[k] == 0) begin
            errors++; $display("[FAIL] step kind %0d never ran", k);
        end
        for (int c = 1; c < 6; c++) if (codes[c] == 0) begin
            errors++; $display("[FAIL] exception code %0d never came", c);
        end
        if (codes[23] == 0) begin errors++; $display("[FAIL] Watch never came"); end
        if ((u_two.inval_on_sc == 0) || (sc_lost[1] == 0) || (u_two.irqs == 0)) begin
            errors++; $display("[FAIL] no interrupt, or no ll_invalidate on an SC");
        end
        $display("Programs %h: %0d stores checked on each core; exceptions Mod %0d, TLBL %0d, TLBS %0d, AdEL %0d, AdES %0d, Watch %0d",
                 sum, total, codes[1], codes[2], codes[3], codes[4], codes[5], codes[23]);
        $display("SCs that stored %0d and %0d, lost to a disturbance %0d and %0d; interrupts %0d and %0d",
                 sc_ok[0], sc_ok[1], sc_lost[0], sc_lost[1], u_one.irqs, u_two.irqs);
        if (errors == 0) $display("[TEST] SIMULATION PASS");
        else $fatal(1, "mips32_1_address_tb: %0d errors", errors);
        $finish;
    end
endmodule
`default_nettype wire
