//---------------------------------------------------------------------------------------
// File Name: ps1_ddr.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 memories in external DDR, over one AXI3 master (64 bits)
//      For a ps1 built with EXT_MEM = 1: main RAM, BIOS and sound RAM live in a DDR
//      reached through an AXI3 slave such as the Zynq's S_AXI_HP0 (zedboard_ps7_hp0),
//      at RAM_BASE, BIOS_BASE and SRAM_BASE. All on i_clk, ps1's own clock.
//
//      One AXI transaction is in flight at a time, so accesses complete in the order
//      they are taken; when both wait, the SPU goes first.
//        * Main RAM and BIOS (ps1's o_mem_* port): each access is one 8-byte beat at
//          BASE + the byte address with bits 2:0 clear, taking or giving the word that
//          address bit 2 picks; i_mem_ack-style o_mem_ack pulses with the R or B
//          response. A new access starts only after the last one's acknowledgement.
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
//      The cache's contents are not cleared by reset; its tags are, over 2^SRAM_LINES
//      cycles after reset (o_busy), during which nothing is taken: hold the PS1 in
//      reset until o_busy falls.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_ddr
#(
    parameter logic [31:0] RAM_BASE   = 32'h0100_0000,  // main RAM (2 MB)
    parameter logic [31:0] BIOS_BASE  = 32'h0120_0000,  // BIOS (512 KB)
    parameter logic [31:0] SRAM_BASE  = 32'h0140_0000,  // sound RAM (512 KB)
    parameter int          SRAM_LINES = 8,              // cache lines, log 2 (16 bytes each)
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
    output logic [ 7:0] o_dbg,          // For a board's LEDs: {first error's cause (1 timeout,
                                        // 2 RRESP, 3 BRESP), its state, its access kind
                                        // (0 CPU, 1 fill, 2 SPU write)}, bit 0 a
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

    typedef enum logic [2:0] { S_CLEAR, S_IDLE, S_AR, S_R, S_AW, S_B } state_t;
    typedef enum logic [1:0] { K_MEM, K_FILL, K_SWR } kind_t;

    state_t      r_st;
    kind_t       r_kind;
    logic [31:0] r_tmo;
    logic        r_beat;                    // fill: which beat
    logic        r_aw_done, r_w_done;       // write: address and data handshakes
    logic        r_mem_hi;                  // the CPU word is the beat's upper half
    logic        r_mem_last_ack;            // o_mem_ack was high last cycle

    assign o_spu_axi = (r_st == S_AR || r_st == S_R || r_st == S_AW || r_st == S_B)
                    && (r_kind != K_MEM);

    //-----------------------------------------------------------------------------------
    // Sound RAM cache
    //-----------------------------------------------------------------------------------
    logic [TAGW:0]   r_tag  [0:LINES-1];    // {valid, tag} (distributed)
    logic [SRAM_LINES-1:0] r_clr;

    wire  [SRAM_LINES-1:0] w_line = i_sram_addr[SRAM_LINES+2:3];
    wire  [TAGW-1:0]       w_tag  = i_sram_addr[17:SRAM_LINES+3];
    wire                   w_hit  = r_tag[w_line] == {1'b1, w_tag};

    logic [17:0] r_saddr;                   // the sound RAM request being served
    logic [15:0] r_swdat;

    // A read hit is taken at once unless the line is being filled; a write when idle;
    // a miss starts a fill when idle
    wire  w_srd_hit = i_sram_re && w_hit && !(r_st == S_R && r_kind == K_FILL);
    wire  w_swr_go  = i_sram_we && r_st == S_IDLE;
    wire  w_fill_go = i_sram_re && !w_hit && r_st == S_IDLE;
    wire  w_mem_go  = i_mem_sel && (i_mem_we || i_mem_re) && !r_mem_last_ack && !o_mem_ack
                   && r_st == S_IDLE && !i_sram_we && !(i_sram_re && !w_hit);

    assign o_sram_rdy = w_srd_hit || w_swr_go;
    assign o_busy     = (r_st == S_CLEAR);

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
    assign o_awlen   = 4'd0;
    assign o_awsize  = 2'b11;
    assign o_awburst = 2'b01;
    assign o_wid     = 6'd0;
    assign o_wlast   = 1'b1;
    assign o_rready  = (r_st == S_R);
    assign o_bready  = (r_st == S_B);

    function automatic logic [31:0] mem_addr(input logic bios, input logic [20:0] adr);
        return (bios ? BIOS_BASE + {13'd0, adr[18:3], 3'b000}
                     : RAM_BASE  + {11'd0, adr[20:3], 3'b000});
    endfunction

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_st           <= S_CLEAR;
            r_clr          <= '0;
            r_kind         <= K_MEM;
            r_tmo          <= 32'd0;
            r_beat         <= 1'b0;
            r_aw_done      <= 1'b0;
            r_w_done       <= 1'b0;
            r_mem_hi       <= 1'b0;
            r_mem_last_ack <= 1'b0;
            o_mem_ack      <= 1'b0;
            o_mem_rdat     <= 32'd0;
            o_err          <= 1'b0;
            o_arvalid      <= 1'b0;
            o_awvalid      <= 1'b0;
            o_wvalid       <= 1'b0;
            o_araddr       <= 32'd0;
            o_arlen        <= 4'd0;
            o_awaddr       <= 32'd0;
            o_wdata        <= 64'd0;
            o_wstrb        <= 8'd0;
            r_saddr        <= 18'd0;
            r_swdat        <= 16'd0;
        end else begin
            o_mem_ack      <= 1'b0;
            r_mem_last_ack <= o_mem_ack;
            r_tmo          <= (r_st == S_IDLE || r_st == S_CLEAR) ? 32'd0 : r_tmo + 32'd1;

            case (r_st)
                S_CLEAR: begin
                    r_tag[r_clr] <= '0;
                    r_clr        <= r_clr + 1'b1;
                    if (&r_clr) r_st <= S_IDLE;
                end

                S_IDLE: begin
                    if (w_swr_go) begin
                        r_kind    <= K_SWR;
                        r_saddr   <= i_sram_addr;
                        r_swdat   <= i_sram_wdat;
                        o_awaddr  <= SRAM_BASE + {13'd0, i_sram_addr[17:2], 3'b000};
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
                    end else if (w_mem_go) begin
                        r_kind    <= K_MEM;
                        r_mem_hi  <= i_mem_adr[2];
                        if (i_mem_we) begin
                            o_awaddr  <= mem_addr(1'b0, i_mem_adr);
                            o_wdata   <= {2{i_mem_wdat}};
                            o_wstrb   <= i_mem_adr[2] ? {i_mem_byte_en, 4'b0000}
                                                      : {4'b0000, i_mem_byte_en};
                            o_awvalid <= 1'b1;
                            o_wvalid  <= 1'b1;
                            r_aw_done <= 1'b0;
                            r_w_done  <= 1'b0;
                            r_st      <= S_AW;
                        end else begin
                            o_araddr  <= mem_addr(i_mem_bios, i_mem_adr);
                            o_arlen   <= 4'd0;
                            o_arvalid <= 1'b1;
                            r_st      <= S_AR;
                        end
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
                        end else begin
                            o_mem_rdat <= r_mem_hi ? i_rdata[63:32] : i_rdata[31:0];
                            o_mem_ack  <= 1'b1;
                            r_st       <= S_IDLE;
                        end
                    end
                end

                S_AW: begin
                    if (i_awready) o_awvalid <= 1'b0;
                    if (i_wready)  o_wvalid  <= 1'b0;
                    if ((r_aw_done || i_awready) && (r_w_done || i_wready)) r_st <= S_B;
                    if (i_awready) r_aw_done <= 1'b1;
                    if (i_wready)  r_w_done  <= 1'b1;
                end

                S_B: begin
                    if (i_bvalid) begin
                        if (i_bresp != 2'b00) o_err <= 1'b1;
                        if (r_kind == K_MEM) o_mem_ack <= 1'b1;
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
                if (r_kind == K_MEM) begin
                    o_mem_rdat <= 32'd0;
                    o_mem_ack  <= 1'b1;
                end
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
        if (!i_rst_n) begin
            o_dbg <= 8'd0;
        end else begin
            if (o_dbg[7:6] == 2'd0 && (w_ev_tmo || w_ev_rresp || w_ev_bresp))
                o_dbg[7:1] <= {w_ev_tmo ? 2'd1 : w_ev_rresp ? 2'd2 : 2'd3, r_st, r_kind};
            if (((r_st == S_R) && i_rvalid && (i_rresp == 2'b00)) ||
                ((r_st == S_B) && i_bvalid && (i_bresp == 2'b00)))
                o_dbg[0] <= 1'b1;
        end
    end

    wire w_unused = &{1'b0, i_rid, i_bid, r_swdat};

endmodule : ps1_ddr
`default_nettype wire
