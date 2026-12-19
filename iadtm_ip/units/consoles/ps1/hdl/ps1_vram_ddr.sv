//---------------------------------------------------------------------------------------
// File Name: ps1_vram_ddr.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 VRAM in external DDR, behind an on-chip cache (FEAT-091,
//      doc/PS1_VRAM_512_PLAN.md steps 2 and 3)
//      For a ps1_gpu built with EXT_VRAM = 1: the GPU's 1 MB of VRAM lives in a DDR reached
//      through an AXI3 slave (64 bits) such as the Zynq's S_AXI_HP1, pixel (x, y) at the
//      halfword BASE + 2048 y + 2 x. All on i_clk, ps1's clock, except the scan-out side.
//
//      GPU port (ps1_gpu's o_vram_* / i_vram_rdat / i_vram_wait, its header's contract):
//        * A direct-mapped cache of CACHE_ROWS x 1024 pixels in four block RAM banks
//          (CACHE_ROWS = 256: 512 KB), lines of 16 pixels (32 bytes) indexed by
//          {y[IB-1:0], x[9:4]}, tag y[8:IB]. The tags are in distributed RAM and read
//          at once, so a request is judged in its own cycle.
//        * A read that hits is taken, and its data come the next cycle and stay until the
//          next taken read's. A read that misses is not taken (o_wait): the line is filled
//          with one INCR burst of four beats, after the write buffer has sent the line if
//          it holds it, and the read is then taken as a hit. No request is taken while a
//          line that was asked for fills.
//        * Reading ahead: a taken read can carry a hint (i_pf) of the line read next. Once
//          the read engine is free its tag is looked up (a cycle no request is taken in),
//          and it is filled if neither the cache nor the write buffer holds it. The GPU
//          goes on meanwhile, but for requests to that cache line and the cycles in which a
//          beat arrives. A wrong hint costs only the fill.
//        * Writes are write-through without write-allocate. A write is taken into a write
//          buffer of WB_LINES lines of 16 pixels with a mask, merging into the line that
//          holds its address or starting a free one, and also updates the cache if it
//          holds the line. A line goes to the DDR as one INCR burst over the beats it has
//          written (strobes per byte) when it is not the line last written, when it is
//          full, after WB_IDLE cycles without a write, or when a fill needs it. A write
//          waits only while its line is being sent, or when every line is in use by other
//          addresses; an address is never in two lines. A write can be
//          of four pixels of one colour (i_w4).
//      Scan-out (step 3), on i_vclk: ps1_gpu_scanout (LBUF = 1) announces, at the start of
//      each VGA line (i_lreq_stb), the VRAM row the line after next shows and its span
//      (i_lreq_x, i_lreq_n halfwords; 0: no picture), so a row has two VGA lines to come
//      in (four in the 240-line modes, where a row shows twice and is asked for once). A
//      new span is queued (four deep, in order; a fifth drops the oldest) and read from
//      the DDR in aligned bursts of 16 beats (128 bytes) into a line buffer of four rows
//      (slot y[1:0]), on the AXI port before any other transaction. The scan-out reads
//      two halfwords a cycle (x and x + 1 of row y, through i_vaddr), the cycle after; a
//      row that is not complete at the start of the line it shows reads as 0 (black) for
//      that whole line and counts as an underrun (o_underruns, saturating, and
//      o_underrun, sticky; both on i_vclk). The scan-out reads the DDR, so a pixel still in the write buffer is
//      not shown until the buffer sends it.
//      Reads and writes are two engines. One read is in flight at a time, in this order: a
//      scan-out burst, a line fill, a line read ahead. Buffer lines go out one after the
//      other, the one a fill needs first, without waiting for their responses (up to
//      WB_LINES in flight, answered in order: one AXI id); a line stays in the buffer until
//      its response, and no fill of it starts before, so a read never overtakes a write.
//      After reset (o_busy, during which nothing is taken: hold the PS1 in reset) the tags
//      are cleared and, with CLEAR = 1, the whole 1 MB is written with zeros in bursts of
//      16 beats, as ps1_vram starts at 0. Errors (o_err, sticky until reset): a response
//      other than OKAY, or no handshake for TIMEOUT cycles (the DDR is not up), after
//      which the transaction is dropped as if it had completed.
//      A reset takes effect once no AXI transaction, read or write, is in flight: the DDR port is not
//      reset with this module, so a burst cut short would leave it out of step (its data
//      answering the next read). One under way is finished first (o_busy stays high), then
//      everything is reset; a reset pulse shorter than that is remembered.
//      The i_lreq_* fields cross from i_vclk to i_clk, and the done fields back, as
//      registers that are stable for many cycles around a toggle that crosses through two
//      flip-flops; a board's constraints treat them as such (a max delay, no hold check).
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_vram_ddr
#(
    parameter logic [31:0] BASE       = 32'h0180_0000,  // VRAM (1 MB, 2048 bytes a row)
    parameter int          CACHE_ROWS = 256,            // rows the cache holds: 256, 128, ...
    parameter int          WB_LINES   = 4,              // write buffer lines (2 or more)
    parameter int          WB_IDLE    = 32,             // cycles before an idle line is sent
    parameter bit          CLEAR      = 1'b1,           // write zeros over the 1 MB after reset
    parameter int          TIMEOUT    = 1 << 16         // cycles without a handshake
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // ps1's clock, also the AXI clock
    input  wire         i_rst_n,        // Active-low synchronous reset
    output wire         o_busy,         // Clearing after reset: hold the PS1 in reset
    output logic        o_err,          // AXI error or timeout (sticky)
    output wire         o_hit,          // A read is taken (every taken read hits; counters)
    output wire         o_fill,         // A line fill starts (counters)
    //----------------------------------//-----------------------------------------------
    // GPU port A (ps1_gpu EXT_VRAM)    // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_we,           // Write request
    input  wire         i_w4,           // With it: pixels x to x + 3 (x[1:0] = 0), all i_wdat
    input  wire  [18:0] i_waddr,        // Write address {y, x}
    input  wire  [15:0] i_wdat,         // Write data
    input  wire         i_re,           // Read request
    input  wire  [18:0] i_raddr,        // Read address {y, x}
    input  wire  [ 1:0] i_pf,           // With a read: 1 the line after it is next, 2 the
                                        // line a row down, 3 two rows down, 0 no hint
    output wire  [15:0] o_rdat,         // Read data (the GPU's contract)
    output wire         o_wait,         // The request in this cycle is not taken
    //----------------------------------//-----------------------------------------------
    // Scan-out (i_vclk)                // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_vclk,         // VGA pixel clock
    input  wire         i_vrst_n,       // Active-low reset, synchronous to i_vclk
    input  wire         i_lreq_stb,     // A VGA line starts: the next line's row and span
    input  wire  [ 8:0] i_lreq_y,       // Its VRAM row
    input  wire  [ 9:0] i_lreq_x,       // Its first halfword
    input  wire  [10:0] i_lreq_n,       // Its halfwords (0: the next line shows no picture)
    input  wire  [18:0] i_vaddr,        // Read address {y, x}
    output logic [15:0] o_vdat,         // Halfword (x, y), the cycle after
    output logic [15:0] o_vdat2,        // Halfword (x + 1 wrapping at 1024, y), the cycle after
    output logic        o_underrun,     // A line was late (sticky)
    output logic [15:0] o_underruns,    // Late lines (saturating)
    output logic        o_late_tgl,     // Toggles at each late line (for ps1_perf's crossing)
    //----------------------------------//-----------------------------------------------
    // AXI3 master, 64 bits             // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [31:0] o_araddr,
    output wire  [ 5:0] o_arid,
    output logic [ 3:0] o_arlen,
    output wire  [ 1:0] o_arsize,
    output wire  [ 1:0] o_arburst,
    output logic        o_arvalid,
    input  wire         i_arready,
    input  wire  [63:0] i_rdata,
    input  wire  [ 5:0] i_rid,
    input  wire  [ 1:0] i_rresp,
    input  wire         i_rlast,
    input  wire         i_rvalid,
    output wire         o_rready,
    output logic [31:0] o_awaddr,
    output wire  [ 5:0] o_awid,
    output logic [ 3:0] o_awlen,
    output wire  [ 1:0] o_awsize,
    output wire  [ 1:0] o_awburst,
    output logic        o_awvalid,
    input  wire         i_awready,
    output logic [63:0] o_wdata,
    output wire  [ 5:0] o_wid,
    output logic [ 7:0] o_wstrb,
    output logic        o_wlast,
    output logic        o_wvalid,
    input  wire         i_wready,
    input  wire  [ 5:0] i_bid,
    input  wire  [ 1:0] i_bresp,
    input  wire         i_bvalid,
    output wire         o_bready
);
    localparam int IB  = $clog2(CACHE_ROWS);    // row bits of the index
    localparam int TW  = 9 - IB;                // tag bits (y[8:IB])
    localparam int LW  = IB + 6;                // line index bits
    localparam int DW  = IB + 8;                // bank index bits (a beat of a line)
    localparam int WBW = (WB_LINES > 1) ? $clog2(WB_LINES) : 1;

    typedef enum logic [2:0] { S_IDLE, S_AR, S_R, S_AW, S_W, S_B } state_t;
    typedef enum logic [1:0] { K_CLR, K_WB, K_FILL, K_SCAN } kind_t;
    // two engines: r_st and r_kind read (fill, scan-out), r_wst and r_wkind write (clear,
    // buffer line). One read is in flight at a time; buffer lines go out one after another
    // without waiting for their responses, which come back in order (one AXI id)

    state_t      r_st = S_IDLE;             // (from configuration: nothing in flight)
    kind_t       r_kind;
    state_t      r_wst = S_IDLE;
    kind_t       r_wkind;
    logic        r_pf;                      // the fill in flight was only a hint
    logic [31:0] r_tmo, r_wtmo;
    logic [WBW:0] r_bn;                     // buffer lines sent, their responses to come
    wire         w_quiet = (r_st == S_IDLE) && (r_wst == S_IDLE) && (r_bn == '0);
    logic        r_rst_pend = 1'b1;         // a reset not yet carried out
    wire         w_hold = !i_rst_n || r_rst_pend;           // take nothing new
    always_ff @(posedge i_clk)
        if (!i_rst_n)            r_rst_pend <= 1'b1;
        else if (w_quiet)        r_rst_pend <= 1'b0;
    logic [ 3:0] r_beat;                    // beats received in this burst
    logic [ 3:0] r_wbeat;                   // beats sent
    logic [ 3:0] r_len;                     // the burst's last beat
    logic        r_clr_on;                  // clearing the DDR
    logic [12:0] r_clr_n;                   // next 128-byte block to clear
    logic        r_tclr_on;                 // clearing the tags
    logic [LW-1:0] r_tclr_n;

    //-----------------------------------------------------------------------------------
    // Cache: tags (distributed RAM, read at once) and four data banks (block RAM)
    //-----------------------------------------------------------------------------------
    logic [TW:0] r_tag [0:(1 << LW)-1];     // {valid, y[8:IB]}

    wire         w_req   = i_we || i_re;
    wire  [18:0] w_addr  = i_we ? i_waddr : i_raddr;
    wire  [14:0] w_line  = w_addr[18:4];    // {y, x[9:4]}: a line of 16 pixels in VRAM
    wire [LW-1:0] w_li   = {w_addr[10 +: IB], w_addr[9:4]};
    wire [TW-1:0] w_tg   = w_addr[18 -: TW];
    // one address for reads and writes, so the tags are single-port LUT RAM (512 LUTs, not
    // 2,048): while it is not the request's line (a clear, a fill) every request waits
    wire [LW-1:0] w_tag_a;
    wire          w_tag_we;
    wire   [TW:0] w_tag_d;
    always_ff @(posedge i_clk) if (w_tag_we) r_tag[w_tag_a] <= w_tag_d;
    wire  [TW:0] w_tag_q = r_tag[w_tag_a];
    wire         w_hit   = w_tag_q[TW] && (w_tag_q[TW-1:0] == w_tg);

    //-----------------------------------------------------------------------------------
    // Scan-out requests, in this domain
    //-----------------------------------------------------------------------------------
    // from i_vclk
    logic        r_q_tgl;
    logic [ 8:0] r_q_row;
    logic [ 3:0] r_q_c0;                    // first chunk of 16 beats in the row
    logic [ 4:0] r_q_nc;                    // chunks, 1-16
    logic [ 3:0] r_q_id;
    // back to i_vclk
    logic        r_d_tgl;
    logic [ 3:0] r_d_id;
    logic [ 1:0] r_d_slot;

    (* ASYNC_REG = "TRUE" *) logic [1:0] r_qs;
    logic        r_qs2;
    // the spans to read, in order; the head's next chunk is r_s_k
    logic [ 8:0] r_qe_row [4];
    logic [ 3:0] r_qe_c0  [4];
    logic [ 4:0] r_qe_nc  [4];
    logic [ 3:0] r_qe_id  [4];
    logic [ 1:0] r_qh, r_qt;
    logic [ 2:0] r_qn;
    logic [ 3:0] r_s_k;
    wire         r_s_pend = (r_qn != 3'd0);
    wire  [ 8:0] r_s_row  = r_qe_row[r_qh];
    wire  [ 3:0] r_s_c0   = r_qe_c0[r_qh];
    wire  [ 4:0] r_s_nc   = r_qe_nc[r_qh];
    wire  [ 3:0] r_s_id   = r_qe_id[r_qh];
    logic [ 1:0] r_b_slot;                  // the burst in flight
    logic [ 3:0] r_b_chunk, r_b_id;
    wire         r_s_pend_ok = r_s_pend && !w_busy;
    wire  [ 3:0] w_s_chunk = r_s_c0 + r_s_k;
    wire         w_scan_beat = (r_st == S_R) && (r_kind == K_SCAN) && i_rvalid;
    //-----------------------------------------------------------------------------------
    // Write buffer
    //-----------------------------------------------------------------------------------
    logic [WB_LINES-1:0] r_wb_v;
    logic [14:0]         r_wb_a [WB_LINES];
    logic [15:0]         r_wb_m [WB_LINES];         // halfwords written
    logic [15:0]         r_wb_d [WB_LINES][16];
    logic [WBW-1:0]      r_last;                    // the line last written
    logic [ 7:0]         r_idle;                    // cycles since the last write
    logic [WBW-1:0]      r_sidx;                    // the line being sent
    logic [1:0]          r_wbase;                   // its first beat
    logic [WBW-1:0]      w_elig_sel;                // the line that goes next
    logic                w_wb_start;                // ... and it starts now

    logic [WB_LINES-1:0] w_wb_match, w_wb_elig;
    logic                w_any_match, w_any_free, w_any_elig, w_match_send;
    logic [WBW-1:0]      w_match_i, w_free_i, w_elig_i;
    logic [WB_LINES-1:0] r_wb_s;                    // sent, or being sent: free at its response
    logic [WBW-1:0]      r_bq [WB_LINES];           // the lines sent, oldest at r_bh
    logic [WBW-1:0]      r_bh, r_bt;
    always_comb begin
        w_any_match = 1'b0;  w_any_free = 1'b0;  w_any_elig = 1'b0;
        w_match_i = '0;      w_free_i = '0;      w_elig_i = '0;
        for (int i = WB_LINES - 1; i >= 0; i--) begin
            w_wb_match[i] = r_wb_v[i] && (r_wb_a[i] == w_line);
            w_wb_elig[i]  = r_wb_v[i] && !r_wb_s[i] && ((WBW'(i) != r_last) || (r_wb_m[i] == 16'hFFFF) ||
                                          (r_idle >= 8'(WB_IDLE)));
            if (w_wb_match[i]) begin w_any_match = 1'b1; w_match_i = WBW'(i); end
            if (!r_wb_v[i])    begin w_any_free  = 1'b1; w_free_i  = WBW'(i); end
            if (w_wb_elig[i])  begin w_any_elig  = 1'b1; w_elig_i  = WBW'(i); end
        end
        // a line being sent, or chosen to be sent in this cycle, takes no more writes
        w_match_send = w_any_match && (r_wb_s[w_match_i] ||
                                       (w_wb_start && (w_match_i == w_elig_sel)));
    end

    //-----------------------------------------------------------------------------------
    // The GPU's request
    //-----------------------------------------------------------------------------------
    wire w_busy   = r_clr_on || r_tclr_on || w_hold;
    wire w_pf_look;
    logic [LW-1:0] r_fl_li;
    wire w_tmo;
    // while a line fills, its beats own the banks: every request waits (a GPU reset by
    // GP1 00h or 01h may drop the read that missed and ask for something else)
    wire w_fl_act  = (r_kind == K_FILL) && (r_st inside {S_AR, S_R});
    // a line read ahead leaves the GPU running, but for its own line and the cycles in
    // which a beat takes the banks, its end takes the tags, or a hint reads them
    wire w_filling = w_fl_act && (!r_pf || (w_li == r_fl_li) || i_rvalid || w_tmo);
    wire w_wr_ok  = !w_match_send && (w_any_match || w_any_free);
    wire w_rd_ok  = w_hit;
    assign o_wait = w_req && (w_busy || w_filling || w_pf_look || (i_we ? !w_wr_ok : !w_rd_ok));
    wire w_take   = w_req && !o_wait;
    wire w_take_w = w_take && i_we;
    wire [15:0] w_wsel = (i_w4 ? 16'h000F : 16'h0001) << w_addr[3:0];       // pixels written
    wire w_take_r = w_take && !i_we;
    // a held read that misses needs its line
    wire w_need_fill = !w_busy && !w_pf_look && !w_filling && i_re && !i_we && !w_hit;
    assign o_busy = w_busy;
    assign o_hit  = w_take_r;

    //-----------------------------------------------------------------------------------
    // Line fill
    //-----------------------------------------------------------------------------------
    logic [TW-1:0] r_fl_tg;
    wire           w_start_fill = (r_st == S_IDLE) && !w_busy && !r_s_pend_ok && w_need_fill &&
                                  !w_any_match;
    assign o_fill = w_start_fill;
    assign w_wb_start = (r_wst == S_IDLE) && !w_busy &&
                        ((w_need_fill && w_any_match && !r_wb_s[w_match_i]) || w_any_elig);

    // Reading ahead: the line a taken read hinted at. Its tag is looked up once the read
    // engine is free (a cycle the GPU waits); it is filled if neither the cache nor the
    // write buffer holds it, and forgotten otherwise.
    logic          r_pl_v;
    logic [14:0]   r_pl;
    wire  [LW-1:0] w_pl_li = r_pl[LW-1:0];
    wire  [TW-1:0] w_pl_tg = r_pl[14 -: TW];
    assign         w_pf_look = r_pl_v && (r_st == S_IDLE) && !w_busy && !r_s_pend;
    logic          w_pl_wb;
    always_comb begin
        w_pl_wb = 1'b0;
        for (int i = 0; i < WB_LINES; i++) if (r_wb_v[i] && r_wb_a[i] == r_pl) w_pl_wb = 1'b1;
    end
    wire           w_start_pf = w_pf_look && !w_pl_wb && !(w_tag_q[TW] && (w_tag_q[TW-1:0] == w_pl_tg));

    // the data banks: one port each, a fill beat or the GPU (the GPU is held during a fill)
    wire        w_fill_beat = (r_st == S_R) && (r_kind == K_FILL) && i_rvalid;
    wire [DW-1:0] w_gpu_bi  = {w_addr[10 +: IB], w_addr[9:2]};
    wire [DW-1:0] w_fill_bi = {r_fl_li, r_beat[1:0]};
    // one address for both, chosen before the RAM: with an address each for the fill and
    // the GPU's write, Vivado sees three ports and builds the 512 KB from LUTs
    wire [DW-1:0] w_bank_a  = w_fill_beat ? w_fill_bi : w_gpu_bi;
    logic [15:0] w_bq [4];
    logic [ 1:0] r_rsel;
    genvar gb;
    generate
        for (gb = 0; gb < 4; gb++) begin : g_bank
            // no cascades: Vivado's cascaded pairs fail DRC REQP-1962 (see ps1_vram)
            (* ram_style = "block", cascade_height = 1 *) logic [15:0] r_mem [0:(1 << DW)-1];
            logic [15:0] r_q;
            wire        w_bwe = w_fill_beat ||
                                (w_take_w && w_hit && (i_w4 || w_addr[1:0] == 2'(gb)));
            wire [15:0] w_bd  = w_fill_beat ? i_rdata[16*gb +: 16] : i_wdat;
            always_ff @(posedge i_clk) begin
                if (w_bwe)         r_mem[w_bank_a] <= w_bd;
                else if (w_take_r) r_q             <= r_mem[w_bank_a];
            end
            assign w_bq[gb] = r_q;
        end
    endgenerate
    always_ff @(posedge i_clk) if (w_take_r) r_rsel <= w_addr[1:0];
    assign o_rdat = w_bq[r_rsel];


    //-----------------------------------------------------------------------------------
    // AXI
    //-----------------------------------------------------------------------------------
    assign o_arid    = 6'd0;
    assign o_arsize  = 2'b11;
    assign o_arburst = 2'b01;
    assign o_awid    = 6'd0;
    assign o_awsize  = 2'b11;
    assign o_awburst = 2'b01;
    assign o_wid     = 6'd0;
    assign o_rready  = (r_st == S_R);
    assign o_bready  = (r_wst == S_B) || (r_bn != '0);

    // the write buffer line's beats: from its first written beat to its last
    logic [1:0] w_first, w_lastb;
    always_comb begin
        logic [15:0] m;
        m = r_wb_m[w_elig_sel];
        w_first = 2'd0;  w_lastb = 2'd0;
        for (int b = 3; b >= 0; b--) if (m[4*b +: 4] != 4'd0) w_first = 2'(b);
        for (int b = 0; b < 4; b++)  if (m[4*b +: 4] != 4'd0) w_lastb = 2'(b);
    end
    // which buffer line goes next: the one a fill needs, else the first eligible one
    always_comb w_elig_sel = (w_need_fill && w_any_match && !r_wb_s[w_match_i]) ? w_match_i : w_elig_i;

    // a write beat's data
    always_comb begin
        logic [15:0] m;
        logic [ 3:0] hb;
        m  = r_wb_m[r_sidx];
        hb = {r_wbeat[1:0] + r_wbase, 2'b00};
        if (r_wkind == K_CLR) begin
            o_wdata = 64'd0;
            o_wstrb = 8'hFF;
        end else begin
            o_wdata = {r_wb_d[r_sidx][hb + 4'd3], r_wb_d[r_sidx][hb + 4'd2],
                       r_wb_d[r_sidx][hb + 4'd1], r_wb_d[r_sidx][hb]};
            o_wstrb = {{2{m[hb + 4'd3]}}, {2{m[hb + 4'd2]}}, {2{m[hb + 4'd1]}}, {2{m[hb]}}};
        end
        o_wlast = (r_wbeat == r_len);
    end

    assign w_tmo = (r_st != S_IDLE) && (r_tmo >= 32'(TIMEOUT));
    wire w_wtmo = ((r_wst != S_IDLE) || (r_bn != '0)) && (r_wtmo >= 32'(TIMEOUT));
    // a transaction's end: its last read beat, its write response, or a timeout
    wire w_rd_end = (r_st == S_R) && ((i_rvalid && i_rlast) || w_tmo);
    wire w_clr_end = (r_wkind == K_CLR) && (((r_wst == S_B) && i_bvalid) || ((r_wst != S_IDLE) && w_wtmo));
    wire w_b_end   = (r_bn != '0) && i_bvalid;             // the oldest line sent is written

    // Tags: cleared after reset; invalid while a line fills, valid after
    wire w_fill_rd  = (r_kind == K_FILL) && (r_st == S_R);
    wire   w_fill_end = w_fill_rd && w_rd_end;
    assign w_tag_a  = r_tclr_on ? r_tclr_n : w_pf_look ? w_pl_li : w_fill_end ? r_fl_li : w_li;
    assign w_tag_we = r_tclr_on || w_start_fill || w_start_pf || w_fill_end;
    assign w_tag_d  = (!r_tclr_on && w_fill_rd) ? {1'b1, r_fl_tg} : '0;

    always_ff @(posedge i_clk) begin
        if (w_hold && w_quiet) begin
            r_st      <= S_IDLE;
            r_kind    <= K_FILL;
            r_tmo     <= 32'd0;
            r_beat    <= 4'd0;
            r_wst     <= S_IDLE;
            r_wkind   <= K_CLR;
            r_wtmo    <= 32'd0;
            r_wbeat   <= 4'd0;
            r_pf      <= 1'b0;
            r_pl_v    <= 1'b0;
            r_pl      <= '0;
            r_len     <= 4'd0;
            r_wbase   <= 2'd0;
            r_clr_on  <= CLEAR;
            r_clr_n   <= 13'd0;
            r_tclr_on <= 1'b1;
            r_tclr_n  <= '0;
            o_err     <= 1'b0;
            o_arvalid <= 1'b0;
            o_araddr  <= 32'd0;
            o_arlen   <= 4'd0;
            o_awvalid <= 1'b0;
            o_awaddr  <= 32'd0;
            o_awlen   <= 4'd0;
            o_wvalid  <= 1'b0;
            r_wb_v    <= '0;
            r_wb_s    <= '0;
            r_bn      <= '0;
            r_bh      <= '0;
            r_bt      <= '0;
            r_last    <= '0;
            r_idle    <= 8'd0;
            r_sidx    <= '0;
            r_fl_li   <= '0;
            r_fl_tg   <= '0;
            r_qs      <= 2'b00;
            r_qs2     <= 1'b0;
            r_qh      <= 2'd0;
            r_qt      <= 2'd0;
            r_qn      <= 3'd0;
            r_s_k     <= 4'd0;
            r_b_slot  <= 2'd0;
            r_b_chunk <= 4'd0;
            r_b_id    <= 4'd0;
            r_d_tgl   <= 1'b0;
            r_d_id    <= 4'd0;
            r_d_slot  <= 2'd0;
        end else begin
            //-------------------------------------------------------------------------
            // The tags' clear after reset
            //-------------------------------------------------------------------------
            if (r_tclr_on) begin
                r_tclr_n <= r_tclr_n + 1'b1;
                if (&r_tclr_n) r_tclr_on <= 1'b0;
            end

            //-------------------------------------------------------------------------
            // The GPU's writes into the buffer
            //-------------------------------------------------------------------------
            if (w_take_w) begin
                if (w_any_match) begin
                    for (int i = 0; i < 16; i++) if (w_wsel[i]) r_wb_d[w_match_i][i] <= i_wdat;
                    r_wb_m[w_match_i] <= r_wb_m[w_match_i] | w_wsel;
                    r_last <= w_match_i;
                end else begin
                    r_wb_v[w_free_i] <= 1'b1;
                    r_wb_a[w_free_i] <= w_line;
                    r_wb_m[w_free_i] <= w_wsel;
                    for (int i = 0; i < 16; i++) if (w_wsel[i]) r_wb_d[w_free_i][i] <= i_wdat;
                    r_last <= w_free_i;
                end
                r_idle <= 8'd0;
            end else if (r_idle != 8'hFF) begin
                r_idle <= r_idle + 8'd1;
            end

            //-------------------------------------------------------------------------
            // Scan-out spans from i_vclk, queued in order; the head is read chunk by chunk
            //-------------------------------------------------------------------------
            r_qs  <= {r_qs[0], r_q_tgl};
            r_qs2 <= r_qs[1];
            begin
                logic pop, push;
                pop  = 1'b0;
                push = (r_qs[1] != r_qs2);
                if ((r_kind == K_SCAN) && w_rd_end && (r_b_id == r_s_id) && r_s_pend) begin
                    r_s_k <= r_s_k + 4'd1;
                    if (5'(r_s_k) + 5'd1 == r_s_nc) begin
                        pop      = 1'b1;
                        r_d_id   <= r_s_id;
                        r_d_slot <= r_s_row[1:0];
                        r_d_tgl  <= !r_d_tgl;
                    end
                end
                // a fifth span drops the oldest, which is late already
                if (push && !pop && r_qn == 3'd4) pop = 1'b1;
                if (pop) begin
                    r_qh  <= r_qh + 2'd1;
                    r_s_k <= 4'd0;
                end
                if (push) begin
                    r_qe_row[r_qt] <= r_q_row;
                    r_qe_c0[r_qt]  <= r_q_c0;
                    r_qe_nc[r_qt]  <= r_q_nc;
                    r_qe_id[r_qt]  <= r_q_id;
                    r_qt <= r_qt + 2'd1;
                end
                r_qn <= r_qn + 3'(push) - 3'(pop);
            end

            //-------------------------------------------------------------------------
            // The read engine: a scan-out burst, else a fill, else a line read ahead
            //-------------------------------------------------------------------------
            if (w_pf_look) r_pl_v <= 1'b0;
            if (w_take_r && i_pf != 2'd0 && !(i_pf == 2'd1 && w_line[5:0] == 6'd63)) begin
                r_pl_v <= 1'b1;
                r_pl   <= (i_pf == 2'd1) ? {w_line[14:6], w_line[5:0] + 6'd1}
                                         : {w_line[14:6] + 9'(i_pf) - 9'd1, w_line[5:0]};
            end
            if (r_st == S_IDLE) r_tmo <= 32'd0;
            else                r_tmo <= r_tmo + 32'd1;
            case (r_st)
                S_IDLE: begin
                    r_beat <= 4'd0;
                    if (r_s_pend_ok) begin
                        r_kind    <= K_SCAN;
                        o_araddr  <= BASE + {12'd0, r_s_row, w_s_chunk, 7'd0};
                        o_arlen   <= 4'd15;
                        o_arvalid <= 1'b1;
                        r_b_slot  <= r_s_row[1:0];
                        r_b_chunk <= w_s_chunk;
                        r_b_id    <= r_s_id;
                        r_st      <= S_AR;
                    end else if (w_start_fill || w_start_pf) begin
                        r_kind    <= K_FILL;
                        r_pf      <= w_start_pf;
                        r_fl_li   <= w_start_pf ? w_pl_li : w_li;
                        r_fl_tg   <= w_start_pf ? w_pl_tg : w_tg;
                        o_araddr  <= BASE + {12'd0, w_start_pf ? r_pl : w_line, 5'd0};
                        o_arlen   <= 4'd3;
                        o_arvalid <= 1'b1;
                        r_st      <= S_AR;
                    end
                end
                S_AR: if (i_arready || w_tmo) begin
                    o_arvalid <= 1'b0;
                    r_tmo     <= 32'd0;
                    r_st      <= w_tmo ? S_IDLE : S_R;
                    if (w_tmo) o_err <= 1'b1;
                end
                S_R: begin
                    if (i_rvalid) begin
                        r_tmo  <= 32'd0;
                        r_beat <= r_beat + 4'd1;
                        if (i_rresp != 2'b00) o_err <= 1'b1;
                    end
                    if (w_tmo) o_err <= 1'b1;
                    if (w_rd_end) r_st <= S_IDLE;
                end
                default: r_st <= S_IDLE;
            endcase

            //-------------------------------------------------------------------------
            // The write engine: the clear after reset, then buffer lines
            //-------------------------------------------------------------------------
            if ((r_wst == S_IDLE && r_bn == '0) || w_b_end) r_wtmo <= 32'd0;
            else                                          r_wtmo <= r_wtmo + 32'd1;
            case (r_wst)
                S_IDLE: begin
                    r_wbeat <= 4'd0;
                    if (r_clr_on && !w_hold) begin
                        r_wkind   <= K_CLR;
                        o_awaddr  <= BASE + {12'd0, r_clr_n, 7'd0};
                        o_awlen   <= 4'd15;
                        r_len     <= 4'd15;
                        o_awvalid <= 1'b1;
                        r_wst     <= S_AW;
                    end else if (w_wb_start) begin
                        r_wkind   <= K_WB;
                        r_sidx    <= w_elig_sel;
                        r_wb_s[w_elig_sel] <= 1'b1;
                        r_wbase   <= w_first;
                        o_awaddr  <= BASE + {12'd0, r_wb_a[w_elig_sel], w_first, 3'd0};
                        o_awlen   <= {2'd0, w_lastb - w_first};
                        r_len     <= {2'd0, w_lastb - w_first};
                        o_awvalid <= 1'b1;
                        r_wst     <= S_AW;
                    end
                end
                S_AW: if (i_awready || w_wtmo) begin
                    o_awvalid <= 1'b0;
                    r_wtmo    <= 32'd0;
                    o_wvalid  <= !w_wtmo;
                    r_wst     <= w_wtmo ? S_IDLE : S_W;
                    if (w_wtmo) o_err <= 1'b1;
                end
                S_W: begin
                    if (i_wready) begin
                        r_wtmo <= 32'd0;
                        if (o_wlast) begin
                            o_wvalid <= 1'b0;
                            r_wst    <= (r_wkind == K_CLR) ? S_B : S_IDLE;
                            if (r_wkind == K_WB) begin
                                r_bq[r_bt] <= r_sidx;
                                r_bt       <= (r_bt == WBW'(WB_LINES - 1)) ? '0 : r_bt + 1'b1;
                            end
                        end else begin
                            r_wbeat <= r_wbeat + 4'd1;
                        end
                    end
                    if (w_wtmo) begin
                        o_wvalid <= 1'b0;
                        o_err    <= 1'b1;
                        r_wst    <= S_IDLE;
                    end
                end
                S_B: begin
                    if (w_wtmo) o_err <= 1'b1;
                    if (w_clr_end) r_wst <= S_IDLE;
                end
                default: r_wst <= S_IDLE;
            endcase
            if (i_bvalid && o_bready && i_bresp != 2'b00) o_err <= 1'b1;
            if (w_clr_end) begin
                r_clr_n <= r_clr_n + 13'd1;
                if (&r_clr_n) r_clr_on <= 1'b0;
            end
            // a response: the oldest line sent is free
            r_bn <= r_bn + (WBW+1)'((r_wst == S_W) && (r_wkind == K_WB) && i_wready && o_wlast && !w_wtmo)
                         - (WBW+1)'(w_b_end);
            if (w_b_end) begin
                r_wb_v[r_bq[r_bh]] <= 1'b0;
                r_wb_s[r_bq[r_bh]] <= 1'b0;
                r_bh <= (r_bh == WBW'(WB_LINES - 1)) ? '0 : r_bh + 1'b1;
            end
            if (w_wtmo) begin                       // given up: every line sent is dropped
                o_err  <= 1'b1;
                r_wb_v <= r_wb_v & ~r_wb_s;
                r_wb_s <= '0;
                r_bn   <= '0;
                r_bh   <= '0;
                r_bt   <= '0;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // The scan-out side, on i_vclk
    //-----------------------------------------------------------------------------------
    // the line buffer: four banks of four rows of 256 entries; a beat writes all four
    logic [15:0] w_lq [4];
    logic [ 1:0] r_lsel;
    wire  [ 9:0] w_lb_wi = {r_b_slot, r_b_chunk, r_beat};
    wire  [ 9:0] w_vx    = i_vaddr[9:0];
    wire  [ 3:0] w_vbelow = 4'((5'd1 << w_vx[1:0]) - 5'd1);   // banks below x's
    generate
        for (gb = 0; gb < 4; gb++) begin : g_lbuf
            logic [15:0] r_mem [0:1023];
            logic [15:0] r_q;
            // x and x + 1 of the row: the banks below x's take the next entry
            wire [7:0] w_ri = w_vbelow[gb] ? w_vx[9:2] + 8'd1 : w_vx[9:2];
            always_ff @(posedge i_clk) if (w_scan_beat) r_mem[w_lb_wi] <= i_rdata[16*gb +: 16];
            always_ff @(posedge i_vclk) r_q <= r_mem[{i_vaddr[11:10], w_ri}];
            assign w_lq[gb] = r_q;
        end
    endgenerate

    // requests: each new span gets the slot of its row and a new id
    logic        r_vtgl;                    // request toggle (= r_q_tgl)
    logic [ 3:0] r_sv;                      // slot holds its request's row, complete
    logic [ 8:0] r_srow [4];
    logic [ 3:0] r_sid [4];
    logic [ 3:0] r_vid;
    logic        r_lv;                      // the last request's span
    logic [ 8:0] r_ly;
    logic [ 9:0] r_lx;
    logic [10:0] r_ln;
    logic        r_cur_pic;                 // the line being shown has a picture ...
    logic [ 8:0] r_cur_row;                 // ... from this row
    logic        r_nxt_pic;                 // the same for the next line
    logic [ 8:0] r_nxt_row;
    logic        r_line_ok;                 // ... and its row was complete in time
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_ds;
    logic        r_ds2;
    logic        r_vok;

    // the span in beats and chunks of 16 beats
    wire  [11:0] w_nbeat  = (12'(i_lreq_x[1:0]) + 12'(i_lreq_n) + 12'd3) >> 2;
    wire  [12:0] w_nchunk = (13'(i_lreq_x[5:2]) + 13'(w_nbeat) + 13'd15) >> 4;
    wire         w_same   = r_lv && (r_ly == i_lreq_y) && (r_lx == i_lreq_x) && (r_ln == i_lreq_n);
    wire         w_cur_ok = r_sv[r_cur_row[1:0]] && (r_srow[r_cur_row[1:0]] == r_cur_row);
    wire         w_ok_now = i_lreq_stb ? w_cur_ok : r_line_ok;
    wire  [ 1:0] w_vslot  = i_vaddr[11:10];
    wire         w_vhas   = r_sv[w_vslot] && (r_srow[w_vslot] == i_vaddr[18:10]);

    always_ff @(posedge i_vclk) begin
        if (!i_vrst_n) begin
            r_vtgl      <= 1'b0;
            r_q_row     <= 9'd0;
            r_q_c0      <= 4'd0;
            r_q_nc      <= 5'd0;
            r_q_id      <= 4'd0;
            r_sv        <= 4'd0;
            for (int i = 0; i < 4; i++) begin
                r_srow[i] <= 9'd0;
                r_sid[i]  <= 4'd0;
            end
            r_vid       <= 4'd0;
            r_lv        <= 1'b0;
            r_ly        <= 9'd0;
            r_lx        <= 10'd0;
            r_ln        <= 11'd0;
            r_cur_pic   <= 1'b0;
            r_cur_row   <= 9'd0;
            r_nxt_pic   <= 1'b0;
            r_nxt_row   <= 9'd0;
            r_line_ok   <= 1'b0;
            r_ds        <= 2'b00;
            r_ds2       <= 1'b0;
            r_vok       <= 1'b0;
            r_lsel      <= 2'd0;
            o_underrun  <= 1'b0;
            o_underruns <= 16'd0;
            o_late_tgl  <= 1'b0;
        end else begin
            // a span read in full: its slot is good if it still waits for that span
            r_ds  <= {r_ds[0], r_d_tgl};
            r_ds2 <= r_ds[1];
            if ((r_ds[1] != r_ds2) && (r_sid[r_d_slot] == r_d_id))
                r_sv[r_d_slot] <= 1'b1;
            if (i_lreq_stb) begin
                // the line starting now: was its row in?
                r_line_ok <= w_cur_ok;
                if (r_cur_pic && !w_cur_ok) begin
                    o_underrun <= 1'b1;
                    o_late_tgl <= !o_late_tgl;
                    if (o_underruns != 16'hFFFF) o_underruns <= o_underruns + 16'd1;
                end
                r_cur_pic <= r_nxt_pic;
                r_cur_row <= r_nxt_row;
                r_nxt_pic <= (i_lreq_n != 11'd0);
                r_nxt_row <= i_lreq_y;
                // the span of the line after next, unless it is the one asked for last
                r_lv <= (i_lreq_n != 11'd0);
                r_ly <= i_lreq_y;
                r_lx <= i_lreq_x;
                r_ln <= i_lreq_n;
                if ((i_lreq_n != 11'd0) && !w_same) begin
                    r_sv[i_lreq_y[1:0]]   <= 1'b0;
                    r_srow[i_lreq_y[1:0]] <= i_lreq_y;
                    r_sid[i_lreq_y[1:0]]  <= r_vid + 4'd1;
                    r_vid    <= r_vid + 4'd1;
                    r_q_id   <= r_vid + 4'd1;
                    r_q_row  <= i_lreq_y;
                    r_q_c0   <= i_lreq_x[9:6];
                    r_q_nc   <= (w_nchunk > 13'd16) ? 5'd16 : 5'(w_nchunk);
                    r_vtgl   <= !r_vtgl;
                end
            end
            // reads: the cycle after, black for a row not in
            r_lsel <= w_vx[1:0];
            r_vok  <= w_ok_now && w_vhas;
        end
    end
    assign r_q_tgl = r_vtgl;
    always_comb begin
        o_vdat  = r_vok ? w_lq[r_lsel]         : 16'd0;
        o_vdat2 = r_vok ? w_lq[r_lsel + 2'd1]  : 16'd0;
    end

    wire w_unused = &{1'b0, i_rid, i_bid, r_d_slot};

endmodule : ps1_vram_ddr
`default_nettype wire
