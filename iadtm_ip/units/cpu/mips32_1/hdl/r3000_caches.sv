//---------------------------------------------------------------------------------------
// Licensing:       Copyright (c) 2026 Kyle D. Gilsdorf (It's All Digital To Me).
//                  SPDX-License-Identifier: CERN-OHL-P-2.0
//
// Company:         It's All Digital To Me
// Author:          Kyle D. Gilsdorf
// Module Name:     r3000_caches
// Description:     The R2000/R3000's instruction and data caches, for mips32_1 with
//                  R3000A = 1 and R3K_CACHES = 1. It sits between the core's two AHB-Lite
//                  masters and the memory system.
//
//                  Both caches are direct mapped with one-word lines, physically tagged,
//                  with byte parity on the data and one parity bit on the tag. The data
//                  cache is write-through:
//                    * a cached load that misses reads one word and keeps it;
//                    * a cached word store writes the cache and memory;
//                    * a cached partial store updates the word only if it hits (the
//                      R3000), or with R2000 = 1 invalidates the line it selects, so the
//                      next load reads memory (the SGI IP4 PROM's cache test needs this).
//                  An access that ends in a bus error leaves nothing valid behind.
//
//                  SR.IsC (i_isolate): loads and stores stay in the cache, with
//                  ISOLATE_UNCACHED = 1 those of uncached addresses too (the SGI IP4 PROM
//                  flushes a kseg1 buffer that way); with 0 uncached ones reach memory as ever
//                  (the IP7 PROM's stack is in kseg1 meanwhile). An isolated load returns the
//                  word its index selects, hit or not, and SR.CM says which; a word store
//                  writes data and tag; a partial store invalidates the line.
//                  SR.SwC (i_swap): the two caches change places, for fetches too. A swap
//                  waits until both ports are idle.
//                  SR.PZ (i_pz): parity bits are written as zero. A hit with bad parity is
//                  reported on o_perr (SR.PE) and read again from memory; an isolated load
//                  returns the word as it is.
//
//                  The instruction cache is four banks, so the core's line port can take
//                  four words at once and cached code runs an instruction a clock. A line
//                  port lookup with bad parity counts as a miss; the word is then looked up
//                  alone, which reports it. A refill is the fetch unit's: up to four words.
//
//                  Nothing snoops: software keeps the caches coherent, as on the R3000.
//                  Reset does not clear the caches; an FPGA configures them invalid.
//
//                  The master must not overlap transfers, and must hold HWDATA and HWSTRB
//                  through the data phase (mips32_1 does, with POSTED_STORES = 0). HRESP is
//                  sampled with HREADY and returned to the core the same way.
//
// Reference:       IDT 79R3081 manual (SR); G. Kane, MIPS RISC Architecture (R2000 caches);
//                  computer/sgi_iris_4d340/tools/ip7sim.py, which runs the SGI PROMs.
//
// Dependencies:    None
//---------------------------------------------------------------------------------------
`default_nettype none
module r3000_caches
#(  //---------------------------------//------------------------------------------------
    parameter int ICACHE_KB = 64,      // Instruction cache size, a power of 2 from 4
    parameter int DCACHE_KB = 32,      // Data cache size, a power of 2 from 4
    parameter bit R2000     = 1'b0,    // 1: a cached partial store invalidates the line
    parameter bit ISOLATE_UNCACHED = 1'b1 // 1: SR.IsC keeps uncached accesses in the cache too
)  (//---------------------------------//------------------------------------------------
    input  wire          i_clk,        // Core clock
    input  wire          i_rst_n,      // Asynchronous reset, active low (cache contents stay)
    //---------------------------------//------------------------------------------------
    // Core: status                    // (mips32_1's o_cache_* and i_cache_*)
    //---------------------------------//------------------------------------------------
    input  wire          i_isolate,    // SR.IsC
    input  wire          i_swap,       // SR.SwC
    input  wire          i_pz,         // SR.PZ
    output logic         o_cm_we,      // A load looked its cache up...
    output logic         o_cm,         // ...and missed
    output logic         o_perr,       // Parity error
    //---------------------------------//------------------------------------------------
    // Core: line port                 //
    //---------------------------------//------------------------------------------------
    input  wire          i_iline_req,
    input  wire  [ 31:0] i_iline_addr,
    input  wire          i_iline_cacheable,
    output logic         o_iline_hit,
    output logic [127:0] o_iline_data,
    //---------------------------------//------------------------------------------------
    // Core: fetches                   //
    //---------------------------------//------------------------------------------------
    input  wire          i_i_hsel,
    input  wire  [  1:0] i_i_htrans,
    input  wire  [  3:0] i_i_hprot,
    input  wire  [ 31:0] i_i_haddr,
    output logic [ 31:0] o_i_hrdata,
    output logic         o_i_hready,
    output logic         o_i_hresp,
    //---------------------------------//------------------------------------------------
    // Core: loads and stores          //
    //---------------------------------//------------------------------------------------
    input  wire          i_d_hsel,
    input  wire          i_d_hwrite,
    input  wire  [  1:0] i_d_htrans,
    input  wire  [  2:0] i_d_hsize,
    input  wire  [  3:0] i_d_hprot,
    input  wire  [ 31:0] i_d_haddr,
    input  wire  [ 31:0] i_d_hwdata,
    input  wire  [  3:0] i_d_hwstrb,
    output logic [ 31:0] o_d_hrdata,
    output logic         o_d_hready,
    output logic         o_d_hresp,
    //---------------------------------//------------------------------------------------
    // Memory: fetches                 // Single NONSEQ word reads
    //---------------------------------//------------------------------------------------
    output logic         o_mi_hsel,
    output logic [  1:0] o_mi_htrans,
    output logic [  2:0] o_mi_hsize,
    output logic [  3:0] o_mi_hprot,
    output logic [ 31:0] o_mi_haddr,
    input  wire  [ 31:0] i_mi_hrdata,
    input  wire          i_mi_hready,
    input  wire          i_mi_hresp,
    //---------------------------------//------------------------------------------------
    // Memory: loads and stores        // Single NONSEQ transfers
    //---------------------------------//------------------------------------------------
    output logic         o_md_hsel,
    output logic         o_md_hwrite,
    output logic [  1:0] o_md_htrans,
    output logic [  2:0] o_md_hsize,
    output logic [  3:0] o_md_hprot,
    output logic [ 31:0] o_md_haddr,
    output logic [ 31:0] o_md_hwdata,
    output logic [  3:0] o_md_hwstrb,
    input  wire  [ 31:0] i_md_hrdata,
    input  wire          i_md_hready,
    input  wire          i_md_hresp
);

    localparam int IW = $clog2(ICACHE_KB) + 8;      // Word index bits
    localparam int DW = $clog2(DCACHE_KB) + 8;
    localparam int IT = 30 - IW;                    // Tag bits
    localparam int DT = 30 - DW;

    typedef enum logic [1:0] {S_IDLE, S_LOOK, S_ADDR, S_DATA} state_t;

    function automatic logic [3:0] byte_parity(input logic [31:0] d);
        return {^d[31:24], ^d[23:16], ^d[15:8], ^d[7:0]};
    endfunction

    //-----------------------------------------------------------------------------------
    // Ports: F (fetches) and D (loads and stores)
    //-----------------------------------------------------------------------------------
    state_t       r_fs, r_ds;
    logic [31:2]  r_fa;                 // F: word address
    logic         r_fc;                 // F: cacheable
    logic         r_lp;                 // F: the line port answers this cycle
    logic [31:4]  r_lpa;                // ...for this line
    logic [31:0]  r_da;                 // D: address
    logic         r_dwr, r_dc, r_diso;  // D: store; cacheable; isolated
    logic [ 2:0]  r_dsz;                // D: HSIZE
    logic         r_dhit;               // D: a partial store hit...
    logic [31:0]  r_dold;               // ...this word
    logic         r_swap;               // The caches are swapped

    wire w_swap_ok = (r_swap == i_swap);
    wire w_f_take  = (r_fs == S_IDLE) && w_swap_ok && i_i_hsel && i_i_htrans[1];
    wire w_d_take  = (r_ds == S_IDLE) && w_swap_ok && i_d_hsel && i_d_htrans[1];

    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)                                              r_swap <= 1'b0;
        else if ((r_fs == S_IDLE) && (r_ds == S_IDLE) && !r_lp)    r_swap <= i_swap;

    //-----------------------------------------------------------------------------------
    // Cache arrays. One read and one write port each. The I-cache's four banks are the
    // words of a 16-byte line. The port that owns a cache reads it as it takes an access;
    // the word is out in S_LOOK (or when the line port answers).
    //-----------------------------------------------------------------------------------
    // The core never has a line lookup and an address phase at once, and a read nobody asked for
    // does no harm. So the address phase chooses, not i_iline_req: that waits for the core's
    // exceptions, too late in the clock to go through this multiplexer as well.
    wire  [31:2] w_f_ra = i_i_htrans[1] ? i_i_haddr[31:2] : i_iline_addr[31:2];
    wire  [31:2] w_i_ra = r_swap ? i_d_haddr[31:2] : w_f_ra;
    wire  [31:2] w_d_ra = r_swap ? w_f_ra : i_d_haddr[31:2];

    logic        f_we, d_we;            // Write the port's cache...
    logic        f_wv, d_wv;            // ...valid (or invalidate)
    logic [31:0] f_wd, d_wd;            // ...with this word
    wire         w_i_we = r_swap ? d_we : f_we;
    wire         w_i_wv = r_swap ? d_wv : f_wv;
    wire  [31:0] w_i_wd = r_swap ? d_wd : f_wd;
    wire  [31:2] w_i_wa = r_swap ? r_da[31:2] : r_fa;
    wire         w_d_we = r_swap ? f_we : d_we;
    wire         w_d_wv = r_swap ? f_wv : d_wv;
    wire  [31:0] w_d_wd = r_swap ? f_wd : d_wd;
    wire  [31:2] w_d_wa = r_swap ? r_fa : r_da[31:2];

    wire  [35:0]   w_iq  [0:3];         // {byte parity, word}
    wire  [IT+1:0] w_itq [0:3];         // {parity, valid, tag}
    wire  [35:0]   w_dq;
    wire  [DT+1:0] w_dtq;

    wire  [IT:0] w_itag = {w_i_wv, w_i_wa[31:IW+2]};
    wire  [DT:0] w_dtag = {w_d_wv, w_d_wa[31:DW+2]};
    genvar b;
    generate for (b = 0; b < 4; b = b + 1) begin : g_bank
        wire w_we = w_i_we && (w_i_wa[3:2] == 2'(b));
        r3000_cache_ram #(.AW(IW-2), .W(36)) u_data (
            .i_clk(i_clk), .i_we(w_we), .i_wa(w_i_wa[IW+1:4]),
            .i_wd({i_pz ? 4'd0 : byte_parity(w_i_wd), w_i_wd}),
            .i_ra(w_i_ra[IW+1:4]), .o_rd(w_iq[b]));
        r3000_cache_ram #(.AW(IW-2), .W(IT+2)) u_tag (
            .i_clk(i_clk), .i_we(w_we), .i_wa(w_i_wa[IW+1:4]),
            .i_wd({!i_pz && ^w_itag, w_itag}),
            .i_ra(w_i_ra[IW+1:4]), .o_rd(w_itq[b]));
    end endgenerate
    r3000_cache_ram #(.AW(DW), .W(36)) u_ddata (
        .i_clk(i_clk), .i_we(w_d_we), .i_wa(w_d_wa[DW+1:2]),
        .i_wd({i_pz ? 4'd0 : byte_parity(w_d_wd), w_d_wd}),
        .i_ra(w_d_ra[DW+1:2]), .o_rd(w_dq));
    r3000_cache_ram #(.AW(DW), .W(DT+2)) u_dtag (
        .i_clk(i_clk), .i_we(w_d_we), .i_wa(w_d_wa[DW+1:2]),
        .i_wd({!i_pz && ^w_dtag, w_dtag}),
        .i_ra(w_d_ra[DW+1:2]), .o_rd(w_dtq));

    //-----------------------------------------------------------------------------------
    // Lookup, one per cache: the address is the owning port's
    //-----------------------------------------------------------------------------------
    wire  [31:2] w_i_la = r_swap ? r_da[31:2] : r_fa;
    wire  [31:2] w_d_la = r_swap ? r_fa : r_da[31:2];
    wire  [35:0] w_iw   = w_iq[w_i_la[3:2]];
    wire  [IT+1:0] w_it = w_itq[w_i_la[3:2]];
    wire  w_i_match = w_it[IT] && (w_it[IT-1:0] == w_i_la[31:IW+2]);
    wire  w_i_bad   = (^w_it) || (byte_parity(w_iw[31:0]) != w_iw[35:32]);
    wire  w_d_match = w_dtq[DT] && (w_dtq[DT-1:0] == w_d_la[31:DW+2]);
    wire  w_d_bad   = (^w_dtq) || (byte_parity(w_dq[31:0]) != w_dq[35:32]);

    wire  [31:0] w_f_word  = r_swap ? w_dq[31:0] : w_iw[31:0];
    wire         w_f_match = r_swap ? w_d_match  : w_i_match;
    wire         w_f_bad   = r_swap ? w_d_bad    : w_i_bad;
    wire  [31:0] w_l_word  = r_swap ? w_iw[31:0] : w_dq[31:0];
    wire         w_l_match = r_swap ? w_i_match  : w_d_match;
    wire         w_l_bad   = r_swap ? w_i_bad    : w_d_bad;

    // Line port: all four words, from the I-cache only (not while the caches are swapped)
    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_lp  <= 1'b0;
            r_lpa <= '0;
        end else begin
            r_lp  <= i_iline_req && i_iline_cacheable && w_swap_ok && !r_swap;
            r_lpa <= i_iline_addr[31:4];
        end
    always_comb begin
        o_iline_hit = r_lp;
        for (int b = 0; b < 4; b++) begin
            o_iline_data[b*32 +: 32] = w_iq[b][31:0];
            if (!w_itq[b][IT] || (w_itq[b][IT-1:0] != r_lpa[31:IW+2]) || (^w_itq[b])
                || (byte_parity(w_iq[b][31:0]) != w_iq[b][35:32]))
                o_iline_hit = 1'b0;
        end
    end

    //-----------------------------------------------------------------------------------
    // Fetches
    //-----------------------------------------------------------------------------------
    wire w_f_hit  = (r_fs == S_LOOK) && w_f_match && !w_f_bad;
    wire w_f_done = (r_fs == S_DATA) && i_mi_hready;

    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_fs <= S_IDLE;
            r_fa <= '0;
            r_fc <= 1'b0;
        end else case (r_fs)
            S_IDLE: if (w_f_take) begin
                r_fa <= i_i_haddr[31:2];
                r_fc <= i_i_hprot[3];
                r_fs <= i_i_hprot[3] ? S_LOOK : S_ADDR;
            end
            S_LOOK:  r_fs <= w_f_hit ? S_IDLE : S_ADDR;
            S_ADDR:  if (i_mi_hready) r_fs <= S_DATA;
            default: if (i_mi_hready) r_fs <= S_IDLE;
        endcase

    assign f_we        = w_f_done && r_fc && !i_mi_hresp;
    assign f_wv        = 1'b1;
    assign f_wd        = i_mi_hrdata;
    assign o_i_hready  = (r_fs == S_IDLE) ? w_swap_ok : (w_f_hit || w_f_done);
    assign o_i_hrdata  = (r_fs == S_LOOK) ? w_f_word : i_mi_hrdata;
    assign o_i_hresp   = w_f_done && i_mi_hresp;
    assign o_mi_hsel   = (r_fs == S_ADDR) || (r_fs == S_DATA);
    assign o_mi_htrans = (r_fs == S_ADDR) ? 2'b10 : 2'b00;
    assign o_mi_hsize  = 3'b010;
    assign o_mi_hprot  = {r_fc, 3'b011};
    assign o_mi_haddr  = {r_fa, 2'b00};

    //-----------------------------------------------------------------------------------
    // Loads and stores. Every cacheable or isolated access is looked up; S_LOOK is the
    // first cycle of the core's data phase, so a store's HWSTRB says there which bytes it
    // writes (SWL and SWR go out as words).
    //-----------------------------------------------------------------------------------
    wire w_l_look = (r_ds == S_LOOK);
    wire w_l_hit  = w_l_look && !r_diso && !r_dwr && w_l_match && !w_l_bad;
    wire w_l_iso  = w_l_look && r_diso;
    wire w_l_done = (r_ds == S_DATA) && i_md_hready;
    wire w_word   = &i_d_hwstrb;
    wire w_d_iso  = i_isolate && (ISOLATE_UNCACHED || i_d_hprot[3]);

    always_ff @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            r_ds   <= S_IDLE;
            r_da   <= '0;
            r_dwr  <= 1'b0;
            r_dc   <= 1'b0;
            r_diso <= 1'b0;
            r_dsz  <= '0;
            r_dhit <= 1'b0;
            r_dold <= '0;
        end else case (r_ds)
            S_IDLE: if (w_d_take) begin
                r_da   <= i_d_haddr;
                r_dwr  <= i_d_hwrite;
                r_dc   <= i_d_hprot[3];
                r_diso <= w_d_iso;
                r_dsz  <= i_d_hsize;
                r_ds   <= (w_d_iso || i_d_hprot[3]) ? S_LOOK : S_ADDR;
            end
            S_LOOK: begin
                r_dhit <= w_l_match && !w_l_bad;
                r_dold <= w_l_word;
                r_ds   <= (w_l_iso || w_l_hit) ? S_IDLE : S_ADDR;
            end
            S_ADDR:  if (i_md_hready) r_ds <= S_DATA;
            default: if (i_md_hready) r_ds <= S_IDLE;
        endcase

    always_comb begin
        d_we = 1'b0;
        d_wv = 1'b1;
        d_wd = i_d_hwdata;
        if (w_l_iso && r_dwr) begin
            d_we = 1'b1;
            d_wv = w_word;
        end else if (w_l_done && r_dc && !r_dwr) begin
            d_we = !i_md_hresp;
            d_wd = i_md_hrdata;
        end else if (w_l_done && r_dc) begin
            d_we = w_word || r_dhit || R2000;
            d_wv = !i_md_hresp && (w_word || !R2000);
            for (int b = 0; b < 4; b++)
                if (!i_d_hwstrb[b]) d_wd[b*8 +: 8] = r_dold[b*8 +: 8];
        end
    end

    assign o_d_hready  = (r_ds == S_IDLE) ? w_swap_ok : (w_l_iso || w_l_hit || w_l_done);
    assign o_d_hrdata  = w_l_look ? w_l_word : i_md_hrdata;
    assign o_d_hresp   = w_l_done && i_md_hresp;
    assign o_md_hsel   = (r_ds == S_ADDR) || (r_ds == S_DATA);
    assign o_md_hwrite = o_md_hsel && r_dwr;
    assign o_md_htrans = (r_ds == S_ADDR) ? 2'b10 : 2'b00;
    assign o_md_hsize  = r_dsz;
    assign o_md_hprot  = {r_dc, 3'b011};
    assign o_md_haddr  = r_da;
    assign o_md_hwdata = i_d_hwdata;
    assign o_md_hwstrb = i_d_hwstrb;

    // SR.CM and SR.PE
    assign o_cm_we = w_l_look && !r_dwr;
    assign o_cm    = !w_l_match || (!r_diso && w_l_bad);
    assign o_perr  = (w_l_look && w_l_bad && (r_diso ? !r_dwr : w_l_match))
                     || ((r_fs == S_LOOK) && w_f_bad && w_f_match);

`ifndef SYNTHESIS
    always @(posedge i_clk)
        if (i_rst_n && i_iline_req && i_i_htrans[1])
            $error("r3000_caches: a line lookup and a fetch's address phase in the same clock");
    initial if ((ICACHE_KB < 4) || (DCACHE_KB < 4) || (ICACHE_KB != (1 << $clog2(ICACHE_KB)))
                || (DCACHE_KB != (1 << $clog2(DCACHE_KB))))
        $fatal(1, "r3000_caches: sizes must be powers of 2 from 4 KB");
