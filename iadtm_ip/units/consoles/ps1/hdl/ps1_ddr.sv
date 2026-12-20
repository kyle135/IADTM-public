//---------------------------------------------------------------------------------------
// File Name: ps1_ddr.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 memories in external DDR, over one AXI3 master (64 bits)
//      For a ps1 built with EXT_MEM = 1: main RAM, BIOS and sound RAM live in a DDR
//      reached through an AXI3 slave such as the Zynq's S_AXI_HP0 (zedboard_ps7_hp0),
//      at RAM_BASE, BIOS_BASE and SRAM_BASE. All on i_clk, ps1's own clock.
//
//      One AXI transaction is in flight at a time; when the SPU and the main RAM port
//      both wait, the SPU goes first.
//        * Main RAM writes (ps1's o_mem_* port) are posted (FEAT-087 step 2): a write
//          buffer of two 32-byte lines with byte strobes takes a write and acknowledges
//          it the next cycle, merging it into the line that holds its address or
//          starting a line. A line goes to the DDR as one INCR burst over the beats it
//          has written (strobes per byte) when it is not the line last written, when
//          it is full, when it has had no write for WB_IDLE cycles, or when a read
//          needs it. A write waits only when its line is being sent, or when both
//          lines are in use by other addresses; an address is never in both lines.
//        * Main RAM and BIOS reads (FEAT-087 step 3) go through a direct-mapped read
//          cache of 2^MC_LINES lines of 32 bytes in distributed RAM. A hit is taken at
//          once, whatever the AXI side is doing, and acknowledged the next cycle with
//          its data. A miss waits for the AXI side, has the buffer send the line first
//          if it holds it, and fills the line with one INCR burst of four beats; the
//          missed word is acknowledged as soon as its beat arrives, and the fill goes
//          on behind it (other lines' hits are taken meanwhile, writes wait for it).
//          A write updates the line if the cache holds it, as well as going to the
//          buffer, so the cache never holds stale data. A new access is taken only
//          after the last one's acknowledgement. A read also gives the upper word of its
//          doubleword (o_mem_rdat_hi), which saves the CPU an access in a line fill.
//        * Sound RAM (ps1's o_sram_* port): a direct-mapped cache of 2^SRAM_LINES lines
//          of 16 bytes (one ADPCM block each). A read hit is taken at once and its data
//          comes the next cycle; a miss fetches the line (one INCR burst of two beats)
//          and the request is taken when it is in. A write is taken when no transaction
//          is in flight, updates the line if it holds it, and goes to the DDR as one beat
//          with two byte strobes. The PS1 itself never reads its sound RAM except
//          through the voices, so nothing else writes it behind the cache.
//      Errors (o_err, sticky until reset): a response other than OKAY, or no handshake
//      for TIMEOUT cycles (the DDR is not up: ps7_init has not run). After a timeout
//      the transaction is dropped and the access completes with read data 0.
//      The caches' contents are not cleared by reset; their tags are, over
//      2^max(SRAM_LINES, MC_LINES) cycles after reset (o_busy), during which nothing is
//      taken: hold the PS1 in reset until o_busy falls.
//      A reset takes effect once no AXI transaction is in flight: the DDR port is not
//      reset with this module, so a burst cut short would leave it out of step (its data
//      answering the next read). One under way is finished first (o_busy stays high), then
//      everything is reset; a reset pulse shorter than that is remembered. Writes still in
//      the main RAM buffer are dropped.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_ddr
#(
    parameter logic [31:0] RAM_BASE   = 32'h0100_0000,  // main RAM (2 MB)
    parameter logic [31:0] BIOS_BASE  = 32'h0120_0000,  // BIOS (512 KB)
    parameter logic [31:0] SRAM_BASE  = 32'h0140_0000,  // sound RAM (512 KB)
    parameter int          SRAM_LINES = 8,              // cache lines, log 2 (16 bytes each)
    parameter int          WB_IDLE    = 32,             // cycles before an idle line is sent
    parameter int          MC_LINES   = 8,              // read cache lines, log 2 (32 bytes each)
    parameter int          TIMEOUT    = 1 << 16         // cycles without a handshake
)
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // ps1's clock, also the AXI clock
    input  wire         i_rst_n,        // Active-low synchronous reset
    output logic        o_busy,         // Clearing the cache tags after reset
    output logic        o_err,          // AXI error or timeout (sticky)
    output wire         o_spu_axi,      // A sound RAM AXI transaction is in flight (counters)
    output wire         o_mc_hit,       // A main RAM or BIOS read hits the cache (counters)
    output wire         o_mc_fill,      // A read cache line fill starts (counters)
    output logic [ 7:0] o_dbg,          // For a board's LEDs: {first error's cause (1 timeout,
                                        // 2 RRESP, 3 BRESP), its state, its access kind
                                        // (0 read cache fill, 1 sound RAM fill, 2 SPU
                                        // write, 3 write buffer)}, bit 0 a
                                        // transaction has completed with OKAY
    //----------------------------------//-----------------------------------------------
    // ps1 main RAM and BIOS            // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_mem_sel,      // Main RAM or BIOS access
    input  wire         i_mem_bios,     // 1: BIOS, 0: main RAM
    input  wire  [20:0] i_mem_adr,      // Byte address, word-aligned
    input  wire  [31:0] i_mem_wdat,     // Write data
    input  wire  [ 3:0] i_mem_byte_en,  // Byte-lane enables
    input  wire         i_mem_we,       // Write enable
    input  wire         i_mem_re,       // Read enable
    output logic [31:0] o_mem_rdat,     // Read data, with o_mem_ack
    output logic [31:0] o_mem_rdat_hi,  // The upper word of the doubleword read (address
                                        // bit 2 set), with o_mem_ack
    output logic        o_mem_ack,      // Access complete (one cycle)
    //----------------------------------//-----------------------------------------------
    // ps1 sound RAM                    // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sram_we,      // Write request
    input  wire         i_sram_re,      // Read request
    input  wire  [17:0] i_sram_addr,    // Halfword address
    input  wire  [15:0] i_sram_wdat,    // Write data
    output logic [15:0] o_sram_rdat,    // Read data, the cycle after the read is taken
    output logic        o_sram_rdy,     // The request in this cycle is taken
    //----------------------------------//-----------------------------------------------
    // AXI3 master, 64 bits             // Descriptions
    //----------------------------------//-----------------------------------------------
    output logic [31:0] o_araddr,
    output logic [ 5:0] o_arid,
    output logic [ 3:0] o_arlen,
    output logic [ 1:0] o_arsize,
    output logic [ 1:0] o_arburst,
    output logic        o_arvalid,
    input  wire         i_arready,
    input  wire  [63:0] i_rdata,
    input  wire  [ 5:0] i_rid,
    input  wire  [ 1:0] i_rresp,
    input  wire         i_rlast,
    input  wire         i_rvalid,
    output logic        o_rready,
    output logic [31:0] o_awaddr,
    output logic [ 5:0] o_awid,
    output logic [ 3:0] o_awlen,
    output logic [ 1:0] o_awsize,
    output logic [ 1:0] o_awburst,
    output logic        o_awvalid,
    input  wire         i_awready,
    output logic [63:0] o_wdata,
    output logic [ 5:0] o_wid,
    output logic [ 7:0] o_wstrb,
    output logic        o_wlast,
    output logic        o_wvalid,
    input  wire         i_wready,
    input  wire  [ 5:0] i_bid,
    input  wire  [ 1:0] i_bresp,
    input  wire         i_bvalid,
    output logic        o_bready
);
    localparam int LINES = 1 << SRAM_LINES;
    localparam int TAGW  = 15 - SRAM_LINES;     // halfword address bits above the line
    localparam int MLINES = 1 << MC_LINES;
    localparam int MTAGW  = 17 - MC_LINES;      // cache key bits above the line
    localparam int CLRW   = (SRAM_LINES > MC_LINES) ? SRAM_LINES : MC_LINES;

    typedef enum logic [2:0] { S_CLEAR, S_IDLE, S_AR, S_R, S_AW, S_B } state_t;
    typedef enum logic [1:0] { K_MFILL, K_FILL, K_SWR, K_WB } kind_t;

    state_t      r_st = S_CLEAR;            // (from configuration: nothing in flight)
    kind_t       r_kind;
    logic [31:0] r_tmo;
    logic        r_rst_pend = 1'b1;         // a reset not yet carried out
    wire         w_quiet = (r_st == S_IDLE) || (r_st == S_CLEAR);   // no AXI transaction
    wire         w_hold  = !i_rst_n || r_rst_pend;                  // take nothing new
    always_ff @(posedge i_clk)
        if (!i_rst_n)     r_rst_pend <= 1'b1;
        else if (w_quiet) r_rst_pend <= 1'b0;
    logic        r_beat;                    // fill: which beat
    logic        r_aw_done, r_w_done;       // write: address and data handshakes
    logic        r_mem_hi;                  // the missed word is its beat's upper half
    logic        r_mem_last_ack;            // o_mem_ack was high last cycle

    assign o_spu_axi = (r_st == S_AR || r_st == S_R || r_st == S_AW || r_st == S_B)
                    && (r_kind == K_FILL || r_kind == K_SWR);

    //-----------------------------------------------------------------------------------
    // Main RAM write buffer: two lines of 32 bytes (four beats)
    //-----------------------------------------------------------------------------------
    // registers: as LUT RAM, with its byte writes and beat reads, it took 1,536 LUTs
    (* ram_style = "registers" *) logic [255:0] r_wb_dat [0:1];
    logic [ 31:0] r_wb_be   [0:1];          // byte strobes
    logic [ 15:0] r_wb_line [0:1];          // main RAM byte address bits 20:5
    logic [  1:0] r_wb_v;                   // the line holds writes
    logic         r_wb_open;                // the line last written
    logic [  7:0] r_wb_idle;                // cycles since then
    logic         r_drn;                    // the line being sent (K_WB)
    logic [  1:0] r_wbeat, r_wbeat_last;    // its beat on W, its last beat
    wire  [  1:0] w_wbeat_nx = r_wbeat + 2'd1;

    // An access may be taken: not the cycle of the last one's acknowledgement or the one
    // after (the master still shows it)
    wire        w_req_ok = i_mem_sel && !r_mem_last_ack && !o_mem_ack && r_st != S_CLEAR
                           && !w_hold;
    wire        w_mfill  = (r_st == S_AR || r_st == S_R) && r_kind == K_MFILL;
    wire        w_wr_req = w_req_ok && i_mem_we && !w_mfill;    // a write waits for a fill
    wire        w_rd_req = w_req_ok && i_mem_re && !i_mem_we;
    wire [15:0] w_mline  = i_mem_adr[20:5];
    wire        w_wb_busy = (r_st == S_AW || r_st == S_B) && r_kind == K_WB;
    logic [1:0] w_hitv, w_lock;
    for (genvar k = 0; k < 2; k++) begin : g_wb_hit
        assign w_hitv[k] = r_wb_v[k] && r_wb_line[k] == w_mline && !i_mem_bios;
        assign w_lock[k] = w_wb_busy && r_drn == 1'(k);
    end

    // A write is taken into the line that holds its address (unless that line is being
    // sent), else into a free line
    logic w_wr_take, w_wr_k;
    always_comb begin
        w_wr_take = 1'b0;
        w_wr_k    = 1'b0;
        if (w_wr_req) begin
            if (|w_hitv) begin
                w_wr_k    = w_hitv[1];
                w_wr_take = !w_lock[w_wr_k];
            end else if (!r_wb_v[0]) begin
                w_wr_take = 1'b1;
            end else if (!r_wb_v[1]) begin
                w_wr_k    = 1'b1;
                w_wr_take = 1'b1;
            end
        end
    end

    // Lines due to be sent: the one not last written, or the last one once full or idle
    wire        w_drn_closed = r_wb_v[!r_wb_open];
    wire        w_drn_open   = r_wb_v[r_wb_open] &&
                               (r_wb_idle >= 8'(WB_IDLE) || &r_wb_be[r_wb_open]);

    // A line's first and last beats with any strobe
    function automatic logic [1:0] first_beat(input logic [31:0] be);
        for (int b = 3; b >= 0; b--) if (|be[8*b +: 8]) first_beat = 2'(b);
        if (be == 32'd0) first_beat = 2'd0;
    endfunction
    function automatic logic [1:0] last_beat(input logic [31:0] be);
        last_beat = 2'd0;
        for (int b = 0; b < 4; b++) if (|be[8*b +: 8]) last_beat = 2'(b);
    endfunction

    //-----------------------------------------------------------------------------------
    // Main RAM and BIOS read cache: 2^MC_LINES lines of 32 bytes. Its key is
    // {BIOS, byte address} (the BIOS's 512 KB at 0); the line is key bits MC_LINES+4:5,
    // the tag the bits above.
    //-----------------------------------------------------------------------------------
    logic [MTAGW:0]    r_mtag [0:MLINES-1];   // {valid, tag} (distributed)
    logic [MC_LINES-1:0] r_fidx;              // the line being filled
    logic [MTAGW:0]    r_ftag;                // its {valid, tag} once in
    logic [1:0]        r_mbeat, r_mword;      // the fill's beat on R, the missed word's beat
    logic              r_macked;              // the missed word is acknowledged

    wire  [21:0]         w_mkey  = i_mem_bios ? {3'b100, i_mem_adr[18:0]} : {1'b0, i_mem_adr};
    wire  [MC_LINES-1:0] w_midx  = w_mkey[MC_LINES+4:5];
    wire  [MTAGW-1:0]    w_mtagv = w_mkey[21:MC_LINES+5];
    wire                 w_mhit  = r_mtag[w_midx] == {1'b1, w_mtagv};
    wire                 w_rd_hit = w_rd_req && w_mhit;     // taken whatever the state

    // The data: eight byte lanes, each 64-bit beat of a line across them, so each lane
    // has one write port: a fill beat writes all eight, a write hit those it enables.
    // They never meet: a write waits while a fill is under way.
    wire                    w_mfill_wr = (r_st == S_R) && (r_kind == K_MFILL) && i_rvalid;
    wire  [MC_LINES+1:0]    w_mridx    = {w_midx, i_mem_adr[4:3]};
    wire  [MC_LINES+1:0]    w_mwidx    = w_mfill_wr ? {r_fidx, r_mbeat} : w_mridx;
    wire  [7:0]             w_mlane_rd [0:7];
    for (genvar b = 0; b < 8; b++) begin : g_mlane
        (* ram_style = "distributed" *) logic [7:0] r_mmem [0:MLINES*4-1];
        wire w_we = w_mfill_wr || (w_wr_take && w_mhit && i_mem_adr[2] == 1'(b / 4) &&
                                   i_mem_byte_en[b % 4]);
        always_ff @(posedge i_clk)
            if (w_we) r_mmem[w_mwidx] <= w_mfill_wr ? i_rdata[8*b +: 8] : i_mem_wdat[8*(b % 4) +: 8];
        assign w_mlane_rd[b] = r_mmem[w_mridx];
    end
    wire  [31:0] w_mword_hi = {w_mlane_rd[7], w_mlane_rd[6], w_mlane_rd[5], w_mlane_rd[4]};
    wire  [31:0] w_mword    = i_mem_adr[2] ? w_mword_hi
                                           : {w_mlane_rd[3], w_mlane_rd[2], w_mlane_rd[1], w_mlane_rd[0]};

    assign o_mc_hit  = w_rd_hit;

    //-----------------------------------------------------------------------------------
    // Sound RAM cache
    //-----------------------------------------------------------------------------------
    logic [TAGW:0]   r_tag  [0:LINES-1];    // {valid, tag} (distributed)
    logic [CLRW-1:0]       r_clr;

    wire  [SRAM_LINES-1:0] w_line = i_sram_addr[SRAM_LINES+2:3];
    wire  [TAGW-1:0]       w_tag  = i_sram_addr[17:SRAM_LINES+3];
    wire                   w_hit  = r_tag[w_line] == {1'b1, w_tag};

    logic [17:0] r_saddr;                   // the sound RAM request being served
    logic [15:0] r_swdat;

    // A read hit is taken at once unless the line is being filled; a write when idle;
    // a miss starts a fill when idle
    wire  w_srd_hit = !w_hold && i_sram_re && w_hit && !(r_st == S_R && r_kind == K_FILL);
    wire  w_swr_go  = !w_hold && i_sram_we && r_st == S_IDLE;
    wire  w_fill_go = !w_hold && i_sram_re && !w_hit && r_st == S_IDLE;
    wire  w_rd_go   = w_rd_req && !w_mhit && r_st == S_IDLE && !i_sram_we &&
                      !(i_sram_re && !w_hit);
    assign o_mc_fill = w_rd_go && !(|w_hitv);

    assign o_sram_rdy = w_srd_hit || w_swr_go;
    assign o_busy     = (r_st == S_CLEAR) || w_hold;

    // The cached halfwords: four lane memories (halfword address bits 1:0), each 64-bit
    // word of a line across them, so each has one write port: a fill beat writes all
    // four, a write hit one. Distributed RAM: no block RAM is left beside the VRAM on
    // the XC7Z020. A fill and a write hit never meet (a write goes only from S_IDLE).
    wire                   w_fill_wr = (r_st == S_R) && (r_kind == K_FILL) && i_rvalid;
    wire                   w_cpu_wr  = w_swr_go && w_hit;
    wire  [SRAM_LINES:0]   w_widx    = w_fill_wr ? {r_saddr[SRAM_LINES+2:3], r_beat}
                                                 : i_sram_addr[SRAM_LINES+2:2];
    wire  [15:0]           w_lane_rd [0:3];
    for (genvar k = 0; k < 4; k++) begin : g_lane
        (* ram_style = "distributed" *) logic [15:0] r_mem [0:LINES*2-1];
        always_ff @(posedge i_clk)
            if (w_fill_wr || (w_cpu_wr && i_sram_addr[1:0] == 2'(k)))
                r_mem[w_widx] <= w_fill_wr ? i_rdata[16*k +: 16] : i_sram_wdat;
        assign w_lane_rd[k] = r_mem[i_sram_addr[SRAM_LINES+2:2]];
    end

    always_ff @(posedge i_clk)
        if (w_srd_hit) o_sram_rdat <= w_lane_rd[i_sram_addr[1:0]];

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
    assign o_bready  = (r_st == S_B);

    // Send line k: one INCR burst from its first written beat to its last
    task automatic start_drain(input logic k);
        logic [1:0] f, l;
        f = first_beat(r_wb_be[k]);
        l = last_beat(r_wb_be[k]);
        r_kind       <= K_WB;
        r_drn        <= k;
        o_awaddr     <= RAM_BASE + {11'd0, r_wb_line[k], f, 3'b000};
        o_awlen      <= 4'(l - f);
        o_wdata      <= r_wb_dat[k][64 * f +: 64];
        o_wstrb      <= r_wb_be[k][8 * f +: 8];
        o_wlast      <= (f == l);
        r_wbeat      <= f;
        r_wbeat_last <= l;
        o_awvalid    <= 1'b1;
        o_wvalid     <= 1'b1;
        r_aw_done    <= 1'b0;
        r_w_done     <= 1'b0;
        r_st         <= S_AW;
    endtask

    function automatic logic [31:0] line_addr(input logic bios, input logic [20:0] adr);
        return (bios ? BIOS_BASE + {13'd0, adr[18:5], 5'b00000}
                     : RAM_BASE  + {11'd0, adr[20:5], 5'b00000});
    endfunction

    always_ff @(posedge i_clk) begin
        if (w_hold && w_quiet) begin
            r_st           <= S_CLEAR;
            r_clr          <= '0;
            r_kind         <= K_MFILL;
            r_tmo          <= 32'd0;
            r_beat         <= 1'b0;
            r_aw_done      <= 1'b0;
            r_w_done       <= 1'b0;
            r_mem_hi       <= 1'b0;
            r_fidx         <= '0;
            r_ftag         <= '0;
            r_mbeat        <= 2'd0;
            r_mword        <= 2'd0;
            r_macked       <= 1'b0;
            r_mem_last_ack <= 1'b0;
            o_mem_ack      <= 1'b0;
            o_mem_rdat     <= 32'd0;
            o_mem_rdat_hi  <= 32'd0;
            o_err          <= 1'b0;
            o_arvalid      <= 1'b0;
            o_awvalid      <= 1'b0;
            o_wvalid       <= 1'b0;
            o_araddr       <= 32'd0;
            o_arlen        <= 4'd0;
            o_awaddr       <= 32'd0;
            o_awlen        <= 4'd0;
            o_wdata        <= 64'd0;
            o_wstrb        <= 8'd0;
            o_wlast        <= 1'b1;
            r_wb_v         <= 2'b00;
            r_wb_open      <= 1'b0;
            r_wb_idle      <= 8'd0;
            r_drn          <= 1'b0;
            r_wbeat        <= 2'd0;
            r_wbeat_last   <= 2'd0;
            r_saddr        <= 18'd0;
            r_swdat        <= 16'd0;
        end else begin
            o_mem_ack      <= 1'b0;
            r_mem_last_ack <= o_mem_ack;
            r_tmo          <= (r_st == S_IDLE || r_st == S_CLEAR) ? 32'd0 : r_tmo + 32'd1;

            // A write into the buffer, acknowledged the next cycle
            if (w_wr_take) begin
                if (!(|w_hitv)) begin
                    r_wb_v[w_wr_k]    <= 1'b1;
                    r_wb_line[w_wr_k] <= w_mline;
                    r_wb_be[w_wr_k]   <= 32'(i_mem_byte_en) << {i_mem_adr[4:2], 2'b00};
                end else begin
                    r_wb_be[w_wr_k]   <= r_wb_be[w_wr_k] | (32'(i_mem_byte_en) << {i_mem_adr[4:2], 2'b00});
                end
                for (int j = 0; j < 4; j++)
                    if (i_mem_byte_en[j])
                        r_wb_dat[w_wr_k][8 * {i_mem_adr[4:2], 2'(j)} +: 8] <= i_mem_wdat[8*j +: 8];
                r_wb_open <= w_wr_k;
                r_wb_idle <= 8'd0;
                o_mem_ack <= 1'b1;
            end else if (r_wb_idle != 8'hFF) begin
                r_wb_idle <= r_wb_idle + 8'd1;
            end

            // A read hit, acknowledged the next cycle with its word
            if (w_rd_hit) begin
                o_mem_rdat    <= w_mword;
                o_mem_rdat_hi <= w_mword_hi;
                o_mem_ack     <= 1'b1;
            end

            case (r_st)
                S_CLEAR: begin
                    r_tag[r_clr[SRAM_LINES-1:0]] <= '0;
                    r_mtag[r_clr[MC_LINES-1:0]]  <= '0;
                    r_clr        <= r_clr + 1'b1;
                    if (&r_clr) r_st <= S_IDLE;
                end

                S_IDLE: begin
                    if (w_swr_go) begin
                        r_kind    <= K_SWR;
                        r_saddr   <= i_sram_addr;
                        r_swdat   <= i_sram_wdat;
                        o_awaddr  <= SRAM_BASE + {13'd0, i_sram_addr[17:2], 3'b000};
                        o_awlen   <= 4'd0;
                        o_wlast   <= 1'b1;
                        o_wdata   <= {4{i_sram_wdat}};
                        o_wstrb   <= 8'b11 << {i_sram_addr[1:0], 1'b0};
                        o_awvalid <= 1'b1;
                        o_wvalid  <= 1'b1;
                        r_aw_done <= 1'b0;
                        r_w_done  <= 1'b0;
                        r_st      <= S_AW;
                    end else if (w_fill_go) begin
                        r_kind    <= K_FILL;
                        r_saddr   <= i_sram_addr;
                        r_beat    <= 1'b0;
                        o_araddr  <= SRAM_BASE + {13'd0, i_sram_addr[17:3], 4'b0000};
                        o_arlen   <= 4'd1;
                        o_arvalid <= 1'b1;
                        r_tag[w_line] <= '0;            // invalid until the line is in
                        r_st      <= S_AR;
                    end else if (w_rd_go && |w_hitv) begin
                        start_drain(w_hitv[1]);         // the read's line goes first
                    end else if (w_rd_go) begin            // a miss: fill its line
                        r_kind    <= K_MFILL;
                        r_mem_hi  <= i_mem_adr[2];
                        r_mword   <= i_mem_adr[4:3];
                        r_mbeat   <= 2'd0;
                        r_macked  <= 1'b0;
                        r_fidx    <= w_midx;
                        r_ftag    <= {1'b1, w_mtagv};
                        r_mtag[w_midx] <= '0;           // invalid until the line is in
                        o_araddr  <= line_addr(i_mem_bios, i_mem_adr);
                        o_arlen   <= 4'd3;
                        o_arvalid <= 1'b1;
                        r_st      <= S_AR;
                    end else if (!w_wr_take && (w_drn_closed || w_drn_open)) begin
                        start_drain(w_drn_closed ? !r_wb_open : r_wb_open);
                    end
                end

                S_AR: begin
                    if (i_arready) begin
                        o_arvalid <= 1'b0;
                        r_st      <= S_R;
                    end
                end

                S_R: begin
                    if (i_rvalid) begin
                        if (i_rresp != 2'b00) o_err <= 1'b1;
                        if (r_kind == K_FILL) begin
                            r_beat <= 1'b1;
                            if (i_rlast) begin
                                r_tag[r_saddr[SRAM_LINES+2:3]] <=
                                    {1'b1, r_saddr[17:SRAM_LINES+3]};
                                r_st <= S_IDLE;
                            end
                        end else begin                  // K_MFILL
                            r_mbeat <= r_mbeat + 2'd1;
                            if (!r_macked && r_mbeat == r_mword) begin
                                o_mem_rdat    <= r_mem_hi ? i_rdata[63:32] : i_rdata[31:0];
                                o_mem_rdat_hi <= i_rdata[63:32];
                                o_mem_ack     <= 1'b1;
                                r_macked      <= 1'b1;
                            end
                            if (i_rlast) begin
                                r_mtag[r_fidx] <= r_ftag;
                                r_st           <= S_IDLE;
                            end
                        end
                    end
                end

                S_AW: begin
                    if (o_awvalid && i_awready) begin
                        o_awvalid <= 1'b0;
                        r_aw_done <= 1'b1;
                    end
                    if (o_wvalid && i_wready) begin
                        if (o_wlast) begin
                            o_wvalid <= 1'b0;
                            r_w_done <= 1'b1;
                        end else begin                  // the buffer's next beat
                            r_wbeat <= w_wbeat_nx;
                            o_wdata <= r_wb_dat[r_drn][64 * w_wbeat_nx +: 64];
                            o_wstrb <= r_wb_be[r_drn][8 * w_wbeat_nx +: 8];
                            o_wlast <= w_wbeat_nx == r_wbeat_last;
                        end
                    end
                    if ((r_aw_done || (o_awvalid && i_awready)) &&
                        (r_w_done || (o_wvalid && i_wready && o_wlast))) r_st <= S_B;
                end

                S_B: begin
                    if (i_bvalid) begin
                        if (i_bresp != 2'b00) o_err <= 1'b1;
                        if (r_kind == K_WB) r_wb_v[r_drn] <= 1'b0;
                        r_st <= S_IDLE;
                    end
                end

                default: r_st <= S_IDLE;
            endcase

            // No handshake for TIMEOUT cycles: give the transaction up
            if (r_st != S_IDLE && r_st != S_CLEAR && r_tmo == TIMEOUT[31:0]) begin
                o_err     <= 1'b1;
                o_arvalid <= 1'b0;
                o_awvalid <= 1'b0;
                o_wvalid  <= 1'b0;
                if (r_kind == K_MFILL && !r_macked) begin  // the line stays invalid
                    o_mem_rdat    <= 32'd0;
                    o_mem_rdat_hi <= 32'd0;
                    o_mem_ack     <= 1'b1;
                end
                if (r_kind == K_WB) r_wb_v[r_drn] <= 1'b0;  // its writes are lost
                r_st <= S_IDLE;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Debug: the first error, and whether any transaction has completed
    //-----------------------------------------------------------------------------------
    wire  w_ev_rresp = (r_st == S_R) && i_rvalid && (i_rresp != 2'b00);
    wire  w_ev_bresp = (r_st == S_B) && i_bvalid && (i_bresp != 2'b00);
    wire  w_ev_tmo   = (r_st != S_IDLE) && (r_st != S_CLEAR) && (r_tmo == TIMEOUT[31:0]);
    always_ff @(posedge i_clk) begin
        if (w_hold && w_quiet) begin
            o_dbg <= 8'd0;
        end else begin
            if (o_dbg[7:6] == 2'd0 && (w_ev_tmo || w_ev_rresp || w_ev_bresp))
                o_dbg[7:1] <= {w_ev_tmo ? 2'd1 : w_ev_rresp ? 2'd2 : 2'd3, r_st, r_kind};
            if (((r_st == S_R) && i_rvalid && (i_rresp == 2'b00)) ||
                ((r_st == S_B) && i_bvalid && (i_bresp == 2'b00)))
                o_dbg[0] <= 1'b1;
        end
    end

    wire w_unused = &{1'b0, i_rid, i_bid, r_swdat, w_mkey[4:0]};

endmodule : ps1_ddr
`default_nettype wire
