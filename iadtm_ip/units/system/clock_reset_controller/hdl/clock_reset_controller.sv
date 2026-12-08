//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        clock_reset_controller.sv
//  Module:      clock_reset_controller
//  Description:
//      System clock and reset controller (IADTM_1000 roadmap REL-01). It runs on an
//      always-on reference clock and provides: a glitch-free choice of NCLK system
//      clock sources, with automatic fail-over to DEFAULT_SRC when the selected
//      source reports loss of lock; NDOM reset domains, each asserted asynchronously
//      and released on its own clock, released one at a time in index order; a
//      quiesce handshake that lets a domain drain outstanding traffic before a
//      software or debug reset; sticky reset-cause capture (power-on, pin, watchdog,
//      software, debug, loss of lock); and an APB register block on the reference
//      clock. The controller itself is reset only by i_por_n.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module clock_reset_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          NCLK        = 2,     // System clock sources, 2..8
    parameter int          NDOM        = 3,     // Reset domains, 1..8
    parameter int          DEFAULT_SRC = 0,     // Source after power-on and fail-over
    parameter int          RST_STAGES  = 3,     // Reset-release synchroniser depth
    parameter int          TW          = 16,    // Timer width (reference cycles)
    parameter int          POR_HOLD    = 16,    // Reference cycles held after power-on
    parameter int          RST_HOLD    = 8,     // Minimum reference cycles in reset
    parameter int          EXT_FILTER  = 4,     // Pin reset must be low this many cycles
    parameter int          QTO_DEFAULT = 1024,  // Quiesce timeout after power-on
    parameter int          REL_TIMEOUT = 256,   // Domain release timeout
    parameter bit          LOCK_RST    = 1'b1   // Reset the system on loss of lock
)  (//------------------------------------------//---------------------------------------
    // Always-on clock and power-on reset       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_clk_ref,        // Always-on reference clock
    input  wire               i_por_n,          // Power-on reset, active low, asynchronous
    //------------------------------------------//---------------------------------------
    // System clock sources                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [NCLK-1:0]   i_src_clk,        // Clock sources (oscillator, PLLs, ...)
    input  wire  [NCLK-1:0]   i_src_ok,         // Source usable (e.g. PLL locked), async
    output logic              o_clk_sys,        // Selected system clock
    //------------------------------------------//---------------------------------------
    // Reset domains                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [NDOM-1:0]   i_dom_clk,        // Domain clocks (may be o_clk_sys)
    output logic [NDOM-1:0]   o_dom_rst_n,      // Domain resets, released on i_dom_clk
    output logic [NDOM-1:0]   o_quiesce_req,    // Drain request, reference domain level
    input  wire  [NDOM-1:0]   i_quiesce_ack,    // Domain drained, async (tie high if none)
    //------------------------------------------//---------------------------------------
    // Reset requests                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_ext_rst_n,      // Reset pin, active low, async, filtered
    input  wire               i_wdt_rst_req,    // Watchdog request, async, rising edge
    input  wire               i_dbg_rst_req,    // Debug request, async, rising edge
    //------------------------------------------//---------------------------------------
    // APB slave (reference clock)              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_psel,           // Select
    input  wire               i_penable,        // Access phase
    input  wire               i_pwrite,         // Write
    input  wire  [7:0]        i_paddr,          // Byte address (word aligned)
    input  wire  [31:0]       i_pwdata,         // Write data
    output logic              o_pready,         // Ready (no wait states)
    output logic [31:0]       o_prdata,         // Read data
    output logic              o_pslverr,        // Error: bad address, key or request
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [5:0]        o_rst_cause,      // Sticky reset causes (RST_CAUSE)
    output logic              o_ready           // Every domain released, running
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int          SW        = (NCLK > 1) ? $clog2(NCLK) : 1; // Source index
    localparam int          IW        = $clog2(NDOM + 1);              // Domain index
    localparam int          DW        = (NDOM > 1) ? $clog2(NDOM) : 1; // Array index
    localparam int          NSYNC     = 2*NCLK + 2*NDOM + 3;           // Synced bits
    localparam logic [15:0] ID_MAGIC  = 16'h4352;                      // "CR"
    localparam logic [15:0] SW_KEY    = 16'h5AFE;                      // SW_RST key
    // Register offsets (byte addresses)
    localparam logic [7:0]  A_ID      = 8'h00;  // RO  identification
    localparam logic [7:0]  A_CLK_SEL = 8'h04;  // RW  requested source
    localparam logic [7:0]  A_CLK_STA = 8'h08;  // RO  clock status
    localparam logic [7:0]  A_CAUSE   = 8'h0C;  // W1C reset causes
    localparam logic [7:0]  A_SW_RST  = 8'h10;  // WO  software reset request
    localparam logic [7:0]  A_RST_STA = 8'h14;  // RO  reset status
    localparam logic [7:0]  A_QTO     = 8'h18;  // RW  quiesce timeout
    localparam logic [7:0]  A_FAULT   = 8'h1C;  // W1C sequencing faults
    // Reset-cause bits
    localparam int          C_POR     = 0;      // Power-on
    localparam int          C_EXT     = 1;      // Reset pin
    localparam int          C_WDT     = 2;      // Watchdog
    localparam int          C_SW      = 3;      // Software system reset
    localparam int          C_DBG     = 4;      // Debug
    localparam int          C_LOCK    = 5;      // Loss of lock on the selected source
    localparam logic [NDOM-1:0] ALL_DOM = {NDOM{1'b1}};

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                  // Sequencer state
        S_POR      = 3'd0,                      // Hold after power-on
        S_WAIT_CLK = 3'd1,                      // Wait for a stable system clock
        S_RELEASE  = 3'd2,                      // Release domains in index order
        S_RUN      = 3'd3,                      // Running
        S_QUIESCE  = 3'd4,                      // Wait for domains to drain
        S_HOLD     = 3'd5                       // Hold the target domains in reset
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Wire / connectivity
    wire                    w_ref_rst_n;        // Controller reset (reference clock)
    wire  [NCLK-1:0]        w_mux_en;           // Clock mux enables (async)
    wire  [NDOM-1:0]        w_dom_async_rst_n;  // Domain reset requests (async)
    wire  [NSYNC-1:0]       w_sync_in;          // Asynchronous inputs to synchronise
    wire  [NSYNC-1:0]       w_sync_out;         // Same, on the reference clock
    wire  [NCLK-1:0]        w_ok_s;             // Source usable
    wire  [NCLK-1:0]        w_en_s;             // Clock mux enables
    wire  [NDOM-1:0]        w_dom_rst_n_s;      // Domain resets as seen by the controller
    wire  [NDOM-1:0]        w_qack_s;           // Quiesce acknowledgements
    wire                    w_ext_s;            // Reset pin asserted
    wire                    w_wdt_s;            // Watchdog request
    wire                    w_dbg_s;            // Debug request

    // Registered
    state_t                 r_state;            // Sequencer state
    logic [TW-1:0]          r_tmr;              // Hold / timeout timer
    logic [IW-1:0]          r_idx;              // Domain being released
    logic [NDOM-1:0]        r_target;           // Domains in the current reset
    logic [NDOM-1:0]        r_hold;             // Domains held in reset
    logic [NDOM-1:0]        r_qreq;             // Quiesce requests
    logic [NCLK-1:0]        r_sel_oh;           // Selected source, one-hot
    logic [SW-1:0]          r_sel;              // Selected source index
    logic [NCLK-1:0]        r_force_off;        // Sources forced off after loss of lock
    logic [5:0]             r_cause;            // Reset causes
    logic [NDOM-1:0]        r_rel_fault;        // Domain failed to release in time
    logic [NDOM-1:0]        r_q_fault;          // Domain failed to drain in time
    logic [TW-1:0]          r_qto;              // Quiesce timeout
    logic [$clog2(EXT_FILTER+1)-1:0] r_ext_cnt; // Pin-reset filter count
    logic                   r_ext_act;          // Filtered pin reset
    logic                   r_ext_act_d;        // Previous r_ext_act
    logic                   r_wdt_d;            // Previous watchdog request
    logic                   r_dbg_d;            // Previous debug request
    logic                   r_pend_sys;         // Software system reset pending
    logic                   r_pend_dbg;         // Debug reset pending
    logic [NDOM-1:0]        r_pend_dom;         // Software domain resets pending

    // Combinational
    logic                   c_busy;             // Clock switch in progress
    logic [NDOM-1:0]        c_dom_in_rst;       // Domain in reset, as seen here
    logic [7:0]             c_active;           // Active source index, 8'hFF if none
    logic                   c_sel_ok;           // Selected source usable
    logic                   c_lock_loss;        // Selected source lost while running
    logic                   c_ext_rise;         // Pin reset newly asserted
    logic                   c_wdt_rise;         // Watchdog request edge
    logic                   c_dbg_rise;         // Debug request edge
    logic                   c_immediate;        // Reset without quiesce
    logic                   c_cur_tgt;          // r_target[r_idx], 0 when out of range
    logic                   c_cur_rel;          // w_dom_rst_n_s[r_idx]
    logic                   c_apb_wr;           // APB write access
    logic                   c_apb_rd;           // APB read access
    logic                   c_sel_wr;           // Accepted CLK_SEL write
    logic                   c_sw_wr;            // Accepted SW_RST write
    logic [NDOM-1:0]        c_sw_dom;           // Domain mask of an accepted SW_RST write
    logic                   c_sw_sys;           // System bit of an accepted SW_RST write

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // A domain reset asserts on power-on directly, so it is low from the first instant,
    // and otherwise when the sequencer holds it.
    assign w_dom_async_rst_n = {NDOM{i_por_n}} & ~r_hold;

    assign w_sync_in = {i_dbg_rst_req, i_wdt_rst_req, ~i_ext_rst_n,
                        i_quiesce_ack, o_dom_rst_n, w_mux_en, i_src_ok};
    assign {w_dbg_s, w_wdt_s, w_ext_s, w_qack_s, w_dom_rst_n_s, w_en_s, w_ok_s} = w_sync_out;

    assign c_busy      = (w_en_s != r_sel_oh);
    assign c_dom_in_rst = ~w_dom_rst_n_s;
    assign c_sel_ok    = |(r_sel_oh & w_ok_s);
    assign c_lock_loss = LOCK_RST && !c_sel_ok &&
                         (r_state == S_RELEASE || r_state == S_RUN || r_state == S_QUIESCE);
    assign c_ext_rise  = r_ext_act & ~r_ext_act_d;
    assign c_wdt_rise  = w_wdt_s & ~r_wdt_d;
    assign c_dbg_rise  = w_dbg_s & ~r_dbg_d;
    assign c_immediate = (r_state != S_POR) && (c_lock_loss || c_ext_rise || c_wdt_rise);

    assign c_cur_tgt   = (int'(r_idx) < NDOM) ? r_target[r_idx[DW-1:0]]      : 1'b0;
    assign c_cur_rel   = (int'(r_idx) < NDOM) ? w_dom_rst_n_s[r_idx[DW-1:0]] : 1'b0;

    always_comb begin : ACTIVE_ENCODE
        c_active = 8'hFF;
        for (int i = NCLK - 1; i >= 0; i--) if (w_en_s[i]) c_active = 8'(i);
    end : ACTIVE_ENCODE

    // APB: zero wait states. Writes that cannot be honoured complete with PSLVERR.
    assign c_apb_wr = i_psel & i_penable &  i_pwrite;
    assign c_apb_rd = i_psel & i_penable & ~i_pwrite;
    assign c_sel_wr = c_apb_wr && (i_paddr == A_CLK_SEL) && (int'(i_pwdata[7:0]) < NCLK)
                      && (r_state == S_RUN) && !c_busy && w_ok_s[i_pwdata[SW-1:0]];
    assign c_sw_wr  = c_apb_wr && (i_paddr == A_SW_RST) && (i_pwdata[31:16] == SW_KEY);
    assign c_sw_sys = c_sw_wr & i_pwdata[0];
    assign c_sw_dom = c_sw_wr ? i_pwdata[8 +: NDOM] : '0;

    always_comb begin : APB_RESPONSE
        o_pready  = 1'b1;
        o_prdata  = '0;
        o_pslverr = 1'b0;
        case (i_paddr)
            A_ID:      o_prdata = {ID_MAGIC, 8'(NDOM), 8'(NCLK)};
            A_CLK_SEL: o_prdata = 32'(r_sel);
            A_CLK_STA: o_prdata = {8'(r_force_off), 8'(w_ok_s), 7'd0, c_busy, c_active};
            A_CAUSE:   o_prdata = 32'(r_cause);
            A_SW_RST:  o_prdata = '0;
            A_RST_STA: o_prdata = {7'd0, o_ready, 5'd0, r_state,
                                   8'(r_qreq), 8'(c_dom_in_rst)};
            A_QTO:     o_prdata = 32'(r_qto);
            A_FAULT:   o_prdata = {16'd0, 8'(r_q_fault), 8'(r_rel_fault)};
            default:   o_pslverr = i_psel & i_penable;
        endcase
        if (c_apb_wr) begin
            case (i_paddr)
                A_CLK_SEL: o_pslverr = ~c_sel_wr;
                A_SW_RST:  o_pslverr = ~c_sw_wr;
                A_ID, A_CLK_STA, A_RST_STA: o_pslverr = 1'b1;
                default:   ;
            endcase
        end
        if (!c_apb_rd && !c_apb_wr) o_prdata = '0;
    end : APB_RESPONSE

    assign o_quiesce_req = r_qreq;
    assign o_rst_cause   = r_cause;
    assign o_ready       = (r_state == S_RUN);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Request conditioning: pin-reset filter and request edges
    always_ff @(posedge i_clk_ref) begin : REQ_COND
        if (!w_ref_rst_n) begin
            r_ext_cnt   <= '0;
            r_ext_act   <= 1'b0;
            r_ext_act_d <= 1'b0;
            r_wdt_d     <= 1'b0;
            r_dbg_d     <= 1'b0;
        end
        else begin
            r_ext_act_d <= r_ext_act;
            r_wdt_d     <= w_wdt_s;
            r_dbg_d     <= w_dbg_s;
            if (!w_ext_s) begin
                r_ext_cnt <= '0;
                r_ext_act <= 1'b0;
            end
            else if (int'(r_ext_cnt) < EXT_FILTER - 1) begin
                r_ext_cnt <= r_ext_cnt + 1'b1;
            end
            else begin
                r_ext_act <= 1'b1;
            end
        end
    end : REQ_COND

    // Sequencer, clock selection, causes and registers
    always_ff @(posedge i_clk_ref) begin : SEQUENCER
        if (!w_ref_rst_n) begin
            r_state     <= S_POR;
            r_tmr       <= '0;
            r_idx       <= '0;
            r_target    <= ALL_DOM;
            r_hold      <= ALL_DOM;
            r_qreq      <= '0;
            r_sel_oh    <= NCLK'(1) << DEFAULT_SRC;
            r_sel       <= SW'(DEFAULT_SRC);
            r_force_off <= '0;
            r_cause     <= 6'(1) << C_POR;
            r_rel_fault <= '0;
            r_q_fault   <= '0;
            r_qto       <= TW'(QTO_DEFAULT);
            r_pend_sys  <= 1'b0;
            r_pend_dbg  <= 1'b0;
            r_pend_dom  <= '0;
        end
        else begin
            //---------------------------------------------------------------------------
            // Register writes (a cause or fault set below wins over a clear here)
            //---------------------------------------------------------------------------
            if (c_apb_wr && i_paddr == A_CAUSE) r_cause     <= r_cause     & ~i_pwdata[5:0];
            if (c_apb_wr && i_paddr == A_FAULT) begin
                r_rel_fault <= r_rel_fault & ~i_pwdata[0 +: NDOM];
                r_q_fault   <= r_q_fault   & ~i_pwdata[8 +: NDOM];
            end
            if (c_apb_wr && i_paddr == A_QTO)   r_qto       <= i_pwdata[TW-1:0];
            if (c_sel_wr) begin
                r_sel    <= i_pwdata[SW-1:0];
                r_sel_oh <= NCLK'(1) << i_pwdata[SW-1:0];
            end
            if (c_sw_sys)   r_pend_sys <= 1'b1;
            if (c_dbg_rise) r_pend_dbg <= 1'b1;
            r_pend_dom <= r_pend_dom | c_sw_dom;

            // A source forced off is released once it is off and either deselected
            // or usable again, so a recovered DEFAULT_SRC can restart.
            for (int i = 0; i < NCLK; i++)
                if (r_force_off[i] && !w_en_s[i] && (!r_sel_oh[i] || w_ok_s[i]))
                    r_force_off[i] <= 1'b0;

            //---------------------------------------------------------------------------
            // Sequencer
            //---------------------------------------------------------------------------
            if (c_immediate) begin
                // Pin, watchdog or loss of lock: every domain, no quiesce
                r_hold     <= ALL_DOM;
                r_target   <= ALL_DOM;
                r_qreq     <= '0;
                r_tmr      <= '0;
                r_pend_sys <= 1'b0;
                r_pend_dbg <= 1'b0;
                r_pend_dom <= '0;
                r_state    <= S_HOLD;
                if (c_ext_rise) r_cause[C_EXT] <= 1'b1;
                if (c_wdt_rise) r_cause[C_WDT] <= 1'b1;
                if (c_lock_loss) begin
                    r_cause[C_LOCK] <= 1'b1;
                    r_force_off     <= r_force_off | r_sel_oh;
                    r_sel           <= SW'(DEFAULT_SRC);
                    r_sel_oh        <= NCLK'(1) << DEFAULT_SRC;
                end
            end
            else begin
                case (r_state)
                    S_POR: begin
                        if (int'(r_tmr) >= POR_HOLD - 1) begin
                            r_tmr   <= '0;
                            r_state <= S_WAIT_CLK;
                        end
                        else r_tmr <= r_tmr + 1'b1;
                    end

                    S_WAIT_CLK: begin
                        if (!r_ext_act && c_sel_ok && !c_busy) begin
                            r_idx   <= '0;
                            r_tmr   <= '0;
                            r_state <= S_RELEASE;
                        end
                    end

                    S_RELEASE: begin
                        if (int'(r_idx) >= NDOM) begin
                            r_state <= S_RUN;
                        end
                        else if (!c_cur_tgt) begin
                            r_idx <= r_idx + 1'b1;
                        end
                        else begin
                            r_hold[r_idx[DW-1:0]] <= 1'b0;
                            if (c_cur_rel) begin
                                r_idx <= r_idx + 1'b1;
                                r_tmr <= '0;
                            end
                            else if (int'(r_tmr) >= REL_TIMEOUT - 1) begin
                                // Domain clock absent: keep it in reset, flag, go on
                                r_hold[r_idx[DW-1:0]]      <= 1'b1;
                                r_rel_fault[r_idx[DW-1:0]] <= 1'b1;
                                r_idx <= r_idx + 1'b1;
                                r_tmr <= '0;
                            end
                            else r_tmr <= r_tmr + 1'b1;
                        end
                    end

                    S_RUN: begin
                        if (r_pend_sys || r_pend_dbg || c_sw_sys || c_dbg_rise) begin
                            r_target   <= ALL_DOM;
                            r_qreq     <= ALL_DOM;
                            r_tmr      <= '0;
                            r_state    <= S_QUIESCE;
                            r_pend_sys <= 1'b0;
                            r_pend_dbg <= 1'b0;
                            r_pend_dom <= '0;
                            if (r_pend_sys || c_sw_sys)   r_cause[C_SW]  <= 1'b1;
                            if (r_pend_dbg || c_dbg_rise) r_cause[C_DBG] <= 1'b1;
                        end
                        else if (|(r_pend_dom | c_sw_dom)) begin
                            r_target   <= r_pend_dom | c_sw_dom;
                            r_qreq     <= r_pend_dom | c_sw_dom;
                            r_tmr      <= '0;
                            r_state    <= S_QUIESCE;
                            r_pend_dom <= '0;
                        end
                    end

                    S_QUIESCE: begin
                        if ((w_qack_s & r_target) == r_target ||
                            r_tmr >= r_qto) begin
                            r_q_fault <= r_q_fault | (r_target & ~w_qack_s);
                            r_hold    <= r_hold | r_target;
                            r_qreq    <= '0;
                            r_tmr     <= '0;
                            r_state   <= S_HOLD;
                        end
                        else r_tmr <= r_tmr + 1'b1;
                    end

                    S_HOLD: begin
                        if (int'(r_tmr) < RST_HOLD - 1) begin
                            r_tmr <= r_tmr + 1'b1;
                        end
                        else if ((w_dom_rst_n_s & r_target) == '0) begin
                            r_tmr   <= '0;
                            r_state <= S_WAIT_CLK;
                        end
                    end

                    default: r_state <= S_POR;
                endcase
            end
        end
    end : SEQUENCER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    reset_synchronizer
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .STAGES             ( RST_STAGES        )) // Release depth
    u_ref_rst                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk_ref         ), // [I][1] Reference clock
        .i_async_rst_n      ( i_por_n           ), // [I][1] Power-on reset
        .o_rst_n            ( w_ref_rst_n       )); // [O][1] Controller reset

    two_stage_synchronizer
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .N                  ( NSYNC             )) // Independent single-bit inputs
    u_sync                                         //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Synchroniser                            // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_sdat             ( w_sync_in         ), // [I][NSYNC] Asynchronous inputs
        .i_dclk             ( i_clk_ref         ), // [I][1]     Reference clock
        .i_drst_n           ( i_por_n           ), // [I][1]     Power-on reset
        .o_ddat             ( w_sync_out        )); // [O][NSYNC] Synchronised inputs

    glitch_free_clock_mux
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .N                  ( NCLK              ), // Sources
        .STAGES             ( 2                 )) // Request synchroniser depth
    u_clk_mux                                      //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clock mux                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_src_clk          ( i_src_clk         ), // [I][NCLK] Sources
        .i_rst_n            ( i_por_n           ), // [I][1]    Power-on reset
        .i_sel              ( r_sel_oh          ), // [I][NCLK] One-hot select
        .i_force_off        ( r_force_off       ), // [I][NCLK] Forced off
        .o_clk              ( o_clk_sys         ), // [O][1]    System clock
        .o_en               ( w_mux_en          )); // [O][NCLK] Enables

    genvar gd;
    generate
        for (gd = 0; gd < NDOM; gd = gd + 1) begin : gen_dom
            reset_synchronizer
            #(  //---------------------------------//------------------------------------
                // Parameters                      // Descriptions
                //---------------------------------//------------------------------------
                .STAGES     ( RST_STAGES        )) // Release depth
            u_dom_rst                              //------------------------------------
            (   //---------------------------------//------------------------------------
                // Clocks and resets               // Direction, width, description
                //---------------------------------//------------------------------------
                .i_clk          ( i_dom_clk[gd]         ), // [I][1] Domain clock
                .i_async_rst_n  ( w_dom_async_rst_n[gd] ), // [I][1] Reset request
                .o_rst_n        ( o_dom_rst_n[gd]       )); // [O][1] Domain reset
        end : gen_dom
    endgenerate

    //-----------------------------------------------------------------------------------
    // Elaboration checks
    //-----------------------------------------------------------------------------------
    if (NCLK < 2 || NCLK > 8) begin : gen_bad_nclk
        $error("clock_reset_controller: NCLK must be 2..8");
    end
    if (NDOM < 1 || NDOM > 8) begin : gen_bad_ndom
        $error("clock_reset_controller: NDOM must be 1..8");
    end
    if (DEFAULT_SRC < 0 || DEFAULT_SRC >= NCLK) begin : gen_bad_default
        $error("clock_reset_controller: DEFAULT_SRC out of range");
    end
    if (EXT_FILTER < 1 || POR_HOLD < 1 || RST_HOLD < 1 || REL_TIMEOUT < 1)
    begin : gen_bad_times
        $error("clock_reset_controller: hold, filter and timeout values must be >= 1");
    end

endmodule : clock_reset_controller
`default_nettype wire