`endif

endmodule : r3000_caches

//---------------------------------------------------------------------------------------
// One read port, one write port, registered read; a read of the word being written returns
// either value (the caches never do that). Block RAM, zero (invalid) at configuration.
//---------------------------------------------------------------------------------------
module r3000_cache_ram
#(
    parameter int AW = 12,
    parameter int W  = 36
)  (
    input  wire          i_clk,
    input  wire          i_we,
    input  wire [AW-1:0] i_wa,
    input  wire [ W-1:0] i_wd,
    input  wire [AW-1:0] i_ra,
    output logic [W-1:0] o_rd
);
    (* ramstyle = "no_rw_check", ram_style = "block" *) logic [W-1:0] mem [0:(1<<AW)-1];
    // Zero (invalid). Quartus stops a loop at 5000 iterations, so 1024 words at a time
    genvar g;
    generate for (g = 0; g < (1 << AW); g = g + 1024) begin : g_zero
        initial for (int i = 0; (i < 1024) && (g + i < (1 << AW)); i++) mem[g + i] = '0;
    end endgenerate
    always_ff @(posedge i_clk) begin
        if (i_we) mem[i_wa] <= i_wd;
        o_rd <= mem[i_ra];
    end
endmodule : r3000_cache_ram
`default_nettype wire
