//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sdram_512m16_controller.sv
//  Module:      sdram_512m16_controller
//  Target:      Sipeed TANG SDRAM V1.1 module on the I/O daughterboard (J4 / CONN A).
//  Source:      Ported from sdram_256m16_controller (same SDR engine); addressing scheme
//               follows the Sipeed reference controller
//               (github.com/ZiyangYE/LicheeTang25k_SDRAM).
//
//  Description:
//      Single-clock SDR SDRAM controller for the 64 MB (512 Mbit) TANG SDRAM V1.1 module.
//      The module is "dual-particle" -- two 256 Mbit x16 dies sharing one 16-bit DQ bus,
//      A[12:0], BA[1:0], CLK and control, with a SINGLE chip-select (CS0) and NO CKE pin
//      (CKE is tied high on the module; this controller's o_sd_cke is left unconnected by
//      the wrapper). The two dies are selected by the 10th column-address bit (A9): each
//      die exposes 9 column bits (A0-A8); A9 picks die 0 vs die 1. So electrically the
//      module is addressed as a standard 512 Mbit x16 part.
//
//      Device organisation (512 Mbit, 32M x 16):
//        Banks .......... 4    (BS[1:0])         Rows ... 8192 (A[12:0])
//        Columns ....... 1024  (A[9:0]; A9 = die-select)   DQ ..... 16 bit
//        Refresh ........ 8192 cycles / 64 ms -> tREFI ~= 7.8 us (shared across both dies)
//
//      The ONLY differences from sdram_256m16_controller are COL_BITS (9 -> 10) and the
//      command-address width (24 -> 25 bits = 32M halfwords = 64 MB). The JEDEC init,
//      AUTO-REFRESH, and single-halfword READ/WRITE-with-AUTO-PRECHARGE (A10=1, burst 1,
//      byte mask from i_cmd_wstrb) protocol is IDENTICAL -- see sdram_256m16_controller
//      for the full protocol description.
//
//      i_cmd_addr is a 16-bit-word (halfword) address {bank,row,col} =
//        addr[24:23], addr[22:10], addr[9:0].  (Full 25-bit = 32M halfwords = 64 MB.)
//
//      Bursts (BURST_LEN = 2, 4 or 8): the mode register programs that burst length
//      (sequential, A[2:0] = log2(BURST_LEN)), and every access is one burst of BURST_LEN
//      beats with AUTO-PRECHARGE. i_cmd_len (beats - 1) sets how many of them carry data:
//      write beats past it are masked (both DQM high) and read beats past it are not
//      returned. Beats stream one per clock. Write beat 0 is taken from i_cmd_wdata when the
//      command is accepted, and beat k from i_cmd_wdata in the cycle o_wr_beat = k during
//      the burst; read beat k comes out on o_rd_valid / o_rd_beat / o_rd_data. i_cmd_wstrb
//      applies to every beat. A burst covers the BURST_LEN-aligned block of columns that
//      holds i_cmd_addr, starting at i_cmd_addr and wrapping within the block (the SDRAM's
//      sequential burst order). BURST_LEN = 1 is the single-halfword controller exactly;
//      o_rd_valid then pulses with the one read beat, before o_rsp_valid. A burst fits in
//      one tREFI, so refresh still runs only between commands.
//
//      Chained reads (READ_BURSTS = 2 or 4, FEAT-043): a read with i_cmd_len >= BURST_LEN
//      reads (i_cmd_len >> log2(BURST_LEN)) + 1 bursts from one ACTIVE: each later burst is
//      a READ in the open row BURST_LEN clocks after the one before (seamless data), and
//      the last READ auto-precharges. Beat k is column base | ((col + k) mod
//      (BURST_LEN x READ_BURSTS)) of the aligned block that holds col; a chained read must
//      start on a BURST_LEN-aligned column. Writes are unchanged: at most BURST_LEN beats.
//
//  Verification status: lint-clean, and checked in simulation against the GX150 board's
//      behavioral SDRAM (make hvl_check in iadtm_fpga/altera/cyclone_iv/qmtech_ep4cgx150);
//      the dual-die A9-select mapping is per the reference and the module pinout, not yet
//      validated on hardware.
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`default_nettype none
module sdram_512m16_controller #(
    //---------------------------------//------------------------------------------------
    // Parameter                       // Description
    //---------------------------------//------------------------------------------------
    parameter int unsigned CLK_HZ     = 20_000_000, // controller clock [Hz], integer MHz
    parameter int unsigned BANK_BITS  = 2,          // BS width        (4 banks)
    parameter int unsigned ROW_BITS   = 13,         // row address     (A0-A12)
    parameter int unsigned COL_BITS   = 10,         // column address  (A0-A9; A9 = die-select)
    parameter int unsigned SA_BITS    = 13,         // SDRAM address-bus width (sd_a)
    parameter int unsigned DATA_BITS  = 16,         // DQ width
    parameter int unsigned T_PU_US    = 200,        // power-up stable-clock wait [us] (>=100)
    parameter int unsigned T_RCD_NS   = 20,         // ACTIVE -> READ/WRITE
    parameter int unsigned T_RP_NS    = 20,         // PRECHARGE period
    parameter int unsigned T_RFC_NS   = 66,         // AUTO-REFRESH cycle (>= tRC)
    parameter int unsigned T_WR_NS    = 14,         // write recovery (tDPL)
    parameter int unsigned T_REFI_NS  = 7_800,      // avg refresh interval (64ms / 8192)
    parameter int unsigned T_MRD_CYC  = 2,          // LOAD-MODE -> next command [clocks]
    parameter int unsigned CAS_LAT    = 2,          // CAS latency (mode register), 2 or 3
    parameter int unsigned RD_CAP_CYC = 1,          // extra read-capture delay over CAS_LAT
    parameter int unsigned BURST_LEN  = 1,          // beats per access: 1, 2, 4 or 8
    parameter int unsigned READ_BURSTS = 1,         // bursts one read may chain in its row: 1, 2 or 4
    parameter int unsigned ADDR_BITS  = BANK_BITS + ROW_BITS + COL_BITS, // = 25 (halfword addr)
    parameter int unsigned LEN_BITS   = (BURST_LEN * READ_BURSTS > 1) ? $clog2(BURST_LEN * READ_BURSTS) : 1
) (
    //---------------------------------//------------------------------------------------
    // Clock and reset                 // Description
    //---------------------------------//------------------------------------------------
    input  wire                       i_clk,        // controller clock
    input  wire                       i_rst_n,       // synchronous reset, active-low

    //---------------------------------//------------------------------------------------
    // Command interface (in)          // Description
    //---------------------------------//------------------------------------------------
    input  wire                       i_cmd_valid,  // command request strobe
    input  wire                       i_cmd_write,  // 1 = write, 0 = read
    input  wire [ADDR_BITS-1:0]       i_cmd_addr,   // halfword address {bank,row,col} (25-bit)
    input  wire [15:0]                i_cmd_wdata,  // write data
    input  wire [ 1:0]                i_cmd_wstrb,  // byte write-enables (1 = write that byte), every beat
    input  wire [LEN_BITS-1:0]        i_cmd_len,    // beats with data - 1 (0 when BURST_LEN = 1)
    output wire                       o_cmd_ready,  // can accept a command this cycle
    output wire [LEN_BITS-1:0]        o_wr_beat,    // write beat taken from i_cmd_wdata this cycle (0 outside a burst)

    //---------------------------------//------------------------------------------------
    // Response interface (out)        // Description
    //---------------------------------//------------------------------------------------
    output reg                        o_rsp_valid,  // response valid (1-cycle pulse)
    output reg  [15:0]                o_rsp_rdata,  // read data (beat 0), valid on o_rsp_valid
    output reg                        o_rd_valid,   // read beat valid (one pulse per beat with data)
    output reg  [LEN_BITS-1:0]        o_rd_beat,    // index of that beat
    output reg  [15:0]                o_rd_data,    // data of that beat
    output reg                        o_init_done,  // init sequence complete
    output wire                       o_busy,       // a command is in flight

    //---------------------------------//------------------------------------------------
    // SDRAM pin side                  // Description
    //---------------------------------//------------------------------------------------
    output wire                       o_sd_clk,     // SDRAM clock (inverted i_clk)
    output reg                        o_sd_cke,     // clock enable (module ties CKE high)
    output wire                       o_sd_cs_n,    // chip select          (active-low)
    output wire                       o_sd_ras_n,   // row address strobe   (active-low)
    output wire                       o_sd_cas_n,   // column address strobe(active-low)
    output wire                       o_sd_we_n,    // write enable         (active-low)
    output reg                        o_sd_ldqm,    // DQ0..7  mask (1 = masked)
    output reg                        o_sd_udqm,    // DQ8..15 mask (1 = masked)
    output reg  [BANK_BITS-1:0]       o_sd_bs,      // bank select
    output reg  [SA_BITS-1:0]         o_sd_a,       // address / mode-register bus
    inout  wire [DATA_BITS-1:0]       t_sd_dq       // bidirectional data bus
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int unsigned CLK_MHZ = CLK_HZ / 1_000_000;        // assumes integer-MHz clock

    // ns -> clock cycles, rounded up:  ceil(ns / (1000/MHz)) = ceil(ns*MHz/1000)
    `define NS2CYC(ns) (((ns) * CLK_MHZ + 999) / 1000)

    localparam int unsigned C_RCD  = `NS2CYC(T_RCD_NS);
    localparam int unsigned C_RP   = `NS2CYC(T_RP_NS);
    localparam int unsigned C_RFC  = `NS2CYC(T_RFC_NS);
    localparam int unsigned C_WR   = `NS2CYC(T_WR_NS);
    localparam int unsigned C_MRD  = T_MRD_CYC;
    localparam int unsigned C_PU   = T_PU_US * CLK_MHZ;
    localparam int unsigned C_REFI = (T_REFI_NS * CLK_MHZ) / 1000;

    localparam int unsigned NUM_INIT_REF = 8;
    localparam int unsigned A10          = 10;
    localparam int unsigned WAIT_W       = $clog2(C_PU + 1);
    localparam int unsigned REFI_W       = $clog2(C_REFI + 1);

    // Mode register: CAS latency in A[6:4]; burst length code log2(BURST_LEN) in A[2:0]
    // (sequential, A3 = 0; A9 = 0, so writes burst too)
    localparam int unsigned        BL_CODE  = $clog2(BURST_LEN);
    localparam logic [SA_BITS-1:0] MODE_REG = SA_BITS'((CAS_LAT << 4) | BL_CODE);

    localparam logic [3:0] CMD_NOP     = 4'b0111;
    localparam logic [3:0] CMD_ACTIVE  = 4'b0011;
    localparam logic [3:0] CMD_READ    = 4'b0101;
    localparam logic [3:0] CMD_WRITE   = 4'b0100;
    localparam logic [3:0] CMD_PRE     = 4'b0010;
    localparam logic [3:0] CMD_REFRESH = 4'b0001;
    localparam logic [3:0] CMD_LMR     = 4'b0000;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {
        ST_PU, ST_PRE_ALL, ST_INIT_REF, ST_MRS,
        ST_IDLE, ST_REF, ST_ACT, ST_READ_WAIT, ST_RECOVER,
        ST_WR_STREAM, ST_RD_STREAM          // write / read beats 1..BURST_LEN-1 of a burst
    } state_t;

    state_t                 r_state;
    logic [3:0]             r_cmd;
    logic [WAIT_W-1:0]      r_wait;
    logic [3:0]             r_init_ref;

    logic [REFI_W-1:0]      r_refi_cnt;
    logic                   r_ref_req;

    logic                   r_cmd_pending;
    logic                   r_hold_write;
    logic [BANK_BITS-1:0]   r_hold_bank;
    logic [ROW_BITS-1:0]    r_hold_row;
    logic [COL_BITS-1:0]    r_hold_col;
    logic [DATA_BITS-1:0]   r_hold_wdata;
    logic [1:0]             r_hold_wstrb;
    logic [LEN_BITS-1:0]    r_hold_len;         // beats with data - 1
    logic [LEN_BITS-1:0]    r_beat;             // beat of the burst in progress
    logic [LEN_BITS-1:0]    r_rd_last;          // last beat of the read in progress (bursts x BURST_LEN - 1)
    logic [2:0]             r_rd_more;          // chained READs still to issue
    logic [3:0]             r_rd_tmr;           // cycles until the next chained READ
    logic [COL_BITS-1:0]    r_rd_col;           // its column

    logic                   r_dq_oe;
    logic [DATA_BITS-1:0]   r_dq_out;
    logic [DATA_BITS-1:0]   r_dq_in;

    // Column of the next chained burst: step BURST_LEN, wrapping within the
    // (BURST_LEN x READ_BURSTS)-aligned block that holds the read's first column
    localparam logic [COL_BITS-1:0] RD_BLK_MASK = COL_BITS'(BURST_LEN * READ_BURSTS - 1);
    localparam logic [COL_BITS-1:0] RD_STEP     = COL_BITS'(BURST_LEN);
    function automatic logic [COL_BITS-1:0] rd_col(input logic [COL_BITS-1:0] c);
        return (c & ~RD_BLK_MASK) | ((c + RD_STEP) & RD_BLK_MASK);
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_cmd_ready = o_init_done & ~r_cmd_pending;
    assign o_busy      = r_cmd_pending;
    assign o_wr_beat   = (r_state == ST_WR_STREAM) ? r_beat : '0;

    wire w_accept = o_cmd_ready & i_cmd_valid;

    wire [BANK_BITS-1:0] w_req_bank = i_cmd_addr[COL_BITS+ROW_BITS +: BANK_BITS];
    wire [ROW_BITS-1:0]  w_req_row  = i_cmd_addr[COL_BITS          +: ROW_BITS];
    wire [COL_BITS-1:0]  w_req_col  = i_cmd_addr[0                 +: COL_BITS];

    assign o_sd_cs_n  = r_cmd[3];
    assign o_sd_ras_n = r_cmd[2];
    assign o_sd_cas_n = r_cmd[1];
    assign o_sd_we_n  = r_cmd[0];

    assign o_sd_clk = ~i_clk;

    assign t_sd_dq = r_dq_oe ? r_dq_out : {DATA_BITS{1'bz}};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REFRESH_TIMER
        if (!i_rst_n || !o_init_done) begin
            r_refi_cnt <= '0;
            r_ref_req  <= 1'b0;
        end
        else begin
            if (r_refi_cnt == REFI_W'(C_REFI - 1)) begin   // period = C_REFI clocks, never above T_REFI_NS
                r_refi_cnt <= '0;
                r_ref_req  <= 1'b1;
            end
            else begin
                r_refi_cnt <= r_refi_cnt + 1'b1;
            end
            if (r_state == ST_REF) r_ref_req <= 1'b0;
        end
    end : REFRESH_TIMER

    always_ff @(posedge i_clk) begin : CMD_ACCEPT
        if (!i_rst_n) begin
            r_cmd_pending <= 1'b0;
            r_hold_write  <= 1'b0;
            r_hold_bank   <= '0;
            r_hold_row    <= '0;
            r_hold_col    <= '0;
            r_hold_wdata  <= '0;
            r_hold_wstrb  <= 2'b00;
            r_hold_len    <= '0;
        end
        else begin
            if (w_accept) begin
                r_cmd_pending <= 1'b1;
                r_hold_write  <= i_cmd_write;
                r_hold_bank   <= w_req_bank;
                r_hold_row    <= w_req_row;
                r_hold_col    <= w_req_col;
                r_hold_wdata  <= i_cmd_wdata;
                r_hold_wstrb  <= i_cmd_wstrb;
                r_hold_len    <= i_cmd_len;
            end
            if (o_rsp_valid) r_cmd_pending <= 1'b0;
        end
    end : CMD_ACCEPT

    always_ff @(posedge i_clk) begin : SDRAM_FSM
        if (!i_rst_n) begin
            r_state     <= ST_PU;
            r_wait      <= WAIT_W'(C_PU - 1);
            r_init_ref  <= '0;
            r_cmd       <= CMD_NOP;
            o_sd_cke    <= 1'b0;
            o_sd_a      <= '0;
            o_sd_bs     <= '0;
            o_sd_ldqm   <= 1'b1;
            o_sd_udqm   <= 1'b1;
            o_init_done <= 1'b0;
            o_rsp_valid <= 1'b0;
            o_rsp_rdata <= '0;
            o_rd_valid  <= 1'b0;
            o_rd_beat   <= '0;
            o_rd_data   <= '0;
            r_beat      <= '0;
            r_rd_last   <= '0;
            r_rd_more   <= '0;
            r_rd_tmr    <= '0;
            r_rd_col    <= '0;
            r_dq_oe     <= 1'b0;
            r_dq_out    <= '0;
            r_dq_in     <= '0;
        end
        else begin
            r_cmd       <= CMD_NOP;
            o_sd_cke    <= 1'b1;
            o_sd_ldqm   <= 1'b0;
            o_sd_udqm   <= 1'b0;
            o_rsp_valid <= 1'b0;
            o_rd_valid  <= 1'b0;
            r_dq_oe     <= 1'b0;
            r_dq_in     <= t_sd_dq;

            if (r_wait != '0) begin
                r_wait <= r_wait - 1'b1;
            end
            else begin
                unique case (r_state)
                    //========================= INITIALISATION =========================
                    ST_PU: begin
                        r_cmd       <= CMD_PRE;
                        o_sd_a      <= '0;
                        o_sd_a[A10] <= 1'b1;
                        r_wait      <= WAIT_W'(C_RP - 1);
                        r_state     <= ST_PRE_ALL;
                    end
                    ST_PRE_ALL: begin
                        r_cmd      <= CMD_REFRESH;
                        r_init_ref <= 4'd1;
                        r_wait     <= WAIT_W'(C_RFC - 1);
                        r_state    <= ST_INIT_REF;
                    end
                    ST_INIT_REF: begin
                        if (r_init_ref < NUM_INIT_REF[3:0]) begin
                            r_cmd      <= CMD_REFRESH;
                            r_init_ref <= r_init_ref + 1'b1;
                            r_wait     <= WAIT_W'(C_RFC - 1);
                        end
                        else begin
                            r_cmd   <= CMD_LMR;
                            o_sd_bs <= '0;
                            o_sd_a  <= MODE_REG;
                            r_wait  <= WAIT_W'(C_MRD - 1);
                            r_state <= ST_MRS;
                        end
                    end
                    ST_MRS: begin
                        o_init_done <= 1'b1;
                        r_state     <= ST_IDLE;
                    end

                    //=========================== STEADY STATE ==========================
                    ST_IDLE: begin
                        if (r_ref_req) begin
                            r_cmd   <= CMD_REFRESH;
                            r_wait  <= WAIT_W'(C_RFC - 1);
                            r_state <= ST_REF;
                        end
                        else if (r_cmd_pending && !o_rsp_valid) begin
                            // !o_rsp_valid: r_cmd_pending clears one cycle after the
                            // response pulse (it lives in CMD_ACCEPT), so this guard
                            // stops the just-finished command being re-issued.
                            r_cmd   <= CMD_ACTIVE;
                            o_sd_bs <= r_hold_bank;
                            o_sd_a  <= SA_BITS'(r_hold_row);
                            r_wait  <= WAIT_W'(C_RCD - 1);
                            r_state <= ST_ACT;
                        end
                    end
                    ST_REF: begin
                        r_state <= ST_IDLE;
                    end

                    //============================== ACCESS =============================
                    ST_ACT: begin
                        o_sd_bs              <= r_hold_bank;
                        o_sd_a               <= '0;
                        o_sd_a[COL_BITS-1:0] <= r_hold_col;  // A[9:0] (A9 = die-select)
                        o_sd_a[A10]          <= 1'b1;        // AUTO-PRECHARGE
                        if (r_hold_write) begin
                            r_cmd     <= CMD_WRITE;
                            r_dq_oe   <= 1'b1;
                            r_dq_out  <= r_hold_wdata;
                            o_sd_ldqm <= ~r_hold_wstrb[0];
                            o_sd_udqm <= ~r_hold_wstrb[1];
                            if (BURST_LEN == 1) begin
                                r_wait  <= WAIT_W'(C_WR + C_RP - 1);
                                r_state <= ST_RECOVER;
                            end
                            else begin
                                r_beat  <= LEN_BITS'(1);
                                r_state <= ST_WR_STREAM;
                            end
                        end
                        else begin
                            // Bursts in this read: (i_cmd_len >> log2(BURST_LEN)) + 1. Each
                            // later one is a READ in the open row BURST_LEN clocks after the
                            // one before, so the data runs on without a gap; the last READ
                            // auto-precharges.
                            logic [LEN_BITS-1:0] v_nb;
                            v_nb = LEN_BITS'((32'(r_hold_len) >> BL_CODE) + 1);
                            o_sd_a[A10] <= (v_nb == LEN_BITS'(1));
                            r_cmd     <= CMD_READ;
                            r_rd_last <= LEN_BITS'(32'(v_nb) * BURST_LEN - 1);
                            r_rd_more <= 3'(32'(r_hold_len) >> BL_CODE);   // not from v_nb, which wraps at the longest read when BURST_LEN = 1
                            r_rd_tmr  <= 4'(BURST_LEN - 1);
                            r_rd_col  <= rd_col(r_hold_col);
                            r_wait    <= WAIT_W'(CAS_LAT + RD_CAP_CYC - 1);
                            r_state   <= ST_READ_WAIT;
                        end
                    end
                    ST_WR_STREAM: begin
                        // Beat r_beat: data from i_cmd_wdata (o_wr_beat = r_beat); beats
                        // past r_hold_len are masked
                        r_dq_oe   <= 1'b1;
                        r_dq_out  <= i_cmd_wdata;
                        o_sd_ldqm <= (r_beat > r_hold_len) | ~r_hold_wstrb[0];
                        o_sd_udqm <= (r_beat > r_hold_len) | ~r_hold_wstrb[1];
                        r_beat    <= r_beat + 1'b1;
                        if (r_beat == LEN_BITS'(BURST_LEN - 1)) begin
                            r_wait  <= WAIT_W'(C_WR + C_RP - 1);   // tWR from the last beat
                            r_state <= ST_RECOVER;
                        end
                    end
                    ST_READ_WAIT: begin
                        o_rsp_rdata <= r_dq_in;
                        o_rd_valid  <= 1'b1;                   // beat 0
                        o_rd_beat   <= '0;
                        o_rd_data   <= r_dq_in;
                        if (r_rd_last == '0) begin
                            r_wait  <= WAIT_W'(C_RP - 1);
                            r_state <= ST_RECOVER;
                        end
                        else begin
                            r_beat  <= LEN_BITS'(1);
                            r_state <= ST_RD_STREAM;
                        end
                    end
                    ST_RD_STREAM: begin
                        // Beat r_beat, one clock after the one before; returned if it is
                        // within r_hold_len
                        o_rd_valid <= (r_beat <= r_hold_len);
                        o_rd_beat  <= r_beat;
                        o_rd_data  <= r_dq_in;
                        r_beat     <= r_beat + 1'b1;
                        if (r_beat == r_rd_last) begin
                            r_wait  <= WAIT_W'(C_RP - 1);
                            r_state <= ST_RECOVER;
                        end
                    end
                    ST_RECOVER: begin
                        o_rsp_valid <= 1'b1;
                        r_state     <= ST_IDLE;
                    end

                    default: r_state <= ST_PU;
                endcase
            end

            // Chained READs (READ_BURSTS > 1): issued on their own timer, through the
            // timed waits of ST_READ_WAIT and the beats of ST_RD_STREAM, which issue no
            // command of their own
            if (r_rd_more != '0) begin
                if (r_rd_tmr == '0) begin
                    r_cmd                <= CMD_READ;
                    o_sd_bs              <= r_hold_bank;
                    o_sd_a               <= '0;
                    o_sd_a[COL_BITS-1:0] <= r_rd_col;
                    o_sd_a[A10]          <= (r_rd_more == 3'd1);   // auto-precharge on the last
                    r_rd_col             <= rd_col(r_rd_col);
                    r_rd_more            <= r_rd_more - 1'b1;
                    r_rd_tmr             <= 4'(BURST_LEN - 1);
                end
                else r_rd_tmr <= r_rd_tmr - 1'b1;
            end
        end
    end : SDRAM_FSM

    `undef NS2CYC

endmodule : sdram_512m16_controller
`default_nettype wire
