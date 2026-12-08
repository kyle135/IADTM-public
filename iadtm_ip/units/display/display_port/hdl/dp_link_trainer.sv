//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        dp_link_trainer.sv
//  Module:      dp_link_trainer
//  Description:
//      DisplayPort link training driven by the sink, over dp_aux_ctrl. On a stable HPD:
//
//        1. SET_POWER = D0 (DPCD 0x600).
//        2. Read the 15 receiver capability bytes (0x000-0x00E): DPCD revision, maximum
//           link rate and lane count, TPS3 support and TRAINING_AUX_RD_INTERVAL. The link
//           rate is the highest of RBR / HBR / HBR2 that LINK_BW and the sink both allow;
//           the lane count is the lower of NLANES and the sink's, rounded down to 1, 2, 4.
//        3. Write LINK_BW_SET and LANE_COUNT_SET (0x100-0x101).
//        4. Clock recovery: send TPS1, write TRAINING_PATTERN_SET and the lane settings
//           (0x102-), wait, read LANEx_y_STATUS and the adjust requests (0x202-0x207). If
//           every lane has CR_DONE go to step 5. Otherwise take the swing and
//           pre-emphasis the sink asks for and try again; stop after CR_SAME_MAX tries at
//           one swing, CR_LOOP_MAX tries in all, or once every lane is at MAX_SWING.
//        5. Channel equalisation: send TPS2 (TPS3 at HBR2 when the sink supports it), wait,
//           read the status. Done when every lane has CR_DONE, CHANNEL_EQ_DONE and
//           SYMBOL_LOCKED and INTERLANE_ALIGN_DONE is set; otherwise follow the adjust
//           requests, at most EQ_LOOP_MAX reads. Losing CR_DONE fails the attempt.
//        6. Write TRAINING_PATTERN_SET = 0x20 (training off, scrambling still disabled:
//           this unit does not scramble yet) and stop sending the pattern.
//
//      A failed attempt writes 0x20, steps the link rate down one notch and starts again at
//      step 3; at RBR it fails for good. The wait after each pattern or lane write is 100 us
//      (CR) / 400 us (EQ), or TRAINING_AUX_RD_INTERVAL x 4 ms when that is not 0.
//
//      o_pattern tells the main link what to send (0 none, 1 TPS1, 2 TPS2, 3 TPS3). The
//      pattern starts before the AUX write that selects it and stops after the write that
//      ends it. o_trained or o_fail then holds until HPD drops. A failed AUX transaction
//      fails the training at once.
//
//      Active-low asynchronous reset.
//---------------------------------------------------------------------------------------
`default_nettype none
module dp_link_trainer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int CLK_KHZ     = 100_000,        // clk frequency in kHz
    parameter int NLANES      = 4,              // Source lanes: 1, 2 or 4
    parameter int LINK_BW     = 2,              // Highest link rate: 1 RBR, 2 HBR, 3 HBR2
    parameter int MAX_SWING   = 3,              // Highest voltage swing level the source drives
    parameter int MAX_PREEMPH = 3,              // Highest pre-emphasis level the source drives
    parameter int CR_SAME_MAX = 5,              // Clock-recovery tries at one swing
    parameter int CR_LOOP_MAX = 10,             // Clock-recovery tries in all
    parameter int EQ_LOOP_MAX = 5               // Channel-equalisation status reads
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          clk,                   // System clock
    input  wire          rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Sink presence                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_hpd,                 // Stable hot-plug detect
    //------------------------------------------//---------------------------------------
    // AUX transactions (to dp_aux_ctrl)        // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_req_valid,           // Request present
    input  wire          i_req_ready,           // The engine is idle
    output logic [3:0]   o_req_cmd,             // AUX command
    output logic [19:0]  o_req_addr,            // DPCD address
    output logic [4:0]   o_req_len,             // Data bytes
    output logic [127:0] o_req_wdata,           // Write data
    input  wire          i_done,                // Transaction ended (pulse)
    input  wire [2:0]    i_status,              // 0 = ACK
    input  wire [4:0]    i_rlen,                // Read bytes returned
    input  wire [127:0]  i_rdata,               // Read data
    //------------------------------------------//---------------------------------------
    // Training result                          // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [1:0]   o_pattern,             // Main-link pattern: 0 none, 1 TPS1, 2 TPS2, 3 TPS3
    output logic         o_trained,             // Link trained
    output logic         o_fail,                // Training failed
    output logic [2:0]   o_fail_code,           // 1 AUX, 2 sink capabilities, 3 CR, 4 EQ
    output wire  [7:0]   o_link_rate,           // LINK_BW_SET code: 0x06, 0x0A or 0x14
    output wire  [2:0]   o_lanes,               // Lane count
    output wire  [7:0]   o_swing,               // Voltage swing level, 2 bits per lane
    output wire  [7:0]   o_preemph              // Pre-emphasis level, 2 bits per lane
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int         US_CLKS = CLK_KHZ / 1000;
    localparam logic [1:0] TOP_IDX = 2'(LINK_BW - 1);

    localparam logic [2:0] FC_NONE = 3'd0, FC_AUX = 3'd1, FC_CAPS = 3'd2,
                           FC_CR   = 3'd3, FC_EQ  = 3'd4;

    localparam logic [1:0] OFF_TRAINED = 2'd0, OFF_RETRAIN = 2'd1, OFF_FAIL = 2'd2;

    typedef enum logic [3:0] {
        STEP_WAKE    = 4'd0,   // SET_POWER = D0
        STEP_CAPS    = 4'd1,   // read the receiver capabilities
        STEP_LINK    = 4'd2,   // LINK_BW_SET, LANE_COUNT_SET
        STEP_CR_PAT  = 4'd3,   // TPS1 and the lane settings
        STEP_CR_STAT = 4'd4,   // read the status after TPS1
        STEP_CR_ADJ  = 4'd5,   // new lane settings during clock recovery
        STEP_EQ_PAT  = 4'd6,   // TPS2 / TPS3 and the lane settings
        STEP_EQ_STAT = 4'd7,   // read the status after TPS2 / TPS3
        STEP_EQ_ADJ  = 4'd8,   // new lane settings during equalisation
        STEP_OFF     = 4'd9    // training off
    } step_t;

    typedef enum logic [2:0] {
        T_IDLE     = 3'd0,
        T_ISSUE    = 3'd1,
        T_WAIT_AUX = 3'd2,
        T_WAIT_US  = 3'd3,
        T_TRAINED  = 3'd4,
        T_FAIL     = 3'd5,
        T_ABORT    = 3'd6
    } tstate_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    tstate_t       r_state;
    step_t         r_step;           // AUX transaction in flight
    step_t         r_next_step;      // Transaction to issue after the wait
    logic [1:0]    r_rate_idx;       // 0 RBR, 1 HBR, 2 HBR2
    logic [2:0]    r_lanes;          // Lane count in use
    logic          r_sink_tps3;      // Sink supports TPS3
    logic [6:0]    r_rd_interval;    // TRAINING_AUX_RD_INTERVAL
    logic [1:0]    r_swing [0:3];    // Voltage swing level per lane
    logic [1:0]    r_pe    [0:3];    // Pre-emphasis level per lane
    logic [3:0]    r_same_cnt;       // CR tries at the current swing
    logic [3:0]    r_cr_loop;        // CR evaluations so far
    logic [3:0]    r_eq_cnt;         // EQ evaluations so far
    logic [1:0]    r_off_next;       // What follows the training-off write
    logic [2:0]    r_fail_code_next; // Fail code if it ends in failure
    logic [15:0]   r_us_div;         // Clocks into the microsecond
    logic [19:0]   r_wait_us;        // Microseconds left to wait

    logic [3:0]    w_act;            // Lane is in use
    logic [3:0]    w_cr;             // Lane CR_DONE
    logic [3:0]    w_eq;             // Lane CHANNEL_EQ_DONE and SYMBOL_LOCKED
    logic [1:0]    w_nvs [0:3];      // Swing the sink asks for, limited to MAX_SWING
    logic [1:0]    w_npe [0:3];      // Pre-emphasis the sink asks for, limited to MAX_PREEMPH
    logic          w_same_vs;        // The sink asks for the swing already in use
    logic          w_all_max;        // Every lane in use is at MAX_SWING
    logic [7:0]    w_lane_byte [0:3];// TRAINING_LANEx_SET value

    wire  [7:0]    w_s0 = i_rdata[7:0];      // 0x202 LANE0_1_STATUS
    wire  [7:0]    w_s1 = i_rdata[15:8];     // 0x203 LANE2_3_STATUS
    wire  [7:0]    w_s2 = i_rdata[23:16];    // 0x204 LANE_ALIGN_STATUS_UPDATED
    wire  [7:0]    w_s4 = i_rdata[39:32];    // 0x206 ADJUST_REQUEST_LANE0_1
    wire  [7:0]    w_s5 = i_rdata[47:40];    // 0x207 ADJUST_REQUEST_LANE2_3

    wire  [7:0]    w_cap_rev  = i_rdata[7:0];      // 0x000 DPCD_REV
    wire  [7:0]    w_cap_rate = i_rdata[15:8];     // 0x001 MAX_LINK_RATE
    wire  [7:0]    w_cap_lane = i_rdata[23:16];    // 0x002 MAX_LANE_COUNT
    wire  [7:0]    w_cap_intv = i_rdata[119:112];  // 0x00E TRAINING_AUX_RD_INTERVAL

    wire  [7:0]    w_rate_code = (r_rate_idx == 2'd2) ? 8'h14 :
                                 (r_rate_idx == 2'd1) ? 8'h0A : 8'h06;
    wire           w_use_tps3  = (r_rate_idx == 2'd2) && r_sink_tps3;
    wire  [19:0]   w_cr_wait_us = (r_rd_interval == 7'd0) ? 20'd100 : (20'(r_rd_interval) * 20'd4000);
    wire  [19:0]   w_eq_wait_us = (r_rd_interval == 7'd0) ? 20'd400 : (20'(r_rd_interval) * 20'd4000);

    wire           w_all_cr = &(w_cr | ~w_act);
    wire           w_all_eq = &(w_eq | ~w_act);
    wire           w_align  = w_s2[0];

    // The transaction's length matches what its step reads
    wire           w_rlen_ok = (r_step == STEP_CAPS)    ? (i_rlen == 5'd15) :
                               (r_step == STEP_CR_STAT || r_step == STEP_EQ_STAT) ? (i_rlen == 5'd6) : 1'b1;
    wire           w_aux_ok  = (i_status == 3'd0) && w_rlen_ok;

    // Sink capabilities: best link rate both ends allow, and the lane count
    logic          w_pick_ok;
    logic [1:0]    w_pick_idx;
    logic [2:0]    w_pick_lanes;
    always_comb begin : CAPS_PICK
        w_pick_ok  = 1'b1;
        w_pick_idx = 2'd0;
        if      (TOP_IDX >= 2'd2 && w_cap_rate >= 8'h14) w_pick_idx = 2'd2;
        else if (TOP_IDX >= 2'd1 && w_cap_rate >= 8'h0A) w_pick_idx = 2'd1;
        else if (w_cap_rate >= 8'h06)                     w_pick_idx = 2'd0;
        else                                              w_pick_ok  = 1'b0;

        if      (NLANES >= 4 && w_cap_lane[4:0] >= 5'd4) w_pick_lanes = 3'd4;
        else if (NLANES >= 2 && w_cap_lane[4:0] >= 5'd2) w_pick_lanes = 3'd2;
        else if (w_cap_lane[4:0] >= 5'd1)                w_pick_lanes = 3'd1;
        else begin
            w_pick_lanes = 3'd0;
            w_pick_ok    = 1'b0;
        end
        if (w_cap_rev == 8'h00) w_pick_ok = 1'b0;
    end : CAPS_PICK

    // Lane status and adjust requests, from the status read
    always_comb begin : STATUS_PARSE
        logic [7:0] st;
        logic [7:0] adj;
        logic [1:0] avs;
        logic [1:0] ape;
        w_same_vs = 1'b1;
        w_all_max = 1'b1;
        for (int i = 0; i < 4; i++) begin
            st  = (i < 2) ? w_s0 : w_s1;
            adj = (i < 2) ? w_s4 : w_s5;
            avs = (i % 2 == 0) ? adj[1:0] : adj[5:4];
            ape = (i % 2 == 0) ? adj[3:2] : adj[7:6];
            w_act[i] = (3'(i) < r_lanes);
            w_cr[i]  = (i % 2 == 0) ? st[0] : st[4];
            w_eq[i]  = (i % 2 == 0) ? (st[1] & st[2]) : (st[5] & st[6]);
            w_nvs[i] = (avs > 2'(MAX_SWING))   ? 2'(MAX_SWING)   : avs;
            w_npe[i] = (ape > 2'(MAX_PREEMPH)) ? 2'(MAX_PREEMPH) : ape;
            if (w_act[i]) begin
                if (w_nvs[i] != r_swing[i])        w_same_vs = 1'b0;
                if (r_swing[i] != 2'(MAX_SWING))   w_all_max = 1'b0;
            end
        end
    end : STATUS_PARSE

    always_comb begin : LANE_BYTES
        for (int i = 0; i < 4; i++)
            w_lane_byte[i] = {2'b00, (r_pe[i] == 2'(MAX_PREEMPH)), r_pe[i],
                              (r_swing[i] == 2'(MAX_SWING)), r_swing[i]};
    end : LANE_BYTES

    assign o_link_rate = w_rate_code;
    assign o_lanes     = r_lanes;
    assign o_swing     = {r_swing[3], r_swing[2], r_swing[1], r_swing[0]};
    assign o_preemph   = {r_pe[3], r_pe[2], r_pe[1], r_pe[0]};

    //-----------------------------------------------------------------------------------
    // The AUX request for the step in flight
    //-----------------------------------------------------------------------------------
    always_comb begin : REQUEST
        o_req_cmd   = 4'h8;                                 // native write
        o_req_addr  = 20'h00000;
        o_req_len   = 5'd1;
        o_req_wdata = '0;
        case (r_step)
            STEP_WAKE: begin
                o_req_addr        = 20'h00600;
                o_req_wdata[7:0]  = 8'h01;                  // D0
            end
            STEP_CAPS: begin
                o_req_cmd         = 4'h9;
                o_req_len         = 5'd15;
            end
            STEP_LINK: begin
                o_req_addr        = 20'h00100;
                o_req_len         = 5'd2;
                o_req_wdata[7:0]  = w_rate_code;
                o_req_wdata[15:8] = {5'b00000, r_lanes};
            end
            STEP_CR_PAT, STEP_EQ_PAT: begin
                o_req_addr        = 20'h00102;
                o_req_len         = {2'b00, r_lanes} + 5'd1;
                o_req_wdata[7:0]  = (r_step == STEP_CR_PAT) ? 8'h21 : (w_use_tps3 ? 8'h23 : 8'h22);
                o_req_wdata[15:8] = w_lane_byte[0];
                o_req_wdata[23:16] = w_lane_byte[1];
                o_req_wdata[31:24] = w_lane_byte[2];
                o_req_wdata[39:32] = w_lane_byte[3];
            end
            STEP_CR_ADJ, STEP_EQ_ADJ: begin
                o_req_addr        = 20'h00103;
                o_req_len         = {2'b00, r_lanes};
                o_req_wdata[7:0]  = w_lane_byte[0];
                o_req_wdata[15:8] = w_lane_byte[1];
                o_req_wdata[23:16] = w_lane_byte[2];
                o_req_wdata[31:24] = w_lane_byte[3];
            end
            STEP_CR_STAT, STEP_EQ_STAT: begin
                o_req_cmd         = 4'h9;
                o_req_addr        = 20'h00202;
                o_req_len         = 5'd6;
            end
            STEP_OFF: begin
                o_req_addr        = 20'h00102;
                o_req_wdata[7:0]  = 8'h20;                  // no pattern, scrambling disabled
            end
            default: ;
        endcase
    end : REQUEST

    //-----------------------------------------------------------------------------------
    // Training FSM
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : TRAIN_FSM
        if (!rst_n) begin
            r_state          <= T_IDLE;
            r_step           <= STEP_WAKE;
            r_next_step      <= STEP_WAKE;
            r_rate_idx       <= 2'd0;
            r_lanes          <= 3'd0;
            r_sink_tps3      <= 1'b0;
            r_rd_interval    <= 7'd0;
            r_same_cnt       <= 4'd0;
            r_cr_loop        <= 4'd0;
            r_eq_cnt         <= 4'd0;
            r_off_next       <= OFF_TRAINED;
            r_fail_code_next <= FC_NONE;
            r_us_div         <= 16'd0;
            r_wait_us        <= 20'd0;
            o_req_valid      <= 1'b0;
            o_pattern        <= 2'd0;
            o_trained        <= 1'b0;
            o_fail           <= 1'b0;
            o_fail_code      <= FC_NONE;
            for (int i = 0; i < 4; i++) begin
                r_swing[i] <= 2'd0;
                r_pe[i]    <= 2'd0;
            end
        end
        else begin
            case (r_state)
                //-------------------------------------------------------------
                T_IDLE: begin
                    if (i_hpd && i_req_ready) begin
                        r_rate_idx  <= TOP_IDX;
                        r_step      <= STEP_WAKE;
                        o_req_valid <= 1'b1;
                        r_state     <= T_ISSUE;
                    end
                end

                T_ISSUE: begin
                    if (o_req_valid && i_req_ready) begin
                        o_req_valid <= 1'b0;
                        r_state     <= T_WAIT_AUX;
                    end
                end

                //-------------------------------------------------------------
                // A transaction ended: act on the step it was.
                //-------------------------------------------------------------
                T_WAIT_AUX: begin
                    if (i_done) begin
                        if (!w_aux_ok && r_step != STEP_OFF) begin
                            o_pattern   <= 2'd0;
                            o_fail      <= 1'b1;
                            o_fail_code <= FC_AUX;
                            r_state     <= T_FAIL;
                        end
                        else begin
                            case (r_step)
                                STEP_WAKE: begin
                                    r_step      <= STEP_CAPS;
                                    o_req_valid <= 1'b1;
                                    r_state     <= T_ISSUE;
                                end

                                STEP_CAPS: begin
                                    if (w_pick_ok) begin
                                        r_rate_idx    <= w_pick_idx;
                                        r_lanes       <= w_pick_lanes;
                                        r_sink_tps3   <= w_cap_lane[6];
                                        r_rd_interval <= w_cap_intv[6:0];
                                        r_step        <= STEP_LINK;
                                        o_req_valid   <= 1'b1;
                                        r_state       <= T_ISSUE;
                                    end
                                    else begin
                                        o_fail      <= 1'b1;
                                        o_fail_code <= FC_CAPS;
                                        r_state     <= T_FAIL;
                                    end
                                end

                                STEP_LINK: begin
                                    for (int i = 0; i < 4; i++) begin
                                        r_swing[i] <= 2'd0;
                                        r_pe[i]    <= 2'd0;
                                    end
                                    r_same_cnt  <= 4'd1;
                                    r_cr_loop   <= 4'd0;
                                    o_pattern   <= 2'd1;            // TPS1 starts before the write
                                    r_step      <= STEP_CR_PAT;
                                    o_req_valid <= 1'b1;
                                    r_state     <= T_ISSUE;
                                end

                                STEP_CR_PAT, STEP_CR_ADJ: begin
                                    r_next_step <= STEP_CR_STAT;
                                    r_wait_us   <= w_cr_wait_us;
                                    r_us_div    <= 16'd0;
                                    r_state     <= T_WAIT_US;
                                end

                                STEP_EQ_PAT, STEP_EQ_ADJ: begin
                                    r_next_step <= STEP_EQ_STAT;
                                    r_wait_us   <= w_eq_wait_us;
                                    r_us_div    <= 16'd0;
                                    r_state     <= T_WAIT_US;
                                end

                                STEP_CR_STAT: begin
                                    if (w_all_cr) begin
                                        o_pattern   <= w_use_tps3 ? 2'd3 : 2'd2;
                                        r_eq_cnt    <= 4'd0;
                                        r_step      <= STEP_EQ_PAT;
                                        o_req_valid <= 1'b1;
                                        r_state     <= T_ISSUE;
                                    end
                                    else if (r_same_cnt >= 4'(CR_SAME_MAX) || w_all_max ||
                                             r_cr_loop >= 4'(CR_LOOP_MAX - 1)) begin
                                        r_fail_code_next <= FC_CR;
                                        r_off_next       <= (r_rate_idx != 2'd0) ? OFF_RETRAIN : OFF_FAIL;
                                        if (r_rate_idx != 2'd0) r_rate_idx <= r_rate_idx - 2'd1;
                                        r_step      <= STEP_OFF;
                                        o_req_valid <= 1'b1;
                                        r_state     <= T_ISSUE;
                                    end
                                    else begin
                                        for (int i = 0; i < 4; i++) begin
                                            r_swing[i] <= w_nvs[i];
                                            r_pe[i]    <= w_npe[i];
                                        end
                                        r_same_cnt  <= w_same_vs ? (r_same_cnt + 4'd1) : 4'd1;
                                        r_cr_loop   <= r_cr_loop + 4'd1;
                                        r_step      <= STEP_CR_ADJ;
                                        o_req_valid <= 1'b1;
                                        r_state     <= T_ISSUE;
                                    end
                                end

                                STEP_EQ_STAT: begin
                                    if (w_all_cr && w_all_eq && w_align) begin
                                        r_off_next  <= OFF_TRAINED;
                                        r_step      <= STEP_OFF;
                                        o_req_valid <= 1'b1;
                                        r_state     <= T_ISSUE;
                                    end
                                    else if (!w_all_cr || r_eq_cnt >= 4'(EQ_LOOP_MAX - 1)) begin
                                        r_fail_code_next <= w_all_cr ? FC_EQ : FC_CR;
                                        r_off_next       <= (r_rate_idx != 2'd0) ? OFF_RETRAIN : OFF_FAIL;
                                        if (r_rate_idx != 2'd0) r_rate_idx <= r_rate_idx - 2'd1;
                                        r_step      <= STEP_OFF;
                                        o_req_valid <= 1'b1;
                                        r_state     <= T_ISSUE;
                                    end
                                    else begin
                                        for (int i = 0; i < 4; i++) begin
                                            r_swing[i] <= w_nvs[i];
                                            r_pe[i]    <= w_npe[i];
                                        end
                                        r_eq_cnt    <= r_eq_cnt + 4'd1;
                                        r_step      <= STEP_EQ_ADJ;
                                        o_req_valid <= 1'b1;
                                        r_state     <= T_ISSUE;
                                    end
                                end

                                STEP_OFF: begin
                                    o_pattern <= 2'd0;
                                    case (r_off_next)
                                        OFF_TRAINED: begin
                                            o_trained <= 1'b1;
                                            r_state   <= T_TRAINED;
                                        end
                                        OFF_RETRAIN: begin
                                            r_step      <= STEP_LINK;
                                            o_req_valid <= 1'b1;
                                            r_state     <= T_ISSUE;
                                        end
                                        default: begin
                                            o_fail      <= 1'b1;
                                            o_fail_code <= r_fail_code_next;
                                            r_state     <= T_FAIL;
                                        end
                                    endcase
                                end

                                default: r_state <= T_ABORT;
                            endcase
                        end
                    end
                end

                //-------------------------------------------------------------
                // Wait out the training interval, then issue the next read.
                //-------------------------------------------------------------
                T_WAIT_US: begin
                    if (r_us_div == 16'(US_CLKS - 1)) begin
                        r_us_div <= 16'd0;
                        if (r_wait_us == 20'd1) begin
                            r_step      <= r_next_step;
                            o_req_valid <= 1'b1;
                            r_state     <= T_ISSUE;
                        end
                        else r_wait_us <= r_wait_us - 20'd1;
                    end
                    else r_us_div <= r_us_div + 16'd1;
                end

                T_TRAINED, T_FAIL: ;                // held until HPD drops

                T_ABORT: begin
                    if (i_req_ready && !o_req_valid) r_state <= T_IDLE;
                end

                default: r_state <= T_ABORT;
            endcase

            // HPD gone: stop the pattern, forget the result, wait for the engine to idle.
            if (!i_hpd && r_state != T_IDLE && r_state != T_ABORT) begin
                o_pattern   <= 2'd0;
                o_trained   <= 1'b0;
                o_fail      <= 1'b0;
                o_fail_code <= FC_NONE;
                o_req_valid <= 1'b0;
                r_state     <= T_ABORT;
            end
        end
    end : TRAIN_FSM

endmodule : dp_link_trainer
`default_nettype wire
