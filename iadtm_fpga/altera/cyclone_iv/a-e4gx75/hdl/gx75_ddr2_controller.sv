//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        gx75_ddr2_controller.sv
//  Module:      gx75_ddr2_controller
//  Description:
//      DDR2 controller for the A-E4GX SODIMM socket (64-bit bus, up to two ranks,
//      14 row bits, 8 banks, 10 column bits). Ported from the ML505's
//      ml505_ddr2_controller: same command timelines and mode registers, with
//      Cyclone IV DDIO cells in place of ODDR/IDDR and a phase-stepped capture
//      clock in place of per-bit IODELAY.
//
//      It initializes the DRAM, refreshes it, and serves:
//        - calibration runs (i_run_tgl): write one burst of four beats to column 0
//          of the configured rank/bank/row and read it back, keeping the raw
//          read-capture history so a script can sweep the capture phase;
//        - single operations (i_op_tgl): read or write one 64-bit beat (write with
//          byte enables), a raw burst (start column exactly as given, pattern
//          data), a mode-register write, or a full re-initialization.
//      Requests arrive as toggles from another clock domain; their fields must be
//      stable before the toggle.
//        - bus accesses (i_bus_*, clk0, e.g. from gx75_ddr2_port): one 64-bit beat
//          per request, read or write with byte enables, closed page, at the
//          lowest priority. Bus addresses use the 1 GiB map of the installed
//          module (4 banks): [2:0] byte, [4:3] beat, [12:3] column, [14:13] bank,
//          [28:15] row, [29] rank; BA2 is driven 0.
//
//      Clocks (gx75_ddr2_pll): clk0 150 MHz; clk270 the same, a quarter cycle
//      early; clk_cap the same with a phase stepped by the host (104 ps steps).
//      Mode registers: burst length 4, CAS latency 3, write recovery 3, DLL on,
//      full drive, ODT 75 ohm, additive latency 0 (write latency 2).
//      Refresh every 900 cycles (6 us; tREFI is 7.8 us); tRFC 32 cycles (213 ns,
//      enough for 2 Gb parts).
//
//      Output timing (as on the ML505, plus one pipeline stage). Every pin path
//      (commands and DQ/DQS/DM data alike) passes one extra clk0 register (the
//      p stage) placed near the pins, which keeps the half-cycle hop to the
//      falling-edge I/O registers short. Commands, address, CKE, CS# and ODT are
//      registered in clk0, then in the p stage, then on the falling edge in the
//      I/O cells, so they change half a cycle from the CK edge the DRAM samples. CK is a DDIO
//      output on clk0. DQS is a DDIO output on clk0 (edges with CK); DQ and DM
//      are DDIO outputs on clk270 (each bit centred on its DQS edge). A decode of
//      the timeline counter r_t = E reaches the pins as:
//        command:  the DRAM samples it on CK edge E+3
//        DQS:      D1 during E+3 .. E+3.5, D2 during E+3.5 .. E+4
//        DQ:       D1 centred on E+3, D2 centred on E+3.5
//      DQS output enables are whole cycles (the Cyclone IV DDIO output enable is
//      single rate), so the write preamble is one full cycle. DQ is driven from
//      the preamble cycle on, already holding beat 0: with the enable switching on
//      together with beat 0, byte lanes 1, 6 and 7 lost beat 0 on the board
//      (2026-11-27).
//
//      Read capture. Each DQ is a DDIO input on clk_cap. A history of the last
//      16 half-cycle samples (8 clk_cap cycles) shifts continuously; slot 0 is
//      the oldest, and in each cycle the falling-edge sample comes before the
//      rising-edge one. A read freezes the history (READ decode + 10, through a
//      synchronizer), so the frozen history covers the burst for any capture
//      phase. Byte lane L of beat b is taken from slot (cfg slot[L] + b).
//
//      Byte address (i_op_ctl[30:0]): [2:0] byte, [4:3] beat in the burst,
//      [12:3] column, [15:13] bank, [29:16] row, [30] rank.
//
//      i_cfg (quasi-static):
//        [31:0]   read slot per byte lane, 4 bits each (lane 0 in [3:0])
//        [45:32]  calibration row, [48:46] bank, [49] rank
//      i_op_ctl:
//        [30:0]   byte address
//        [32]     write
//        [33]     mode-register write instead: BA = [15:13], A = [29:16]
//        [34]     re-run initialization (and a calibration run after it)
//        [35]     raw: start column = [12:3] exactly (the DRAM wraps within the
//                 group of four); a write sends the calibration pattern unmasked
//        [47:40]  write byte enables for the 64-bit beat
//      i_op_wdata: write data (the beat)
//
//      o_status:
//        [1023:0]     capture history, slot s at [64s +: 64]
//        [1024]       initialization done
//        [1025]       a calibration run has finished
//        [1027:1026]  0
//        [1031:1028]  state
//        [1039:1032]  calibration runs finished
//        [1055:1040]  refreshes issued
//        [1071:1056]  operations finished
//        [1087:1072]  signature 0xD2D2
//        [1151:1088]  i_cfg used by the last run or read
//        [1215:1152]  i_op_ctl of the last operation
//        [1279:1216]  0
//        [1535:1280]  last burst read by a run or operation (not bus accesses), beat k at [64k +: 64]
//        [1599:1536]  last operation's read beat
//        [2047:1616]  0
//        [1615:1600]  bus accesses finished
//      o_events: runs + operations finished (wraps), Gray coded. Bus accesses are
//      not counted there.
//
//      Written calibration data: beat b, byte lane L = BASE[b] ^ {row[4:0], L},
//      BASE = A5, 5A, F0, 0F (as on the ML505).
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module gx75_ddr2_controller
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            clk0,                // 150 MHz
    input  wire            clk270,              // 150 MHz, 270 degrees
    input  wire            clk_cap,             // 150 MHz, stepped capture phase
    input  wire            i_rst_n,             // Active-low reset (asynchronous)
    //------------------------------------------//---------------------------------------
    // Control (from another clock domain)      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_run_tgl,           // Toggle: calibration run
    input  wire            i_op_tgl,            // Toggle: one operation
    input  wire [63:0]     i_cfg,               // Slots and calibration address
    input  wire [63:0]     i_op_ctl,            // Operation (see above)
    input  wire [63:0]     i_op_wdata,          // Operation write data
    output wire [2047:0]   o_status,            // Results (see above)
    output reg  [7:0]      o_events,            // Runs + operations finished, Gray code
    output wire            o_init_done,         // Initialization finished
    //------------------------------------------//---------------------------------------
    // Bus port (clk0)                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_bus_valid,         // A request is waiting (show-ahead)
    input  wire            i_bus_write,         // 1 = write
    input  wire [29:0]     i_bus_addr,          // Byte address, 1 GiB map
    input  wire [63:0]     i_bus_wdata,         // Write data (one beat)
    input  wire [7:0]      i_bus_be,            // Write byte enables
    output reg             o_bus_pop,           // Pulse: request taken
    output reg             o_bus_done,          // Pulse: access finished (read or write)
    output reg             o_bus_rvalid,        // Pulse: read data valid (with o_bus_done)
    output reg  [63:0]     o_bus_rdata,         // Read data
    //------------------------------------------//---------------------------------------
    // DDR2 SODIMM                              // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [13:0]     ddr2_a,              // Address
    output reg  [2:0]      ddr2_ba,             // Bank address
    output reg             ddr2_ras_n,          // Row address strobe
    output reg             ddr2_cas_n,          // Column address strobe
    output reg             ddr2_we_n,           // Write enable
    output reg  [1:0]      ddr2_cs_n,           // Chip select per rank
    output reg  [1:0]      ddr2_cke,            // Clock enable per rank
    output reg  [1:0]      ddr2_odt,            // On-die termination per rank
    output wire [1:0]      ddr2_ck,             // CK0, CK1
    output wire [1:0]      ddr2_ck_n,           //
    output wire [7:0]      ddr2_dm,             // Data mask (1 = do not write the byte)
    inout  wire [63:0]     ddr2_dq,             // Data
    inout  wire [7:0]      ddr2_dqs             // Data strobe, one per byte lane
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [3:0] S_INIT = 4'd0;             // Power-up sequence
    localparam [3:0] S_IDLE = 4'd1;             // Banks precharged; refresh or start work
    localparam [3:0] S_REF  = 4'd2;             // Waiting after a REFRESH or MRS
    localparam [3:0] S_TEST = 4'd4;             // Calibration timeline
    localparam [3:0] S_OP   = 4'd5;             // Operation timeline

    // {ras_n, cas_n, we_n}; CS# is separate (per rank)
    localparam [2:0] C_NOP  = 3'b111;
    localparam [2:0] C_ACT  = 3'b011;
    localparam [2:0] C_RD   = 3'b101;
    localparam [2:0] C_WR   = 3'b100;
    localparam [2:0] C_PRE  = 3'b010;
    localparam [2:0] C_REF  = 3'b001;
    localparam [2:0] C_MRS  = 3'b000;

    localparam [9:0]  REF_INTERVAL = 10'd900;   // Cycles between refreshes
    localparam [15:0] T_RFC        = 16'd31;    // tRFC - 1

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [1:0]   r_rst_sync;                    // Reset synchronizer
    wire         w_rst_n;
    reg  [3:0]   r_state;
    reg  [3:0]   r_step;                        // Initialization step
    reg  [15:0]  r_wait;
    reg  [9:0]   r_ref_cnt;
    reg  [15:0]  r_ref_total;
    reg          r_init_done;
    reg          r_run_pend, r_op_pend;
    reg          r_done;
    reg  [7:0]   r_runs;
    reg  [15:0]  r_ops;
    reg  [7:0]   r_events;
    reg  [7:0]   r_t;                           // Timeline counter
    reg  [2:0]   r_run_s, r_op_s;               // Toggle synchronizers (+ previous)
    reg  [63:0]  r_cfg;                         // Configuration for this run/read
    reg  [63:0]  r_op;                          // Operation fields
    reg  [63:0]  r_wdata;                       // Operation write data
    reg  [255:0] r_burst;                       // Last burst read
    reg  [63:0]  r_rbeat;                       // Last operation's read beat
    reg          r_bus_act;                     // The current operation is a bus access
    reg  [15:0]  r_bus_total;                   // Bus accesses finished

    // Command stage (clk0 rising); the pins are registered on the falling edge
    reg  [2:0]   r_cmd;
    reg  [1:0]   r_cs_n;
    reg  [13:0]  r_a;
    reg  [2:0]   r_ba;
    reg  [1:0]   r_cke;
    reg  [1:0]   r_odt;

    // Write data path (clk0 registers feeding the DDIO outputs)
    reg          r_dqs_h, r_dqs_oe;
    reg  [63:0]  r_dq_h, r_dq_l;
    reg          r_dq_oe;
    reg  [7:0]   r_dm_h, r_dm_l;

    // p stage: one more clk0 register on every pin path
    reg  [2:0]   p_cmd;
    reg  [1:0]   p_cs_n, p_odt;
    // One register per rank: the two CKE bits always match, and merged into one
    // register it fed pins AB9 and J22, at opposite corners, in the half cycle to
    // the falling-edge pin stage (-0.05 to -0.13 ns with the 25 MHz CPU, BUG-060).
    (* preserve *) reg [1:0] p_cke;
    reg  [13:0]  p_a;
    reg  [2:0]   p_ba;
    reg          p_dqs_h, p_dqs_oe, p_dq_oe;
    reg  [63:0]  p_dq_h, p_dq_l;
    reg  [7:0]   p_dm_h, p_dm_l;

    // Read capture (clk_cap domain)
    wire [63:0]  w_q_h, w_q_l;                  // DDIO input: rising / falling sample
    reg  [1023:0] r_hist;                       // 16 half-cycle slots, slot 0 oldest
    reg          r_hold;                        // clk0: freeze the history
    reg  [1:0]   r_hold_s;                      // clk_cap: synchronized r_hold

    // Current request fields
    wire         w_test     = (r_state == S_TEST);
    wire [2:0]   w_bank     = w_test ? r_cfg[48:46] : r_op[15:13];
    wire [13:0]  w_row      = w_test ? r_cfg[45:32] : r_op[29:16];
    wire         w_rank     = w_test ? r_cfg[49]    : r_op[30];
    wire [1:0]   w_cs_rank  = w_rank ? 2'b01 : 2'b10;   // CS# low for the rank
    wire [1:0]   w_odt_rank = w_rank ? 2'b10 : 2'b01;
    wire         w_write    = r_op[32];
    wire         w_raw      = r_op[35];
    wire [1:0]   w_beat_sel = r_op[4:3];
    wire [7:0]   w_be       = r_op[47:40];
    wire [63:0]  w_beat0, w_beat1, w_beat2, w_beat3;
    reg  [255:0] w_sel_burst;                   // Beats picked from the history

    //-----------------------------------------------------------------------------------
    // Combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rst_n     = r_rst_sync[1];
    assign o_init_done = r_init_done;

    function automatic [63:0] beat(input [7:0] base, input [13:0] row);
        for (int k = 0; k < 8; k++)
            beat[8*k +: 8] = base ^ {row[4:0], 3'd0} ^ k[7:0];
    endfunction

    assign w_beat0 = beat(8'hA5, w_row);
    assign w_beat1 = beat(8'h5A, w_row);
    assign w_beat2 = beat(8'hF0, w_row);
    assign w_beat3 = beat(8'h0F, w_row);

    // Beat b, lane L from slot (slot[L] + b); r_hist is static while frozen.
    always @(*) begin
        for (int b = 0; b < 4; b++)
            for (int l = 0; l < 8; l++)
                w_sel_burst[64*b + 8*l +: 8] =
                    r_hist[64*((r_cfg[4*l +: 4] + b) & 15) + 8*l +: 8];
    end

    assign o_status = {432'd0, r_bus_total, r_rbeat, r_burst, 64'd0, r_op, r_cfg, 16'hD2D2, r_ops,
                       r_ref_total, r_runs, r_state, 2'b00, r_done, r_init_done, r_hist};

    //-----------------------------------------------------------------------------------
    // DDIO cells
    //-----------------------------------------------------------------------------------
    // CK0/CK1 and their complements: CK rises with clk0
    altddio_out
    #(  .width                  ( 4               ),
        .intended_device_family ( "Cyclone IV GX" ),
        .lpm_type               ( "altddio_out"   ),
        .oe_reg                 ( "UNREGISTERED"  ),
        .power_up_high          ( "OFF"           ))
    u_ck
    (   .datain_h  ( 4'b0011                     ),
        .datain_l  ( 4'b1100                     ),
        .outclock  ( clk0                        ),
        .dataout   ( {ddr2_ck_n, ddr2_ck}        ),
        .aclr (1'b0), .aset (1'b0), .oe (1'b1), .outclocken (1'b1), .sclr (1'b0), .sset (1'b0),
        .oe_out ());

    // DQS: clk0, output enable registered
    altddio_out
    #(  .width                  ( 8               ),
        .intended_device_family ( "Cyclone IV GX" ),
        .lpm_type               ( "altddio_out"   ),
        .oe_reg                 ( "REGISTERED"    ),
        .power_up_high          ( "OFF"           ))
    u_dqs
    (   .datain_h  ( {8{p_dqs_h}} ),
        .datain_l  ( 8'h00        ),
        .outclock  ( clk0         ),
        .oe        ( p_dqs_oe     ),
        .dataout   ( ddr2_dqs     ),
        .aclr (1'b0), .aset (1'b0), .outclocken (1'b1), .sclr (1'b0), .sset (1'b0),
        .oe_out ());

    // DM: clk270, always driven
    altddio_out
    #(  .width                  ( 8               ),
        .intended_device_family ( "Cyclone IV GX" ),
        .lpm_type               ( "altddio_out"   ),
        .oe_reg                 ( "UNREGISTERED"  ),
        .power_up_high          ( "OFF"           ))
    u_dm
    (   .datain_h  ( p_dm_h   ),
        .datain_l  ( p_dm_l   ),
        .outclock  ( clk270   ),
        .dataout   ( ddr2_dm  ),
        .aclr (1'b0), .aset (1'b0), .oe (1'b1), .outclocken (1'b1), .sclr (1'b0), .sset (1'b0),
        .oe_out ());

    // DQ: out on clk270 (output enable registered), in on clk_cap
    altddio_bidir
    #(  .width                    ( 64              ),
        .intended_device_family   ( "Cyclone IV GX" ),
        .lpm_type                 ( "altddio_bidir" ),
        .oe_reg                   ( "REGISTERED"    ),
        .implement_input_in_lcell ( "OFF"           ),
        .power_up_high            ( "OFF"           ))
    u_dq
    (   .datain_h   ( p_dq_h   ),
        .datain_l   ( p_dq_l   ),
        .outclock   ( clk270   ),
        .oe         ( p_dq_oe  ),
        .inclock    ( clk_cap  ),
        .dataout_h  ( w_q_h    ),
        .dataout_l  ( w_q_l    ),
        .padio      ( ddr2_dq  ),
        .aclr (1'b0), .aset (1'b0), .inclocken (1'b1), .outclocken (1'b1), .sclr (1'b0), .sset (1'b0),
        .combout (), .dqsundelayedout (), .oe_out ());

    //-----------------------------------------------------------------------------------
    // Read-capture history (clk_cap)
    //-----------------------------------------------------------------------------------
    always @(posedge clk_cap) begin
        r_hold_s <= {r_hold_s[0], r_hold};
        if (!r_hold_s[1])
            r_hist <= {w_q_h, w_q_l, r_hist[1023:128]};
    end

    //-----------------------------------------------------------------------------------
    // Pin stage on the falling edge
    //-----------------------------------------------------------------------------------
    always @(posedge clk0) begin
        p_cmd    <= r_cmd;
        p_cs_n   <= r_cs_n;
        p_a      <= r_a;
        p_ba     <= r_ba;
        p_cke    <= r_cke;
        p_odt    <= r_odt;
        p_dqs_h  <= r_dqs_h;
        p_dqs_oe <= r_dqs_oe;
        p_dq_h   <= r_dq_h;
        p_dq_l   <= r_dq_l;
        p_dq_oe  <= r_dq_oe;
        p_dm_h   <= r_dm_h;
        p_dm_l   <= r_dm_l;
    end

    always @(negedge clk0) begin
        ddr2_a     <= p_a;
        ddr2_ba    <= p_ba;
        ddr2_ras_n <= p_cmd[2];
        ddr2_cas_n <= p_cmd[1];
        ddr2_we_n  <= p_cmd[0];
        ddr2_cs_n  <= p_cs_n;
        ddr2_cke   <= p_cke;
        ddr2_odt   <= p_odt;
    end

    //-----------------------------------------------------------------------------------
    // Main state machine (clk0)
    //-----------------------------------------------------------------------------------
    always @(posedge clk0 or negedge i_rst_n) begin
        if (!i_rst_n) r_rst_sync <= 2'b00;
        else          r_rst_sync <= {r_rst_sync[0], 1'b1};
    end

    always @(posedge clk0 or negedge w_rst_n) begin
        if (!w_rst_n) begin
            r_state     <= S_INIT;
            r_step      <= 4'd0;
            r_wait      <= 16'd0;
            r_ref_cnt   <= 10'd0;
            r_ref_total <= 16'd0;
            r_init_done <= 1'b0;
            r_run_pend  <= 1'b1;                // One run after initialization
            r_op_pend   <= 1'b0;
            r_done      <= 1'b0;
            r_runs      <= 8'd0;
            r_ops       <= 16'd0;
            r_events    <= 8'd0;
            o_events    <= 8'd0;
            r_t         <= 8'd0;
            r_run_s     <= 3'd0;
            r_op_s      <= 3'd0;
            r_cfg       <= 64'd0;
            r_op        <= 64'd0;
            r_wdata     <= 64'd0;
            r_burst     <= 256'd0;
            r_rbeat     <= 64'd0;
            r_cmd       <= C_NOP;
            r_cs_n      <= 2'b11;
            r_a         <= 14'd0;
            r_ba        <= 3'd0;
            r_cke       <= 2'b00;
            r_odt       <= 2'b00;
            r_dqs_h     <= 1'b0;
            r_dqs_oe    <= 1'b0;
            r_dq_h      <= 64'd0;
            r_dq_l      <= 64'd0;
            r_dq_oe     <= 1'b0;
            r_dm_h      <= 8'h00;
            r_dm_l      <= 8'h00;
            r_hold      <= 1'b0;
            r_bus_act   <= 1'b0;
            r_bus_total <= 16'd0;
            o_bus_pop   <= 1'b0;
            o_bus_done  <= 1'b0;
            o_bus_rvalid <= 1'b0;
            o_bus_rdata <= 64'd0;
        end
        else begin
            // Defaults: one-cycle commands and write-path signals
            r_cmd    <= C_NOP;
            r_cs_n   <= 2'b11;
            r_dqs_h  <= 1'b0;
            r_dqs_oe <= 1'b0;
            r_dq_oe  <= 1'b0;
            r_dm_h   <= 8'h00;
            r_dm_l   <= 8'h00;
            o_events <= r_events ^ (r_events >> 1);
            o_bus_pop    <= 1'b0;
            o_bus_done   <= 1'b0;
            o_bus_rvalid <= 1'b0;

            r_run_s <= {r_run_s[1:0], i_run_tgl};
            r_op_s  <= {r_op_s[1:0],  i_op_tgl};
            if (r_run_s[2] ^ r_run_s[1])
                r_run_pend <= 1'b1;
            if (r_op_s[2] ^ r_op_s[1]) begin
                r_op_pend <= 1'b1;
                r_op      <= i_op_ctl;
                r_wdata   <= i_op_wdata;
            end
            if (r_init_done && (r_ref_cnt != 10'h3FF))
                r_ref_cnt <= r_ref_cnt + 10'd1;

            case (r_state)
                //-------------------------------------------------------------------------
                // JEDEC power-up and initialization (both ranks)
                //-------------------------------------------------------------------------
                S_INIT: begin
                    if (r_wait != 16'd0)
                        r_wait <= r_wait - 16'd1;
                    else begin
                        r_step <= r_step + 4'd1;
                        r_wait <= 16'd7;
                        case (r_step)
                            4'd0:  r_wait <= 16'd32767;                              // CKE low >= 200 us
                            4'd1:  begin r_cke <= 2'b11; r_wait <= 16'd63; end       // NOP >= 400 ns
                            4'd2:  begin r_cs_n <= 2'b00; r_cmd <= C_PRE; r_a <= 14'h0400; end
                            4'd3:  begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd2; r_a <= 14'h0000; end // EMR2
                            4'd4:  begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd3; r_a <= 14'h0000; end // EMR3
                            4'd5:  begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd1; r_a <= 14'h0004; end // EMR: DLL on, Rtt 75
                            4'd6:  begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd0; r_a <= 14'h0532; end // MR: DLL reset
                            4'd7:  begin r_cs_n <= 2'b00; r_cmd <= C_PRE; r_a <= 14'h0400; end
                            4'd8:  begin r_cs_n <= 2'b00; r_cmd <= C_REF; r_wait <= T_RFC; end
                            4'd9:  begin r_cs_n <= 2'b00; r_cmd <= C_REF; r_wait <= T_RFC; end
                            4'd10: begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd0; r_a <= 14'h0432; end // MR
                            4'd11: begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd1; r_a <= 14'h0384; end // EMR: OCD default
                            4'd12: begin r_cs_n <= 2'b00; r_cmd <= C_MRS; r_ba <= 3'd1; r_a <= 14'h0004; r_wait <= 16'd255; end // OCD exit
                            default: begin
                                r_state     <= S_IDLE;
                                r_init_done <= 1'b1;
                                r_ba        <= 3'd0;
                                r_a         <= 14'd0;
                            end
                        endcase
                    end
                end

                //-------------------------------------------------------------------------
                // Idle: refresh when due, else start a requested run or operation
                //-------------------------------------------------------------------------
                S_IDLE: begin
                    if (r_ref_cnt >= REF_INTERVAL) begin
                        r_cs_n      <= 2'b00;
                        r_cmd       <= C_REF;
                        r_ref_cnt   <= 10'd0;
                        r_ref_total <= r_ref_total + 16'd1;
                        r_wait      <= T_RFC;
                        r_state     <= S_REF;
                    end
                    else if (r_run_pend) begin
                        r_run_pend <= 1'b0;
                        r_cfg      <= i_cfg;
                        r_t        <= 8'd0;
                        r_state    <= S_TEST;
                    end
                    else if (r_op_pend && r_op[34]) begin
                        r_op_pend   <= 1'b0;
                        r_ops       <= r_ops + 16'd1;
                        r_events    <= r_events + 8'd1;
                        r_init_done <= 1'b0;
                        r_cke       <= 2'b00;
                        r_step      <= 4'd0;
                        r_wait      <= 16'd0;
                        r_run_pend  <= 1'b1;
                        r_state     <= S_INIT;
                    end
                    else if (r_op_pend && r_op[33]) begin
                        r_op_pend <= 1'b0;
                        r_ops     <= r_ops + 16'd1;
                        r_events  <= r_events + 8'd1;
                        r_cs_n    <= 2'b00;
                        r_cmd     <= C_MRS;
                        r_ba      <= r_op[15:13];
                        r_a       <= r_op[29:16];
                        r_wait    <= 16'd15;
                        r_state   <= S_REF;
                    end
                    else if (r_op_pend) begin
                        r_op_pend <= 1'b0;
                        r_bus_act <= 1'b0;
                        r_cfg     <= i_cfg;
                        r_t       <= 8'd0;
                        r_state   <= S_OP;
                    end
                    else if (i_bus_valid && !o_bus_pop) begin
                        // Map onto the operation fields: BA2 = 0
                        o_bus_pop <= 1'b1;
                        r_bus_act <= 1'b1;
                        r_op      <= {16'd0, i_bus_be, 7'd0, i_bus_write,
                                      1'b0, i_bus_addr[29:15], 1'b0, i_bus_addr[14:0]};
                        r_wdata   <= i_bus_wdata;
                        r_cfg     <= i_cfg;
                        r_t       <= 8'd0;
                        r_state   <= S_OP;
                    end
                end

                S_REF: begin
                    if (r_wait != 16'd0) r_wait <= r_wait - 16'd1;
                    else                 r_state <= S_IDLE;
                end

                //-------------------------------------------------------------------------
                // Calibration: write one burst to column 0, read it back
                //-------------------------------------------------------------------------
                S_TEST: begin
                    r_t <= r_t + 8'd1;
                    case (r_t)
                        8'd0:  begin r_odt <= w_odt_rank; r_hold <= 1'b0; end
                        8'd2:  begin r_cs_n <= w_cs_rank; r_cmd <= C_ACT; r_ba <= w_bank; r_a <= w_row; end
                        8'd6:  begin r_cs_n <= w_cs_rank; r_cmd <= C_WR;  r_ba <= w_bank; r_a <= 14'd0; end
                        8'd7:  begin r_dqs_oe <= 1'b1;                    // Preamble (low);
                                     r_dq_oe <= 1'b1;                     // DQ already on,
                                     r_dq_h <= w_beat0; r_dq_l <= w_beat0; end // holding beat 0
                        8'd8:  begin r_dqs_oe <= 1'b1; r_dqs_h <= 1'b1;
                                     r_dq_oe <= 1'b1; r_dq_h <= w_beat0; r_dq_l <= w_beat1; end
                        8'd9:  begin r_dqs_oe <= 1'b1; r_dqs_h <= 1'b1;
                                     r_dq_oe <= 1'b1; r_dq_h <= w_beat2; r_dq_l <= w_beat3; end
                        8'd14: r_odt <= 2'b00;
                        8'd20: begin r_cs_n <= w_cs_rank; r_cmd <= C_RD; r_ba <= w_bank; r_a <= 14'd0; end
                        8'd30: r_hold <= 1'b1;                            // Freeze the history
                        8'd32: begin r_cs_n <= 2'b00; r_cmd <= C_PRE; r_a <= 14'h0400; end
                        8'd36: r_burst <= w_sel_burst;
                        8'd40: begin
                            r_done   <= 1'b1;
                            r_runs   <= r_runs + 8'd1;
                            r_events <= r_events + 8'd1;
                            r_state  <= S_IDLE;
                        end
                        default: ;
                    endcase
                end

                //-------------------------------------------------------------------------
                // One read or write
                //-------------------------------------------------------------------------
                S_OP: begin
                    r_t <= r_t + 8'd1;
                    case (r_t)
                        8'd0:  begin r_odt <= w_write ? w_odt_rank : 2'b00; r_hold <= 1'b0; end
                        8'd2:  begin r_cs_n <= w_cs_rank; r_cmd <= C_ACT; r_ba <= w_bank; r_a <= w_row; end
                        8'd6:  begin
                            r_cs_n <= w_cs_rank;
                            r_cmd  <= w_write ? C_WR : C_RD;
                            r_ba   <= w_bank;
                            r_a    <= w_raw ? {4'd0, r_op[12:3]} : {4'd0, r_op[12:5], 2'b00};
                        end
                        8'd7:  if (w_write) begin                         // Preamble; DQ on early
                                   r_dqs_oe <= 1'b1; r_dq_oe <= 1'b1;
                                   r_dq_h   <= w_raw ? w_beat0 : r_wdata;
                                   r_dq_l   <= w_raw ? w_beat0 : r_wdata;
                               end
                        8'd8:  if (w_write) begin
                                   r_dqs_oe <= 1'b1; r_dqs_h <= 1'b1; r_dq_oe <= 1'b1;
                                   r_dq_h   <= w_raw ? w_beat0 : r_wdata;
                                   r_dq_l   <= w_raw ? w_beat1 : r_wdata;
                                   r_dm_h   <= (w_raw || w_beat_sel == 2'd0) ? ~(w_raw ? 8'hFF : w_be) : 8'hFF;
                                   r_dm_l   <= (w_raw || w_beat_sel == 2'd1) ? ~(w_raw ? 8'hFF : w_be) : 8'hFF;
                               end
                        8'd9:  if (w_write) begin
                                   r_dqs_oe <= 1'b1; r_dqs_h <= 1'b1; r_dq_oe <= 1'b1;
                                   r_dq_h   <= w_raw ? w_beat2 : r_wdata;
                                   r_dq_l   <= w_raw ? w_beat3 : r_wdata;
                                   r_dm_h   <= (w_raw || w_beat_sel == 2'd2) ? ~(w_raw ? 8'hFF : w_be) : 8'hFF;
                                   r_dm_l   <= (w_raw || w_beat_sel == 2'd3) ? ~(w_raw ? 8'hFF : w_be) : 8'hFF;
                               end
                        8'd14: r_odt <= 2'b00;
                        8'd16: if (!w_write) r_hold <= 1'b1;              // Freeze the history
                        8'd17: begin r_cs_n <= 2'b00; r_cmd <= C_PRE; r_a <= 14'h0400; end
                        // Bus reads return their beat on o_bus_rdata only, so a CPU or
                        // BAR2 access cannot overwrite the status a host operation
                        // left for BAR0 to read.
                        8'd22: if (!w_write) begin
                                   if (r_bus_act)
                                       o_bus_rdata <= w_sel_burst[64*w_beat_sel +: 64];
                                   else begin
                                       r_burst <= w_sel_burst;
                                       r_rbeat <= w_sel_burst[64*w_beat_sel +: 64];
                                   end
                               end
                        8'd23: begin
                            if (r_bus_act) begin
                                r_bus_total  <= r_bus_total + 16'd1;
                                o_bus_done   <= 1'b1;
                                o_bus_rvalid <= ~w_write;
                            end
                            else begin
                                r_ops    <= r_ops + 16'd1;
                                r_events <= r_events + 8'd1;
                            end
                            r_state  <= S_IDLE;
                        end
                        default: ;
                    endcase
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end

endmodule : gx75_ddr2_controller
`default_nettype wire
