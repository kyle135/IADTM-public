//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_ddr2_controller.sv
//  Module:      ml505_ddr2_controller
//  Description:
//      DDR2 controller for the ML505 SODIMM (MT4HTF3264HY: four 512 Mb x16 parts,
//      64-bit bus, one rank). It initializes the DRAM, refreshes it, and serves
//      two kinds of access:
//        - bus requests (i_bus_*): one 32-bit word, byte, or halfword at a time,
//          closed page (ACTIVATE, READ or WRITE, PRECHARGE), from ml505_ahb_ddr2;
//        - calibration runs (i_run, from JTAG): write one burst of four beats to
//          column 0 of the configured row and read it back, keeping the raw read
//          capture so a script can sweep the IODELAY taps.
//
//      Byte address mapping (bus port): [2:0] byte in the 64-bit beat, [12:3]
//      column, [14:13] bank, [27:15] row. A word is one beat of a four-beat burst
//      from column {col[9:2], 00}; a write masks the other beats and bytes with DM.
//
//      Read capture uses one slot for every lane (READ_SLOT 4: the rising-edge
//      sample of the third capture cycle), with each lane's IODELAY tap chosen so
//      its beats land there. On the board at 150 MHz every lane reads at slot 4
//      for taps 0-23 and slot 5 from about 29 (2026-11-26); the JTAG configuration
//      register starts with tap 5 on every lane.
//
//      Clocks (all from one PLL): clk0 150 MHz (tCK 6.67 ns), clk270 the same
//      shifted by 270 degrees (a quarter cycle early), clk_ref 200 MHz for
//      IDELAYCTRL. The parts allow tCK 3.75-8 ns; 150 MHz keeps clear of the 8 ns
//      limit (the probe first ran at 125 MHz).
//
//      Mode registers: burst length 4, CAS latency 3, write recovery 3, DLL on,
//      full drive, on-die termination 75 ohm, additive latency 0, so write
//      latency is 2. Refresh every 900 cycles (6 us; tREFI is 7.8 us), tRFC 20.
//
//      Output timing. Commands, address, CKE and ODT are registered in clk0, then
//      again in their IOBs on the falling edge, so they change half a cycle away
//      from the CK edge that the DRAM samples. CK is an ODDR on clk0 (rising with
//      clk0). DQS is an ODDR on clk0, so its edges line up with CK. DQ is an ODDR
//      on clk270, so each bit is centred on its DQS edge. A decode of the timeline
//      counter r_t = E reaches the pins as:
//        command:  the DRAM samples it on CK edge E+2
//        DQS:      D1 during E+2 .. E+2.5, D2 during E+2.5 .. E+3
//        DQ:       D1 centred on E+2, D2 centred on E+2.5
//
//      Read capture. Each DQ goes through an IODELAY (input only, 0-63 taps of
//      about 78 ps) to an IDDR on clk0 (SAME_EDGE_PIPELINED: Q1 the rising-edge
//      sample, Q2 the falling-edge sample). DQS is not used for reads. Six
//      consecutive IDDR outputs after the READ are kept; the script finds where the
//      written beats land for each byte lane and tap setting.
//
//      Calibration timeline (r_t decodes): 0 ODT on, 2 ACTIVATE, 6 WRITE column 0,
//      7 DQS preamble, 8-9 write beats, 14 ODT off, 20 READ column 0, 25-30
//      capture, 32 PRECHARGE ALL, 40 done.
//
//      Bus timeline: 0 ODT on (writes), 2 ACTIVATE, 6 WRITE or READ, 7-9 write
//      preamble and beats, 13-14 read capture (beats 0-1, then 2-3), 14 ODT off,
//      16 PRECHARGE ALL, 20 acknowledge. The read beats sit READ_SLOT half-cycles
//      after the start of the calibration capture (decode READ + 5), so beat 0 is
//      the rising sample at decode READ + 7.
//
//      Written data: beat b, byte lane L = BASE[b] ^ {row[4:0], L}, where
//      BASE = A5, 5A, F0, 0F.
//
//      i_cfg: [47:0] IODELAY taps, six bits per byte lane (lane 0 in [5:0]);
//      [60:48] row; [62:61] bank. Latched at the start of each run.
//
//      o_status:
//        [767:0]     capture: cycle c (0-5) at [128c +: 128] = {Q2[63:0], Q1[63:0]}
//        [768]       initialization done
//        [769]       IDELAYCTRL ready
//        [770]       a run has finished
//        [775:772]   state
//        [783:776]   runs finished
//        [831:784]   taps used in the last run
//        [846:832]   {bank, row} used in the last run
//        [863:848]   refreshes issued
//        [879:864]   bus accesses finished (wraps)
//        [1023:1008] signature 0xD2D2
//        [1279:1024] the last bus or JTAG read's whole burst, beat k at [64k +: 64]
//        [1311:1280] the last JTAG read word
//        [1319:1312] JTAG accesses finished (wraps)
//
//      JTAG accesses (i_jop) use the bus timeline with the address and data from
//      i_jop_data (word writes only); they wait for any CPU access to finish. With
//      i_jop_data[29] set, the access is a mode-register write instead: BA =
//      [27:26], A = [12:0]. With [30] set, the controller reruns its whole
//      initialization (and the calibration run after it). With [31] set, the
//      access uses column [12:3] exactly as the burst's start column (so the
//      DRAM wraps the burst within its group of four), and a write sends the
//      calibration pattern (four distinct beats, no masking) instead of the word.
//
//  Date:        2026-11-26
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_ddr2_controller
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer DM_CONST = 0              // 1: hold DM low (no write masking; test)
)  (   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk0,              // 150 MHz
    input  wire            i_clk270,            // 150 MHz, 270 degrees
    input  wire            i_clk_ref,           // 200 MHz IDELAYCTRL reference
    input  wire            i_rst_n,             // Active-low reset (synchronized here)
    //------------------------------------------//---------------------------------------
    // Control (i_clk0)                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_run,               // Pulse: run the write/read test
    input  wire [63:0]     i_cfg,               // Taps, row, bank (see above)
    output wire [1535:0]   o_status,            // Results (see above)
    //------------------------------------------//---------------------------------------
    // Bus port (i_clk0), one access at a time    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_bus_req,           // Pulse: start an access (fields held)
    input  wire            i_bus_wr,            // 1 = write
    input  wire [27:0]     i_bus_adr,           // Byte address
    input  wire [31:0]     i_bus_wdata,         // Write data
    input  wire [3:0]      i_bus_be,            // Byte enables
    output reg             o_bus_ack,           // Pulse: access finished
    output reg  [31:0]     o_bus_rdata,         // Read data, held until the next read
    //------------------------------------------//---------------------------------------
    // JTAG access (i_clk0)                       // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_jop,               // Pulse: one access from JTAG
    input  wire [63:0]     i_jop_data,          // [27:0] address, [28] write, [63:32] data;
                                                // [29] MRS instead, [30] rerun initialization,
                                                // [31] raw column (see below)
    //------------------------------------------//---------------------------------------
    // DDR2 SODIMM                              // Descriptions
    //------------------------------------------//---------------------------------------
    output wire [12:0]     o_ddr2_a,            // Address
    output wire [1:0]      o_ddr2_ba,           // Bank address
    output wire            o_ddr2_ras_n,        // Row address strobe
    output wire            o_ddr2_cas_n,        // Column address strobe
    output wire            o_ddr2_we_n,         // Write enable
    output wire            o_ddr2_cs_n,         // Chip select (rank 0)
    output wire            o_ddr2_cke,          // Clock enable
    output wire            o_ddr2_odt,          // On-die termination
    output wire [1:0]      o_ddr2_clk,          // CK0 (U1/U2), CK1 (U3/U4)
    output wire [1:0]      o_ddr2_clk_n,        //
    output wire [7:0]      o_ddr2_dm,           // Data mask (1 = do not write the byte)
    inout  wire [63:0]     t_ddr2_dq,           // Data
    inout  wire [7:0]      t_ddr2_dqs,          // Data strobe, one per byte lane
    inout  wire [7:0]      t_ddr2_dqs_n         //
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // DDR2 commands, {cs_n, ras_n, cas_n, we_n}
    localparam logic [3:0] C_NOP  = 4'b0111;
    localparam logic [3:0] C_ACT  = 4'b0011;
    localparam logic [3:0] C_RD   = 4'b0101;
    localparam logic [3:0] C_WR   = 4'b0100;
    localparam logic [3:0] C_PRE  = 4'b0010;
    localparam logic [3:0] C_REF  = 4'b0001;
    localparam logic [3:0] C_MRS  = 4'b0000;

    localparam logic [9:0] REF_INTERVAL = 10'd900; // Cycles between refreshes

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                  // Main state
        S_INIT = 3'd0,                          // Power-up sequence
        S_IDLE = 3'd1,                          // Banks precharged; refresh or start a run
        S_REF  = 3'd2,                          // Waiting tRFC after a REFRESH
        S_TAPS = 3'd3,                          // Setting the IODELAY taps
        S_TEST = 3'd4,                          // Calibration timeline
        S_BUS  = 3'd5                           // Bus access timeline
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [1:0]   r_rst_sync;                    // Reset synchronizer
    wire         w_rst_n;                       // Synchronized reset
    state_t      r_state;                       // Main state
    reg  [3:0]   r_step;                        // Initialization step
    reg  [15:0]  r_wait;                        // Cycles left in the current wait
    reg  [9:0]   r_ref_cnt;                     // Cycles since the last refresh
    reg  [15:0]  r_ref_total;                   // Refreshes issued
    reg          r_init_done;                   // Initialization finished
    reg          r_run_pend;                    // A run was requested
    reg          r_done;                        // A run has finished
    reg  [7:0]   r_runs;                        // Runs finished
    reg  [7:0]   r_t;                           // Test timeline counter
    reg  [7:0]   r_tap_cnt;                     // Tap-setting counter
    reg  [47:0]  r_taps;                        // Taps for this run
    reg  [12:0]  r_row;                         // Row for this run
    reg  [1:0]   r_bank;                        // Bank for this run
    reg  [767:0] r_cap;                         // Read capture
    (* max_fanout = 96 *) reg r_cap_en;         // Capture this cycle (registered decode)
    reg          r_bus_pend;                    // A bus access is waiting
    reg  [15:0]  r_bus_total;                   // Bus accesses finished
    reg  [63:0]  r_bus_beat;                    // The read beat holding the word
    reg  [255:0] r_burst;                       // The last read burst, all four beats
    reg          r_jop_pend;                    // A JTAG access is waiting
    reg          r_jop_act;                     // The current access came from JTAG
    reg  [63:0]  r_jop;                         // Its fields
    reg  [31:0]  r_jop_rdata;                   // Its read data
    reg  [7:0]   r_jop_total;                   // JTAG accesses finished
    wire         c_op_wr;                       // Current access: write
    wire [27:0]  c_op_adr;                      // Current access: address
    wire [31:0]  c_op_wdata;                    // Current access: write data
    wire [3:0]   c_op_be;                       // Current access: byte enables
    wire         c_op_raw;                      // Current access: raw start column, pattern data
    wire [7:0]   c_bus_bytes;                   // Bus write: byte lanes of the beat
    wire [63:0]  c_bus_wbeat;                   // Bus write: the word in both halves

    // Command stage (i_clk0 rising), then the IOB stage (i_clk0 falling)
    reg  [3:0]   r_cmd;                         // {cs_n, ras_n, cas_n, we_n}
    reg  [12:0]  r_a;                           // Address
    reg  [1:0]   r_ba;                          // Bank address
    reg          r_cke;                         // Clock enable
    reg          r_odt;                         // On-die termination
    (* IOB = "TRUE" *) reg [12:0] r_pin_a;      // Address (IOB)
    (* IOB = "TRUE" *) reg [1:0]  r_pin_ba;     // Bank address (IOB)
    (* IOB = "TRUE" *) reg        r_pin_cs_n;   // Chip select (IOB)
    (* IOB = "TRUE" *) reg        r_pin_ras_n;  // RAS# (IOB)
    (* IOB = "TRUE" *) reg        r_pin_cas_n;  // CAS# (IOB)
    (* IOB = "TRUE" *) reg        r_pin_we_n;   // WE# (IOB)
    (* IOB = "TRUE" *) reg        r_pin_cke;    // CKE (IOB)
    (* IOB = "TRUE" *) reg        r_pin_odt;    // ODT (IOB)

    // Write data path (i_clk0 registers feeding ODDRs)
    reg          r_dqs_d1, r_dqs_d2;            // DQS level, first and second half-cycle
    reg          r_dqs_t1, r_dqs_t2;            // DQS tri-state (1 = off)
    reg  [63:0]  r_dq_d1, r_dq_d2;              // DQ data (to the i_clk270 ODDRs)
    reg          r_dq_t;                        // DQ tri-state (1 = off)
    reg  [7:0]   r_dm_d1, r_dm_d2;              // DM (to the i_clk270 ODDRs)

    // IODELAY control
    reg          r_dly_rst;                     // Reset all taps to 0
    reg  [7:0]   r_dly_ce;                      // Increment lane L by one tap
    wire         w_idelay_rdy;                  // IDELAYCTRL ready

    // Pads and capture
    wire [63:0]  w_dq_o, w_dq_t, w_dq_in, w_dq_dly, w_q1, w_q2;
    wire [7:0]   w_dqs_o, w_dqs_t;
    wire [1:0]   w_ck;
    wire [63:0]  c_beat0, c_beat1, c_beat2, c_beat3;
    wire [63:0]  c_ce64;                        // r_dly_ce, one bit per DQ

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rst_n = r_rst_sync[1];

    assign o_ddr2_a     = r_pin_a;
    assign o_ddr2_ba    = r_pin_ba;
    assign o_ddr2_cs_n  = r_pin_cs_n;
    assign o_ddr2_ras_n = r_pin_ras_n;
    assign o_ddr2_cas_n = r_pin_cas_n;
    assign o_ddr2_we_n  = r_pin_we_n;
    assign o_ddr2_cke   = r_pin_cke;
    assign o_ddr2_odt   = r_pin_odt;

    assign c_op_wr  = r_jop_act ? r_jop[28]    : i_bus_wr;
    assign c_op_adr   = r_jop_act ? r_jop[27:0]  : i_bus_adr;
    assign c_op_wdata  = r_jop_act ? r_jop[63:32] : i_bus_wdata;
    assign c_op_be     = r_jop_act ? 4'hF         : i_bus_be;
    assign c_op_raw    = r_jop_act & r_jop[31];
    assign c_bus_bytes = c_op_adr[2] ? {c_op_be, 4'b0000} : {4'b0000, c_op_be};
    assign c_bus_wbeat = {c_op_wdata, c_op_wdata};

    // Test pattern
    function automatic logic [63:0] beat(input logic [7:0] base, input logic [12:0] row);
        for (int k = 0; k < 8; k++)
            beat[8*k +: 8] = base ^ {row[4:0], 3'd0} ^ 8'(k);
    endfunction

    assign c_beat0 = beat(8'hA5, r_row);
    assign c_beat1 = beat(8'h5A, r_row);
    assign c_beat2 = beat(8'hF0, r_row);
    assign c_beat3 = beat(8'h0F, r_row);
    assign c_ce64  = {{8{r_dly_ce[7]}}, {8{r_dly_ce[6]}}, {8{r_dly_ce[5]}}, {8{r_dly_ce[4]}},
                      {8{r_dly_ce[3]}}, {8{r_dly_ce[2]}}, {8{r_dly_ce[1]}}, {8{r_dly_ce[0]}}};

    assign o_status = {216'd0, r_jop_total, r_jop_rdata, r_burst, 16'hD2D2, 128'd0,
                       r_bus_total, r_ref_total, 1'b0, r_bank, r_row, r_taps, r_runs,
                       1'b0, r_state, 1'b0, r_done, w_idelay_rdy, r_init_done, r_cap};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // async reset: the reset synchronizer that makes w_rst_n (CODING_STANDARDS.md
    // §11): it asserts with i_rst_n (the PLL may not be locked yet) and releases on
    // the clock. Everything below uses w_rst_n synchronously.
    always_ff @(posedge i_clk0 or negedge i_rst_n) begin : RESET_SYNC
        if (!i_rst_n) r_rst_sync <= 2'b00;
        else          r_rst_sync <= {r_rst_sync[0], 1'b1};
    end : RESET_SYNC

    // IOB stage on the falling edge. No reset: these follow the reset r_* command
    // registers half a cycle later (and a reset would keep XST from packing them).
    always_ff @(negedge i_clk0) begin : IOB_STAGE
        r_pin_a     <= r_a;
        r_pin_ba    <= r_ba;
        r_pin_cs_n  <= r_cmd[3];
        r_pin_ras_n <= r_cmd[2];
        r_pin_cas_n <= r_cmd[1];
        r_pin_we_n  <= r_cmd[0];
        r_pin_cke   <= r_cke;
        r_pin_odt   <= r_odt;
    end : IOB_STAGE

    // Read capture: six IDDR outputs, oldest ends up in [127:0]. No reset: a data
    // register, written by every calibration run before it is reported.
    always_ff @(posedge i_clk0) begin : CAPTURE
        r_cap_en <= (r_state == S_TEST) && (r_t >= 8'd24) && (r_t <= 8'd29);
        if (r_cap_en)
            r_cap <= {w_q2, w_q1, r_cap[767:128]};
    end : CAPTURE

    always_ff @(posedge i_clk0) begin : CONTROLLER
        if (!w_rst_n) begin
            r_state     <= S_INIT;
            r_step      <= 4'd0;
            r_wait      <= 16'd0;
            r_ref_cnt   <= 10'd0;
            r_ref_total <= 16'd0;
            r_init_done <= 1'b0;
            r_run_pend  <= 1'b1;                // One run after initialization
            r_done      <= 1'b0;
            r_runs      <= 8'd0;
            r_t         <= 8'd0;
            r_tap_cnt   <= 8'd0;
            r_taps      <= 48'd0;
            r_row       <= 13'd0;
            r_bank      <= 2'd0;
            r_cmd       <= C_NOP;
            r_a         <= 13'd0;
            r_ba        <= 2'd0;
            r_cke       <= 1'b0;
            r_odt       <= 1'b0;
            r_dqs_d1    <= 1'b0;
            r_dqs_d2    <= 1'b0;
            r_dqs_t1    <= 1'b1;
            r_dqs_t2    <= 1'b1;
            r_dq_d1     <= 64'd0;
            r_dq_d2     <= 64'd0;
            r_dq_t      <= 1'b1;
            r_dm_d1     <= 8'h00;
            r_dm_d2     <= 8'h00;
            r_bus_pend  <= 1'b0;
            r_bus_total <= 16'd0;
            r_bus_beat  <= 64'd0;
            o_bus_ack   <= 1'b0;
            o_bus_rdata <= 32'd0;
            r_burst     <= 256'd0;
            r_jop_pend  <= 1'b0;
            r_jop_act   <= 1'b0;
            r_jop       <= 64'd0;
            r_jop_rdata <= 32'd0;
            r_jop_total <= 8'd0;
            r_dly_rst   <= 1'b0;
            r_dly_ce    <= 8'd0;
        end
        else begin
            // Defaults: one-cycle commands and write-path signals
            r_cmd     <= C_NOP;
            r_dqs_d1  <= 1'b0;
            r_dqs_d2  <= 1'b0;
            r_dqs_t1  <= 1'b1;
            r_dqs_t2  <= 1'b1;
            r_dq_t    <= 1'b1;
            r_dly_rst <= 1'b0;
            r_dly_ce  <= 8'd0;
            r_dm_d1   <= 8'h00;
            r_dm_d2   <= 8'h00;
            o_bus_ack <= 1'b0;

            if (i_run)
                r_run_pend <= 1'b1;
            if (i_bus_req)
                r_bus_pend <= 1'b1;
            if (i_jop) begin
                r_jop_pend <= 1'b1;
                r_jop      <= i_jop_data;
            end
            if (r_init_done && (r_ref_cnt != 10'h3FF))
                r_ref_cnt <= r_ref_cnt + 10'd1;

            case (r_state)
                //-------------------------------------------------------------------------
                // JEDEC power-up and initialization
                //-------------------------------------------------------------------------
                S_INIT: begin
                    if (r_wait != 16'd0)
                        r_wait <= r_wait - 16'd1;
                    else begin
                        r_step <= r_step + 4'd1;
                        r_wait <= 16'd7;
                        case (r_step)
                            4'd0:  r_wait <= 16'd32767;                          // CKE low >= 200 us
                            4'd1:  begin r_cke <= 1'b1; r_wait <= 16'd63; end    // NOP >= 400 ns
                            4'd2:  begin r_cmd <= C_PRE; r_a <= 13'h0400; end    // PRECHARGE ALL
                            4'd3:  begin r_cmd <= C_MRS; r_ba <= 2'd2; r_a <= 13'h0000; end // EMR2
                            4'd4:  begin r_cmd <= C_MRS; r_ba <= 2'd3; r_a <= 13'h0000; end // EMR3
                            4'd5:  begin r_cmd <= C_MRS; r_ba <= 2'd1; r_a <= 13'h0004; end // EMR: DLL on, Rtt 75
                            4'd6:  begin r_cmd <= C_MRS; r_ba <= 2'd0; r_a <= 13'h0532; end // MR: DLL reset
                            4'd7:  begin r_cmd <= C_PRE; r_a <= 13'h0400; end    // PRECHARGE ALL
                            4'd8:  begin r_cmd <= C_REF; r_wait <= 16'd19; end   // REFRESH (tRFC)
                            4'd9:  begin r_cmd <= C_REF; r_wait <= 16'd19; end   // REFRESH
                            4'd10: begin r_cmd <= C_MRS; r_ba <= 2'd0; r_a <= 13'h0432; end // MR
                            4'd11: begin r_cmd <= C_MRS; r_ba <= 2'd1; r_a <= 13'h0384; end // EMR: OCD default
                            4'd12: begin                                         // OCD exit
                                r_cmd <= C_MRS; r_ba <= 2'd1; r_a <= 13'h0004; r_wait <= 16'd255;
                            end
                            default: begin
                                r_state     <= S_IDLE;
                                r_init_done <= 1'b1;
                                r_ba        <= 2'd0;
                                r_a         <= 13'd0;
                            end
                        endcase
                    end
                end

                //-------------------------------------------------------------------------
                // Idle: refresh when due, else start a requested run
                //-------------------------------------------------------------------------
                S_IDLE: begin
                    if (r_ref_cnt >= REF_INTERVAL) begin
                        r_cmd       <= C_REF;
                        r_ref_cnt   <= 10'd0;
                        r_ref_total <= r_ref_total + 16'd1;
                        r_wait      <= 16'd19;
                        r_state     <= S_REF;
                    end
                    else if (r_run_pend) begin
                        r_run_pend <= 1'b0;
                        r_taps     <= i_cfg[47:0];
                        r_row      <= i_cfg[60:48];
                        r_bank     <= i_cfg[62:61];
                        r_tap_cnt  <= 8'd0;
                        r_state    <= S_TAPS;
                    end
                    else if (r_bus_pend) begin
                        r_bus_pend <= 1'b0;
                        r_jop_act  <= 1'b0;
                        r_t        <= 8'd0;
                        r_state    <= S_BUS;
                    end
                    else if (r_jop_pend && r_jop[30]) begin
                        r_jop_pend  <= 1'b0;
                        r_jop_total <= r_jop_total + 8'd1;
                        r_init_done <= 1'b0;
                        r_cke       <= 1'b0;
                        r_step      <= 4'd0;
                        r_wait      <= 16'd0;
                        r_run_pend  <= 1'b1;
                        r_state     <= S_INIT;
                    end
                    else if (r_jop_pend && r_jop[29]) begin
                        r_jop_pend  <= 1'b0;
                        r_jop_total <= r_jop_total + 8'd1;
                        r_cmd       <= C_MRS;
                        r_ba        <= r_jop[27:26];
                        r_a         <= r_jop[12:0];
                        r_wait      <= 16'd15;
                        r_state     <= S_REF;
                    end
                    else if (r_jop_pend) begin
                        r_jop_pend <= 1'b0;
                        r_jop_act  <= 1'b1;
                        r_t        <= 8'd0;
                        r_state    <= S_BUS;
                    end
                end

                S_REF: begin
                    if (r_wait != 16'd0) r_wait <= r_wait - 16'd1;
                    else                 r_state <= S_IDLE;
                end

                //-------------------------------------------------------------------------
                // IODELAY taps: reset to 0, then one increment every other cycle for
                // each lane still below its target
                //-------------------------------------------------------------------------
                S_TAPS: begin
                    r_tap_cnt <= r_tap_cnt + 8'd1;
                    if (r_tap_cnt == 8'd0)
                        r_dly_rst <= 1'b1;
                    else if (r_tap_cnt[0] && (r_tap_cnt < 8'd129)) begin
                        r_dly_ce[0] <= (r_taps[ 5: 0] > r_tap_cnt[6:1]);
                        r_dly_ce[1] <= (r_taps[11: 6] > r_tap_cnt[6:1]);
                        r_dly_ce[2] <= (r_taps[17:12] > r_tap_cnt[6:1]);
                        r_dly_ce[3] <= (r_taps[23:18] > r_tap_cnt[6:1]);
                        r_dly_ce[4] <= (r_taps[29:24] > r_tap_cnt[6:1]);
                        r_dly_ce[5] <= (r_taps[35:30] > r_tap_cnt[6:1]);
                        r_dly_ce[6] <= (r_taps[41:36] > r_tap_cnt[6:1]);
                        r_dly_ce[7] <= (r_taps[47:42] > r_tap_cnt[6:1]);
                    end
                    else if (r_tap_cnt >= 8'd136) begin
                        r_t     <= 8'd0;
                        r_state <= S_TEST;
                    end
                end

                //-------------------------------------------------------------------------
                // Write one burst, read it back (see the timeline in the header)
                //-------------------------------------------------------------------------
                S_TEST: begin
                    r_t <= r_t + 8'd1;
                    case (r_t)
                        8'd0:  r_odt <= 1'b1;
                        8'd2:  begin r_cmd <= C_ACT; r_ba <= r_bank; r_a <= r_row; end
                        8'd6:  begin r_cmd <= C_WR;  r_ba <= r_bank; r_a <= 13'd0; end
                        8'd7:  begin r_dqs_t2 <= 1'b0; end                    // Preamble
                        8'd8:  begin r_dqs_t1 <= 1'b0; r_dqs_t2 <= 1'b0; r_dqs_d1 <= 1'b1;
                                     r_dq_t <= 1'b0; r_dq_d1 <= c_beat0; r_dq_d2 <= c_beat1; end
                        8'd9:  begin r_dqs_t1 <= 1'b0; r_dqs_t2 <= 1'b0; r_dqs_d1 <= 1'b1;
                                     r_dq_t <= 1'b0; r_dq_d1 <= c_beat2; r_dq_d2 <= c_beat3; end
                        8'd14: r_odt <= 1'b0;
                        8'd20: begin r_cmd <= C_RD;  r_ba <= r_bank; r_a <= 13'd0; end
                        8'd32: begin r_cmd <= C_PRE; r_a <= 13'h0400; end
                        8'd40: begin
                            r_done  <= 1'b1;
                            r_runs  <= r_runs + 8'd1;
                            r_state <= S_IDLE;
                        end
                        default: ;
                    endcase
                end

                //-------------------------------------------------------------------------
                // One bus access (see the timeline in the header)
                //-------------------------------------------------------------------------
                S_BUS: begin
                    r_t <= r_t + 8'd1;
                    case (r_t)
                        8'd0:  r_odt <= c_op_wr;
                        8'd2:  begin r_cmd <= C_ACT; r_ba <= c_op_adr[14:13]; r_a <= c_op_adr[27:15]; end
                        8'd6:  begin
                            r_cmd <= c_op_wr ? C_WR : C_RD;
                            r_ba  <= c_op_adr[14:13];
                            r_a   <= c_op_raw ? {3'b000, c_op_adr[12:3]} : {3'b000, c_op_adr[12:5], 2'b00};
                        end
                        8'd7:  if (c_op_wr) r_dqs_t2 <= 1'b0;
                        8'd8:  if (c_op_wr) begin
                                   r_dqs_t1 <= 1'b0; r_dqs_t2 <= 1'b0; r_dqs_d1 <= 1'b1; r_dq_t <= 1'b0;
                                   r_dq_d1  <= c_op_raw ? c_beat0 : c_bus_wbeat;
                                   r_dq_d2  <= c_op_raw ? c_beat1 : c_bus_wbeat;
                                   r_dm_d1  <= c_op_raw ? 8'h00 : (c_op_adr[4:3] == 2'd0) ? ~c_bus_bytes : 8'hFF;
                                   r_dm_d2  <= c_op_raw ? 8'h00 : (c_op_adr[4:3] == 2'd1) ? ~c_bus_bytes : 8'hFF;
                               end
                        8'd9:  if (c_op_wr) begin
                                   r_dqs_t1 <= 1'b0; r_dqs_t2 <= 1'b0; r_dqs_d1 <= 1'b1; r_dq_t <= 1'b0;
                                   r_dq_d1  <= c_op_raw ? c_beat2 : c_bus_wbeat;
                                   r_dq_d2  <= c_op_raw ? c_beat3 : c_bus_wbeat;
                                   r_dm_d1  <= c_op_raw ? 8'h00 : (c_op_adr[4:3] == 2'd2) ? ~c_bus_bytes : 8'hFF;
                                   r_dm_d2  <= c_op_raw ? 8'h00 : (c_op_adr[4:3] == 2'd3) ? ~c_bus_bytes : 8'hFF;
                               end
                        8'd13: begin
                            r_burst[127:0] <= {w_q2, w_q1};
                            if (c_op_adr[4:3] == 2'd0) r_bus_beat <= w_q1;
                            if (c_op_adr[4:3] == 2'd1) r_bus_beat <= w_q2;
                        end
                        8'd14: begin
                            r_odt <= 1'b0;
                            r_burst[255:128] <= {w_q2, w_q1};
                            if (c_op_adr[4:3] == 2'd2) r_bus_beat <= w_q1;
                            if (c_op_adr[4:3] == 2'd3) r_bus_beat <= w_q2;
                        end
                        8'd15: if (!c_op_wr) begin
                                   if (r_jop_act) r_jop_rdata <= c_op_adr[2] ? r_bus_beat[63:32] : r_bus_beat[31:0];
                                   else           o_bus_rdata <= c_op_adr[2] ? r_bus_beat[63:32] : r_bus_beat[31:0];
                               end
                        8'd16: begin r_cmd <= C_PRE; r_a <= 13'h0400; end
                        8'd20: begin
                            if (r_jop_act) r_jop_total <= r_jop_total + 8'd1;
                            else begin
                                o_bus_ack   <= 1'b1;
                                r_bus_total <= r_bus_total + 16'd1;
                            end
                            r_state     <= S_IDLE;
                        end
                        default: ;
                    endcase
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end : CONTROLLER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // Instance arrays rather than generate loops: sv2v turns a genvar loop into
    // localparams inside the generate block, which XST 14.7 rejects.
    IDELAYCTRL u_idelayctrl
    (   .REFCLK ( i_clk_ref  ),                 // [I][1] 200 MHz reference
        .RST    ( ~i_rst_n   ),                 // [I][1] Reset
        .RDY    ( w_idelay_rdy ));              // [O][1] Ready

    // CK0, CK1: ODDR on clk0, differential out
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_ck_oddr [1:0]
    (   .Q      ( w_ck       ),                 // [O][2] To the OBUFDS
        .C      ( i_clk0     ),                 // [I][1] Clock
        .CE     ( 1'b1       ),                 // [I][1]
        .D1     ( 1'b1       ),                 // [I][1] High in the first half
        .D2     ( 1'b0       ),                 // [I][1] Low in the second
        .R      ( 1'b0       ),                 // [I][1]
        .S      ( 1'b0       ));                // [I][1]
    OBUFDS u_ck_obuf [1:0]
    (   .I      ( w_ck       ),                 // [I][2]
        .O      ( o_ddr2_clk ),                 // [O][2] CK
        .OB     ( o_ddr2_clk_n ));              // [O][2] CK#

    // DQS: clk0 ODDRs for the level and the tri-state
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_dqs_oddr [7:0]
    (   .Q      ( w_dqs_o    ),                 // [O][8] Level
        .C      ( i_clk0     ),                 // [I][1]
        .CE     ( 1'b1       ),                 // [I][1]
        .D1     ( r_dqs_d1   ),                 // [I][1]
        .D2     ( r_dqs_d2   ),                 // [I][1]
        .R      ( 1'b0       ),                 // [I][1]
        .S      ( 1'b0       ));                // [I][1]
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) u_dqs_toddr [7:0]
    (   .Q      ( w_dqs_t    ),                 // [O][8] Tri-state (1 = off)
        .C      ( i_clk0     ),                 // [I][1]
        .CE     ( 1'b1       ),                 // [I][1]
        .D1     ( r_dqs_t1   ),                 // [I][1]
        .D2     ( r_dqs_t2   ),                 // [I][1]
        .R      ( 1'b0       ),                 // [I][1]
        .S      ( 1'b0       ));                // [I][1]
    IOBUFDS u_dqs_iobuf [7:0]
    (   .I      ( w_dqs_o    ),                 // [I][8]
        .T      ( w_dqs_t    ),                 // [I][8]
        .O      (            ),                 // [O][8] Not used: reads ignore DQS
        .IO     ( t_ddr2_dqs ),                 // [IO][8] DQS
        .IOB    ( t_ddr2_dqs_n ));              // [IO][8] DQS#

    // DQ and DM: clk270 ODDRs out
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_dq_oddr [63:0]
    (   .Q      ( w_dq_o     ),                 // [O][64] Data
        .C      ( i_clk270   ),                 // [I][1]
        .CE     ( 1'b1       ),                 // [I][1]
        .D1     ( r_dq_d1    ),                 // [I][64]
        .D2     ( r_dq_d2    ),                 // [I][64]
        .R      ( 1'b0       ),                 // [I][1]
        .S      ( 1'b0       ));                // [I][1]
    ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b1), .SRTYPE("SYNC")) u_dq_toddr [63:0]
    (   .Q      ( w_dq_t     ),                 // [O][64] Tri-state (1 = off)
        .C      ( i_clk270   ),                 // [I][1]
        .CE     ( 1'b1       ),                 // [I][1]
        .D1     ( r_dq_t     ),                 // [I][1]
        .D2     ( r_dq_t     ),                 // [I][1]
        .R      ( 1'b0       ),                 // [I][1]
        .S      ( 1'b0       ));                // [I][1]
    generate
        if (DM_CONST) begin : G_DM_CONST
            assign o_ddr2_dm = 8'h00;
        end : G_DM_CONST
        else begin : G_DM_ODDR
            ODDR #(.DDR_CLK_EDGE("SAME_EDGE"), .INIT(1'b0), .SRTYPE("SYNC")) u_dm_oddr [7:0]
            (   .Q  ( o_ddr2_dm  ),             // [O][8] Data mask
                .C  ( i_clk270   ),             // [I][1]
                .CE ( 1'b1       ),             // [I][1]
                .D1 ( r_dm_d1    ),             // [I][8]
                .D2 ( r_dm_d2    ),             // [I][8]
                .R  ( 1'b0       ),             // [I][1]
                .S  ( 1'b0       ));            // [I][1]
        end : G_DM_ODDR
    endgenerate

    // DQ in: IODELAY, then an IDDR on clk0
    IOBUF u_dq_iobuf [63:0]
    (   .I      ( w_dq_o     ),                 // [I][64]
        .T      ( w_dq_t     ),                 // [I][64]
        .O      ( w_dq_in    ),                 // [O][64] From the pad
        .IO     ( t_ddr2_dq  ));                // [IO][64] DQ
    IODELAY #(.DELAY_SRC("I"), .IDELAY_TYPE("VARIABLE"), .HIGH_PERFORMANCE_MODE("TRUE"),
              .IDELAY_VALUE(0), .ODELAY_VALUE(0), .REFCLK_FREQUENCY(200.0),
              .SIGNAL_PATTERN("DATA")) u_dq_idelay [63:0]
    (   .DATAOUT ( w_dq_dly  ),                 // [O][64] Delayed
        .C       ( i_clk0    ),                 // [I][1]
        .CE      ( c_ce64    ),                 // [I][64] Step one tap
        .DATAIN  ( 1'b0      ),                 // [I][1]
        .IDATAIN ( w_dq_in   ),                 // [I][64]
        .INC     ( 1'b1      ),                 // [I][1] Increment
        .ODATAIN ( 1'b0      ),                 // [I][1]
        .RST     ( r_dly_rst ),                 // [I][1] Back to tap 0
        .T       ( 1'b1      ));                // [I][1] Input only
    IDDR #(.DDR_CLK_EDGE("SAME_EDGE_PIPELINED"), .INIT_Q1(1'b0), .INIT_Q2(1'b0),
           .SRTYPE("SYNC")) u_dq_iddr [63:0]
    (   .Q1     ( w_q1       ),                 // [O][64] Rising-edge sample
        .Q2     ( w_q2       ),                 // [O][64] Falling-edge sample
        .C      ( i_clk0     ),                 // [I][1]
        .CE     ( 1'b1       ),                 // [I][1]
        .D      ( w_dq_dly   ),                 // [I][64]
        .R      ( 1'b0       ),                 // [I][1]
        .S      ( 1'b0       ));                // [I][1]
endmodule : ml505_ddr2_controller
`default_nettype wire
