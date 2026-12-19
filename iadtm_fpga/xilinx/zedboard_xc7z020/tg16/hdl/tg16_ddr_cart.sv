//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_ddr_cart.sv
//  Module:      tg16_ddr_cart
//  Description:
//      The TG16's external cartridge bus (tg16 with EXTERNAL_CART_ENA) in the Zynq PS DDR,
//      over an AXI3 HP port (64 bits) on the master clock, through a direct-mapped,
//      write-through cache in block RAM. With CD_ENA the bus carries the Super System
//      Card's ROM and its Super RAM and CD RAM: 576 KB that do not fit the block RAM.
//
//      DDR layout (BASE, 4 MB):
//        BASE + 0 .. 1 MB - 1        the HuCard: banks $00-$7F, byte (bank x 8 KB + offset),
//                                    already mirrored to 1 MB (written there by the SD card's
//                                    loader while this is in reset, or by make program)
//        BASE + 1 MB + 0 .. 64 KB    CD RAM, banks $80-$87
//        BASE + 1 MB + 64 .. 256 KB  Super RAM, banks $68-$7F (over the HuCard's, unless i_hucard)
//        BASE + 2 MB .. 4 MB - 1     the Arcade Card's RAM (i_ac: i_adr is its byte)
//      The RAMs start as whatever the DDR holds. Writes to the HuCard are dropped.
//
//      Bus: the CPU holds i_cs, i_wr, i_adr and i_wdat through its cycle and ends it at a
//      clock with i_ena and o_ready. The cache's block RAM is read at i_adr every clock, so
//      a hit is ready a clock after the address appears (a fast CPU cycle is 3 clocks: no
//      wait). A miss fetches the 32-byte line (one INCR burst of 4 beats) once every
//      earlier write has its response, so the DDR is read after it is written; o_ready
//      stays low until the line is in. A write also needs its line (write-allocate: the
//      CPU's write strobe is low until the clock it ends the cycle, so the cache has seen
//      a read of the address first) and room in the write queue (WQ_DEPTH entries); at
//      i_ena the cached byte is updated and the byte goes to the DDR as a single-beat
//      write with one strobe. Writes are issued in order, several outstanding. o_ready
//      depends on registers only (no path from i_adr or i_wr, which the CPU drives from RDY).
//
//      Errors (o_err, sticky until reset): a response other than OKAY, or no handshake for
//      TIMEOUT clocks (ps7_init has not run, or the PS has not released the PL's AXI
//      reset): the transfer is given up (a read miss is then tried again).
//
//      Reset: the DDR port does not see it, so nothing in flight is dropped. A line being
//      fetched is fetched to its end and the writes queued are finished; only then does
//      o_busy fall (o_ready is low all through). Without this, beats of the old burst
//      stay at the port and become the first line after the reset, and every later line
//      is wrong (the bench resets in the middle of traffic). o_quiet: nothing is in flight,
//      so with i_rst_n low another master may have the port until i_rst_n rises.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_ddr_cart
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CACHE_ADR = 16,      // Cache bytes, log 2 (64 KB)
    parameter logic [31:0] BASE      = 32'h1000_0000, // The HuCard's byte 0 in the DDR
    parameter int          WQ_ADR    = 3,       // Write queue entries, log 2
    parameter bit          CD_RAM    = 1'b1,    // Super RAM and CD RAM (0: banks $68-$87 are the HuCard's)
    parameter int          TIMEOUT   = 1 << 20  // Clocks without a handshake: an error
)
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock, also the AXI clock
    input  wire           i_rst_n,              // Active-low synchronous reset: clears the cache
    //------------------------------------------//---------------------------------------
    // tg16 external cartridge bus              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_cs,                 // A HuCard, Super RAM or CD RAM address
    input  wire           i_wr,                 // A write
    input  wire  [20:0]   i_adr,                // Physical address, or the Arcade RAM's byte
    input  wire           i_hucard,             // A plain HuCard: banks $68-$7F are its own, not Super
                                                // RAM. Changes only while i_rst_n is low
    input  wire           i_ac,                 // The Arcade Card's RAM (tg16 o_cart_ac)
    input  wire  [7:0]    i_wdat,               // Write data
    output logic [7:0]    o_rdat,               // Read data
    output logic          o_ready,              // The cycle can end
    input  wire           i_ena,                // The CPU ends its cycle here if o_ready
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_busy,               // Clearing the cache after reset
    output logic          o_quiet,              // No burst or write in flight at the AXI port
    output logic          o_err,                // AXI error or timeout (sticky)
    output logic          o_fill,               // A line is being fetched
    //------------------------------------------//---------------------------------------
    // AXI3 master, 64-bit (to S_AXI_HP0)       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]   o_araddr,
    output logic          o_arvalid,
    input  wire           i_arready,
    output logic [3:0]    o_arlen,
    input  wire  [63:0]   i_rdata,
    input  wire  [1:0]    i_rresp,
    input  wire           i_rlast,
    input  wire           i_rvalid,
    output logic          o_rready,
    output logic [31:0]   o_awaddr,
    output logic          o_awvalid,
    input  wire           i_awready,
    output logic [63:0]   o_wdata,
    output logic [7:0]    o_wstrb,
    output logic          o_wvalid,
    input  wire           i_wready,
    input  wire  [1:0]    i_bresp,
    input  wire           i_bvalid,
    output logic          o_bready
);

    localparam int LINE_ADR = 5;                        // 32-byte lines: 4 beats of 8 bytes
    localparam int LINES    = 1 << (CACHE_ADR - LINE_ADR);
    localparam int WORDS    = 1 << (CACHE_ADR - 3);
    localparam int IDX_W    = CACHE_ADR - LINE_ADR;
    localparam int OFF_W    = 22;                       // The 4 MB DDR window
    localparam int TAG_W    = OFF_W - CACHE_ADR;
    localparam int WD_W     = CACHE_ADR - 3;
    localparam int TO_W     = $clog2(TIMEOUT + 1);
    localparam int WQ_DEPTH = 1 << WQ_ADR;

    //-----------------------------------------------------------------------------------
    // The bus address in the DDR window (22 bits); bit 21 or 20 set: a RAM (cached writes)
    //-----------------------------------------------------------------------------------
    wire        w_sram  = CD_RAM && !i_hucard && (i_adr[20:13] >= 8'h68) && (i_adr[20:13] <= 8'h7F);
    wire        w_cdram = CD_RAM && (i_adr[20:16] == 5'b10000);
    wire [OFF_W-1:0] w_off = i_ac    ? {1'b1, i_adr} :
                             w_cdram ? {2'b01, 4'd0, i_adr[15:0]} :
                             w_sram  ? {2'b01, 2'd0, i_adr[17:0]} :
                                       {2'b00, i_adr[19:0]};

    //-----------------------------------------------------------------------------------
    // Cache memories: eight byte lanes of 64-bit words, and {valid, tag} per line
    //-----------------------------------------------------------------------------------
    logic [7:0][7:0]   r_word_q;
    logic [TAG_W:0]    r_tag_q;
    logic [OFF_W-1:0]  r_off_q;
    wire               w_ram_q = r_off_q[21] || r_off_q[20];    // A RAM, not the HuCard
    logic              r_clean_q;                       // Last clock's reads saw no write

    logic [7:0]        w_lane_we;
    logic [WD_W-1:0]   w_lane_wadr;
    logic [7:0][7:0]   w_lane_wdat;
    logic              w_tag_we;
    logic [IDX_W-1:0]  w_tag_wadr;
    logic [TAG_W:0]    w_tag_wdat;

    for (genvar k = 0; k < 8; k++) begin : LANE
        logic [7:0] mem [0:WORDS-1];
        always_ff @(posedge i_clk) begin
            r_word_q[k] <= mem[w_off[CACHE_ADR-1:3]];
            if (w_lane_we[k]) mem[w_lane_wadr] <= w_lane_wdat[k];
        end
    end : LANE

    logic [TAG_W:0]    r_tag [0:LINES-1];
    always_ff @(posedge i_clk) begin : TAG_RAM
        r_tag_q <= r_tag[w_off[CACHE_ADR-1:LINE_ADR]];
        if (w_tag_we) r_tag[w_tag_wadr] <= w_tag_wdat;
    end : TAG_RAM

    wire w_hit_q = (r_tag_q == {1'b1, r_off_q[OFF_W-1:CACHE_ADR]});
    wire w_same  = (r_off_q == w_off);

    assign o_rdat = r_word_q[r_off_q[2:0]];

    //-----------------------------------------------------------------------------------
    // Read side: clear the tags after reset, then fetch a line on each miss
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { R_CLEAR, R_IDLE, R_ADDR, R_DATA } rstate_t;
    rstate_t           r_rst = R_CLEAR;
    logic [IDX_W-1:0]  r_clr = '0;
    logic [IDX_W-1:0]  r_fill_idx;
    logic [TAG_W-1:0]  r_fill_tag;
    logic [1:0]        r_beat = '0;
    logic [TO_W-1:0]   r_rto = '0;
    logic              r_rerr = 1'b0;
    logic              r_rst_pend = 1'b0;                      // Reset during a fetch: clear after it
    wire               w_rd_out = (r_rst == R_ADDR) || (r_rst == R_DATA);

    // Write queue state (below)
    logic              w_wq_empty, w_wq_full, w_wr_idle;

    // o_ready comes from registers only: the HuC6280's write strobe and (as the netlist
    // sees it) its address depend on RDY in the same clock, so anything combinational from
    // i_wr or i_adr here would close a loop through the CPU. It is the line of the address
    // a clock old; the CPU holds its address for at least two clocks before it ends a cycle,
    // so that is the address it ends the cycle on. A write needs its line too (the CPU's
    // strobe is low until the cycle ends, so the cache sees a read and fetches it first).
    wire w_look   = (r_rst == R_IDLE) && !r_rst_pend && r_clean_q && w_same;   // The tag check is valid
    wire w_commit = i_ena && i_cs && i_wr && o_ready;           // The CPU writes now
    wire w_wr_hit = w_commit && w_ram_q;                    // ... a RAM byte (cached)
    wire w_miss   = i_cs && w_look && !w_hit_q && w_wr_idle;

    assign o_ready = (r_rst == R_IDLE) && !r_rst_pend && r_clean_q && w_hit_q && !w_wq_full;
    assign o_fill  = (r_rst == R_ADDR) || (r_rst == R_DATA);

    wire w_fill_we = (r_rst == R_DATA) && i_rvalid;
    assign w_lane_we   = w_fill_we ? 8'hFF : w_wr_hit ? (8'h01 << r_off_q[2:0]) : 8'h00;
    assign w_lane_wadr = w_fill_we ? {r_fill_idx, r_beat} : r_off_q[CACHE_ADR-1:3];
    assign w_lane_wdat = w_fill_we ? i_rdata : {8{i_wdat}};
    assign w_tag_we    = (r_rst == R_CLEAR) || (w_fill_we && i_rlast);
    assign w_tag_wadr  = (r_rst == R_CLEAR) ? r_clr : r_fill_idx;
    assign w_tag_wdat  = (r_rst == R_CLEAR) ? '0 : {1'b1, r_fill_tag};

    assign o_araddr  = BASE + {10'd0, r_fill_tag, r_fill_idx, 5'd0};
    assign o_arvalid = (r_rst == R_ADDR);
    assign o_arlen   = 4'd3;
    assign o_rready  = (r_rst == R_DATA);

    always_ff @(posedge i_clk) begin : READ_SIDE
        r_off_q   <= w_off;
        r_clean_q <= !(|w_lane_we) && !w_tag_we;
        if (!i_rst_n && !w_rd_out) begin
            r_rst      <= R_CLEAR;
            r_rst_pend <= 1'b0;
            r_clr      <= '0;
            r_beat     <= '0;
            r_rto      <= '0;
            r_rerr     <= 1'b0;
        end
        else begin
            if (!i_rst_n) r_rst_pend <= 1'b1;               // After the fetch in progress
            case (r_rst)
                R_CLEAR: begin                              // ... and the writes in flight
                    r_rerr <= 1'b0;
                    if (r_clr != IDX_W'(LINES - 1)) r_clr <= r_clr + 1'b1;
                    else if (w_wr_idle) r_rst <= R_IDLE;
                end
                R_IDLE: if (r_rst_pend) begin
                    r_rst_pend <= 1'b0; r_clr <= '0; r_rst <= R_CLEAR;
                end
                else if (w_miss) begin
                    r_fill_idx <= r_off_q[CACHE_ADR-1:LINE_ADR];
                    r_fill_tag <= r_off_q[OFF_W-1:CACHE_ADR];
                    r_beat     <= '0;
                    r_rto      <= '0;
                    r_rst      <= R_ADDR;
                end
                R_ADDR: begin
                    r_rto <= r_rto + 1'b1;
                    if (i_arready) begin
                        r_rto <= '0; r_rst <= R_DATA;
                    end
                    else if (r_rto == TO_W'(TIMEOUT)) begin
                        r_rerr <= 1'b1; r_rst <= R_IDLE;
                    end
                end
                R_DATA: begin
                    r_rto <= r_rto + 1'b1;
                    if (i_rvalid) begin
                        r_rto  <= '0;
                        r_beat <= r_beat + 2'd1;
                        if (i_rresp != 2'b00) r_rerr <= 1'b1;
                        if (i_rlast) r_rst <= R_IDLE;
                    end
                    else if (r_rto == TO_W'(TIMEOUT)) begin
                        r_rerr <= 1'b1; r_rst <= R_IDLE;
                    end
                end
                default: r_rst <= R_IDLE;
            endcase
        end
    end : READ_SIDE

    //-----------------------------------------------------------------------------------
    // Write side: a queue of {word address, lane, byte}; the head goes out as one beat
    // with one strobe (address and data together), then waits only for its response count
    //-----------------------------------------------------------------------------------
    logic [OFF_W-1:3]  r_wq_adr  [0:WQ_DEPTH-1];        // RAM word (window bits 21:3)
    logic [2:0]        r_wq_lane [0:WQ_DEPTH-1];
    logic [7:0]        r_wq_dat  [0:WQ_DEPTH-1];
    logic [WQ_ADR:0]   r_wq_wp = '0, r_wq_rp = '0;
    logic              r_aw_done = 1'b0, r_w_done = 1'b0;
    logic [3:0]        r_b_out = '0;                         // Writes issued, response not yet in
    logic [TO_W-1:0]   r_wto = '0, r_bto = '0;
    logic              r_werr = 1'b0;

    wire [WQ_ADR-1:0] w_head = r_wq_rp[WQ_ADR-1:0];
    assign w_wq_empty = (r_wq_wp == r_wq_rp);
    assign w_wq_full  = (r_wq_wp == {!r_wq_rp[WQ_ADR], r_wq_rp[WQ_ADR-1:0]});
    assign w_wr_idle  = w_wq_empty && (r_b_out == 4'd0);

    wire w_issue = !w_wq_empty && (r_b_out != 4'hF);
    assign o_awvalid = w_issue && !r_aw_done;
    assign o_wvalid  = w_issue && !r_w_done;
    assign o_awaddr  = BASE + {10'd0, r_wq_adr[w_head], 3'd0};   // BASE + the RAM byte
    assign o_wdata   = {8{r_wq_dat[w_head]}};
    assign o_wstrb   = 8'h01 << r_wq_lane[w_head];
    assign o_bready  = 1'b1;

    wire w_aw_now = r_aw_done || i_awready;
    wire w_w_now  = r_w_done  || i_wready;
    wire w_pop    = w_issue && w_aw_now && w_w_now;

    always_ff @(posedge i_clk) begin : WRITE_SIDE
        if (w_commit && w_ram_q) begin
            r_wq_adr [r_wq_wp[WQ_ADR-1:0]] <= r_off_q[OFF_W-1:3];
            r_wq_lane[r_wq_wp[WQ_ADR-1:0]] <= r_off_q[2:0];
            r_wq_dat [r_wq_wp[WQ_ADR-1:0]] <= i_wdat;
        end
        begin                                       // (no reset: what is queued is finished)
            if (w_commit && w_ram_q) r_wq_wp <= r_wq_wp + 1'b1;
            // Issue the head
            if (w_pop) begin
                r_wq_rp <= r_wq_rp + 1'b1; r_aw_done <= 1'b0; r_w_done <= 1'b0; r_wto <= '0;
            end
            else if (w_issue) begin
                if (i_awready) r_aw_done <= 1'b1;
                if (i_wready)  r_w_done  <= 1'b1;
                r_wto <= r_wto + 1'b1;
                if (r_wto == TO_W'(TIMEOUT)) begin              // Give the write up
                    r_werr <= 1'b1; r_wq_rp <= r_wq_rp + 1'b1;
                    r_aw_done <= 1'b0; r_w_done <= 1'b0; r_wto <= '0;
                end
            end
            // Responses
            r_b_out <= r_b_out + 4'(w_pop) - 4'(i_bvalid && (r_b_out != 4'd0));
            if (i_bvalid && i_bresp != 2'b00) r_werr <= 1'b1;
            if (r_b_out == 4'd0 || i_bvalid) r_bto <= '0;
            else begin
                r_bto <= r_bto + 1'b1;
                if (r_bto == TO_W'(TIMEOUT)) begin r_werr <= 1'b1; r_b_out <= '0; end
            end
            if (!i_rst_n || (r_rst == R_CLEAR)) r_werr <= 1'b0;
        end
    end : WRITE_SIDE

    assign o_busy = (r_rst == R_CLEAR) || r_rst_pend;
    assign o_quiet = !w_rd_out && w_wr_idle;
    assign o_err  = r_rerr || r_werr;

endmodule
`default_nettype wire
