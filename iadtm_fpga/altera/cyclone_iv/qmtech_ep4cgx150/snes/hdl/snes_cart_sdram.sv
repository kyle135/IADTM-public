//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_cart_sdram.sv
//  Module:      snes_cart_sdram
//  Description:
//      Cartridge ROM in the core board's 256 Mbit x16 SDR SDRAM, for snes_board. snes has
//      no wait states: after the A-bus address changes on a master edge, its DMA registers
//      the byte on the 4th master edge after (the CPU later still), so the word has to be
//      in o_word before then. This engine runs on i_clk2, twice the master clock with its
//      rising edges aligned, and does that:
//        - A new ROM word starts at once: ACTIVE on the first i_clk2 edge after the change,
//          READ with auto precharge on the next, CAS latency 2, and the word is registered
//          4 edges after the ACTIVE: 5 i_clk2 edges after the change.
//        - An AUTO REFRESH starts only on the i_clk2 edges between master edges, only when
//          no read is waiting, and not until a read's data has left the bus (3 edges after
//          the READ). A read then waits at most one edge behind a refresh or an earlier
//          read: 6 edges, 3 master clocks, half a master clock inside the limit. (A
//          refresh allowed on any edge could start on the edge of a change it has not yet
//          seen and make that 7 edges, still inside the limit with no margin.)
//        - A byte within the word already held needs no read: o_word holds both bytes and
//          the master side picks one with address bit 0.
//      Loader writes (one word, auto precharge) run when no read is waiting. Any write
//      forgets the word held, so the first read after loading goes to the SDRAM.
//
//      i_ph is a register in the master domain that toggles every master clock; comparing
//      it with its last sample tells this domain which edges fall between master edges. The
//      inputs from the master domain change only on master edges, so the paths between the
//      two clocks are ordinary synchronous ones.
//
//      SDRAM use: ROM word w at bank 0, row w[20:9], column w[8:0]; burst length 1;
//      o_sd_clk is i_clk2 inverted, so the SDRAM latches commands half a period after
//      they change and read data is captured on the edge CL clocks after the READ.
//      At 42.95 MHz: tRCD 20 ns fits 1 clock, tRC 60 ns 3, tRFC 66 ns 3.
//
//  Date:        2026-11-08
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_cart_sdram
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CLK2_KHZ  = 42_955,  // i_clk2 frequency [kHz]
    parameter int          T_PU_US   = 200,     // Power-up wait [us]
    parameter int          T_REFI_NS = 7_800,   // Average refresh interval [ns]
    parameter int          C_RFC     = 3,       // AUTO REFRESH to next command [clocks]
    parameter int          C_RP      = 1        // PRECHARGE to next command [clocks]
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk2,               // [CLK] Twice the master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ph,                 // Toggles every master clock
    //------------------------------------------//---------------------------------------
    // ROM reads (master domain)                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rd_sel,             // The A-bus address is in ROM
    input  wire  [21:1]   i_rd_word,            // ROM word of the A-bus address
    output logic [15:0]   o_word,               // The word last read
    //------------------------------------------//---------------------------------------
    // Loader writes (master domain)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_wr_tgl,             // Toggles to request a write
    input  wire  [21:1]   i_wr_word,            // Word, held until acknowledged
    input  wire  [15:0]   i_wr_dat,             // Data, held until acknowledged
    output logic          o_wr_ack,             // Follows i_wr_tgl once written
    output logic          o_ready,              // Initialised
    //------------------------------------------//---------------------------------------
    // SDRAM pins                               // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_sd_clk,             // SDRAM clock
    output logic          o_sd_cke,             // Clock enable
    output wire           o_sd_cs_n,            // Chip select
    output wire           o_sd_ras_n,           // Row address strobe
    output wire           o_sd_cas_n,           // Column address strobe
    output wire           o_sd_we_n,            // Write enable
    output logic          o_sd_dqm,             // Both byte masks
    output logic [1:0]    o_sd_ba,              // Bank
    output logic [12:0]   o_sd_a,               // Address
    output wire  [15:0]   o_sd_dq,              // Write data
    output logic          o_sd_dq_oe,           // Drive o_sd_dq
    input  wire  [15:0]   i_sd_dq               // Read data
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int C_PU    = T_PU_US * CLK2_KHZ / 1000;
    localparam int C_REFI  = T_REFI_NS * CLK2_KHZ / 1_000_000 - 1;  // a little under
    localparam int WAIT_W  = $clog2(C_PU + 1);
    localparam int REFI_W  = $clog2(C_REFI + 1);
    localparam int A10     = 10;
    localparam logic [12:0] MODE_REG = 13'h020;           // CAS latency 2, burst length 1

    localparam logic [3:0] CMD_NOP     = 4'b0111;
    localparam logic [3:0] CMD_ACTIVE  = 4'b0011;
    localparam logic [3:0] CMD_READ    = 4'b0101;
    localparam logic [3:0] CMD_WRITE   = 4'b0100;
    localparam logic [3:0] CMD_PRE     = 4'b0010;
    localparam logic [3:0] CMD_REFRESH = 4'b0001;
    localparam logic [3:0] CMD_LMR     = 4'b0000;

    typedef enum logic [2:0] {
        ST_PU, ST_PRE, ST_INIT_REF, ST_IDLE, ST_READ, ST_WRITE
    } state_t;

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t        r_state;
    logic [3:0]    r_cmd;
    logic [WAIT_W-1:0] r_wait;                  // Clocks before the next command
    logic [3:0]    r_init_ref;                  // Initial refreshes left
    logic [REFI_W-1:0] r_refi;                  // Refresh interval count
    logic [3:0]    r_ref_owed;                  // Refreshes due
    logic          r_ph_q;                      // i_ph one edge ago
    logic          r_held;                      // r_word_held is the word being read
    logic [21:1]   r_word_held;                 // Word of the last ACTIVE for a read
    logic [8:0]    r_col;                       // Column of the access in progress
    logic [2:0]    r_cap;                       // Read capture pipeline
    logic [15:0]   r_dq;                        // DQ, sampled every edge
    logic [15:0]   r_dq_out;

    // Wire / connectivity signals
    wire           w_between;                   // This edge falls between master edges
    wire           w_rd_new;                    // A read is waiting
    wire           w_wr_new;                    // A write is waiting
    wire           w_refi_end;                  // A refresh interval ends
    wire           w_ref_sent;                  // An AUTO REFRESH went out last edge

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_between  = (i_ph != r_ph_q);
    assign w_rd_new   = i_rd_sel && (!r_held || (i_rd_word != r_word_held));
    assign w_wr_new   = (i_wr_tgl != o_wr_ack);
    assign w_refi_end = (r_refi == REFI_W'(C_REFI - 1));
    assign w_ref_sent = (r_cmd == CMD_REFRESH);
    assign o_sd_clk   = !i_clk2;
    assign o_sd_cs_n  = r_cmd[3];
    assign o_sd_ras_n = r_cmd[2];
    assign o_sd_cas_n = r_cmd[1];
    assign o_sd_we_n  = r_cmd[0];
    assign o_sd_dq    = r_dq_out;

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk2) begin : CAPTURE
        r_dq   <= i_sd_dq;
        r_ph_q <= i_ph;
        if (!i_rst_n) begin
            r_cap  <= '0;
            o_word <= '0;
        end
        else begin
            // READ issued, then data on the bus at the CL-th edge, then registered
            r_cap <= {r_cap[1:0], (r_state == ST_READ) && (r_wait == '0)};
            if (r_cap[2]) o_word <= r_dq;
        end
    end : CAPTURE

    always_ff @(posedge i_clk2) begin : REFRESH_DUE
        if (!i_rst_n || !o_ready) begin
            r_refi     <= '0;
            r_ref_owed <= '0;
        end
        else begin
            // One more owed each interval, one fewer for each AUTO REFRESH sent
            r_refi <= w_refi_end ? '0 : r_refi + 1'b1;
            if (w_refi_end && !w_ref_sent && (r_ref_owed != 4'hF)) r_ref_owed <= r_ref_owed + 4'd1;
            else if (!w_refi_end && w_ref_sent)                    r_ref_owed <= r_ref_owed - 4'd1;
        end
    end : REFRESH_DUE

    always_ff @(posedge i_clk2) begin : SDRAM_FSM
        if (!i_rst_n) begin
            r_state     <= ST_PU;
            r_wait      <= WAIT_W'(C_PU);
            r_init_ref  <= 4'd8;
            r_cmd       <= CMD_NOP;
            o_sd_cke    <= 1'b0;
            o_sd_dqm    <= 1'b1;
            o_sd_ba     <= '0;
            o_sd_a      <= '0;
            o_sd_dq_oe  <= 1'b0;
            r_dq_out    <= '0;
            r_held      <= 1'b0;
            r_word_held <= '0;
            r_col       <= '0;
            o_wr_ack    <= 1'b0;
            o_ready     <= 1'b0;
        end
        else begin
            r_cmd      <= CMD_NOP;
            o_sd_cke   <= 1'b1;
            o_sd_dq_oe <= 1'b0;
            if (r_wait != '0) begin
                r_wait <= r_wait - 1'b1;
            end
            else begin
                unique case (r_state)
                    //------------------------- Initialisation -------------------------
                    ST_PU: begin
                        r_cmd       <= CMD_PRE;
                        o_sd_a[A10] <= 1'b1;                    // All banks
                        r_wait      <= WAIT_W'(C_RP - 1);
                        r_state     <= ST_PRE;
                    end
                    ST_PRE: begin
                        r_cmd      <= CMD_REFRESH;
                        r_init_ref <= r_init_ref - 4'd1;
                        r_wait     <= WAIT_W'(C_RFC - 1);
                        r_state    <= ST_INIT_REF;
                    end
                    ST_INIT_REF: begin
                        if (r_init_ref != 4'd0) begin
                            r_cmd      <= CMD_REFRESH;
                            r_init_ref <= r_init_ref - 4'd1;
                            r_wait     <= WAIT_W'(C_RFC - 1);
                        end
                        else begin
                            r_cmd   <= CMD_LMR;
                            o_sd_ba <= 2'd0;
                            o_sd_a  <= MODE_REG;
                            r_wait  <= WAIT_W'(1);              // tMRD 2 clocks
                            r_state <= ST_IDLE;
                        end
                    end
                    //--------------------------- Running ------------------------------
                    ST_IDLE: begin
                        o_ready <= 1'b1;
                        o_sd_dqm <= 1'b0;
                        if (w_rd_new) begin
                            r_cmd       <= CMD_ACTIVE;
                            o_sd_ba     <= 2'd0;
                            o_sd_a      <= {1'b0, i_rd_word[21:10]};
                            r_col       <= i_rd_word[9:1];
                            r_held      <= 1'b1;
                            r_word_held <= i_rd_word;
                            r_state     <= ST_READ;
                        end
                        else if ((r_ref_owed != '0) && w_between && (r_cap[1:0] == 2'b00)) begin
                            // Not while the last read's data is still on the bus
                            r_cmd  <= CMD_REFRESH;
                            r_wait <= WAIT_W'(C_RFC - 1);
                        end
                        else if (w_wr_new) begin
                            r_cmd   <= CMD_ACTIVE;
                            o_sd_ba <= 2'd0;
                            o_sd_a  <= {1'b0, i_wr_word[21:10]};
                            r_col   <= i_wr_word[9:1];
                            r_held  <= 1'b0;                    // Reads go to the SDRAM again
                            r_state <= ST_WRITE;
                        end
                    end
                    ST_READ: begin
                        r_cmd       <= CMD_READ;
                        o_sd_a      <= {3'b001, 1'b0, r_col};   // A10: auto precharge
                        r_wait      <= WAIT_W'(1);              // tRC: 3 clocks from ACTIVE
                        r_state     <= ST_IDLE;
                    end
                    ST_WRITE: begin
                        r_cmd       <= CMD_WRITE;
                        o_sd_a      <= {3'b001, 1'b0, r_col};
                        o_sd_dq_oe  <= 1'b1;
                        r_dq_out    <= i_wr_dat;
                        o_wr_ack    <= i_wr_tgl;
                        r_wait      <= WAIT_W'(1);
                        r_state     <= ST_IDLE;
                    end
                    default: r_state <= ST_PU;
                endcase
            end
        end
    end : SDRAM_FSM

endmodule : snes_cart_sdram
`default_nettype wire
