//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_dsp.sv
//  Module:      snes_dsp
//  Description:
//      S-DSP: eight voices (BRR decode, Gaussian interpolation, pitch modulation, ADSR and
//      GAIN envelopes, noise), the echo unit and the 128 registers, giving a stereo sample
//      every 32 i_ce pulses. Each pulse runs one of the chip's 32 phases, in its order. A
//      phase is a short micro-sequence on i_clk with one multiplier, so o_busy is high
//      for up to 17 clocks after i_ce; the parent gives this block the RAM port while
//      it is high, with i_ram_rdat one clock after o_ram_adr.
//      Register writes (i_reg_wr with i_ce, or with no phase running) land between phases.
//      Register, BRR buffer and echo history memories have no reset. FLG resets to $E0.
//
//  Date:        2026-11-05
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_dsp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // [CLK] Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ce,                 // One pulse per phase (1.024 MHz)
    //------------------------------------------//---------------------------------------
    // Registers                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [6:0]    i_reg_adr,            // Register address
    input  wire           i_reg_wr,             // Register write
    input  wire  [7:0]    i_reg_wdat,           // Register write data
    output logic [7:0]    o_reg_rdat,           // Register read, one clock after i_reg_adr
    //------------------------------------------//---------------------------------------
    // Sound RAM                                // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_busy,               // A phase is running: RAM port is ours
    output logic [15:0]   o_ram_adr,            // RAM address
    output logic          o_ram_wr,             // RAM write
    output logic [7:0]    o_ram_wdat,           // RAM write data
    input  wire  [7:0]    i_ram_rdat,           // RAM read data, one clock after the address
    //------------------------------------------//---------------------------------------
    // Audio                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]   o_left,               // Left sample, signed
    output logic [15:0]   o_right,              // Right sample, signed
    output logic          o_valid               // One pulse per sample (32 kHz)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Global registers
    localparam logic [6:0] R_MVOLL = 7'h0C;
    localparam logic [6:0] R_MVOLR = 7'h1C;
    localparam logic [6:0] R_EVOLL = 7'h2C;
    localparam logic [6:0] R_EVOLR = 7'h3C;
    localparam logic [6:0] R_KON   = 7'h4C;
    localparam logic [6:0] R_KOFF  = 7'h5C;
    localparam logic [6:0] R_FLG   = 7'h6C;
    localparam logic [6:0] R_ENDX  = 7'h7C;
    localparam logic [6:0] R_EFB   = 7'h0D;
    localparam logic [6:0] R_PMON  = 7'h2D;
    localparam logic [6:0] R_NON   = 7'h3D;
    localparam logic [6:0] R_EON   = 7'h4D;
    localparam logic [6:0] R_DIR   = 7'h5D;
    localparam logic [6:0] R_ESA   = 7'h6D;
    localparam logic [6:0] R_EDL   = 7'h7D;
    // Voice registers (low nibble)
    localparam logic [3:0] V_VOLL   = 4'h0;
    localparam logic [3:0] V_VOLR   = 4'h1;
    localparam logic [3:0] V_PITCHL = 4'h2;
    localparam logic [3:0] V_PITCHH = 4'h3;
    localparam logic [3:0] V_SRCN   = 4'h4;
    localparam logic [3:0] V_ADSR0  = 4'h5;
    localparam logic [3:0] V_ADSR1  = 4'h6;
    localparam logic [3:0] V_GAIN   = 4'h7;
    localparam logic [3:0] V_ENVX   = 4'h8;
    localparam logic [3:0] V_OUTX   = 4'h9;
    localparam logic [3:0] V_FIR    = 4'hF;
    // Envelope modes
    localparam logic [1:0] ENV_RELEASE = 2'd0;
    localparam logic [1:0] ENV_ATTACK  = 2'd1;
    localparam logic [1:0] ENV_DECAY   = 2'd2;
    localparam logic [1:0] ENV_SUSTAIN = 2'd3;
    // Other constants
    localparam logic [14:0] COUNTER_LAST   = 15'd30719; // The rate counter wraps at 30720
    localparam logic [14:0] NOISE_RESET    = 15'h4000;
    localparam logic [7:0]  FLG_RESET      = 8'hE0;
    localparam logic [14:0] INTERP_DECODE = 15'h4000;  // interp_pos at which BRR decodes
    localparam logic [3:0]  BRR_BLOCK      = 4'd9;      // Bytes per BRR block
    localparam logic [15:0] BRR_NEXT_BLOCK = 16'd9;
    localparam logic [3:0]  BUF_SIZE       = 4'd12;     // Decoded samples per voice
    localparam logic [10:0] ENV_MAX        = 11'h7FF;
    localparam logic [12:0] ENV_ATTACK_STEP = 13'h020;
    localparam logic [12:0] ENV_ATTACK_FAST = 13'h400;
    localparam logic [12:0] ENV_BENT_STEP   = 13'h008;
    localparam logic [10:0] ENV_RELEASE_STEP = 11'h008;

    // Micro-sequences. V<n> are the voice steps, M<n> and E<n> the misc and echo steps of the
    // phase that number names.
    localparam logic [4:0] OP_V1  = 5'd0;
    localparam logic [4:0] OP_V2  = 5'd1;
    localparam logic [4:0] OP_V3A = 5'd2;
    localparam logic [4:0] OP_V3B = 5'd3;
    localparam logic [4:0] OP_V3C = 5'd4;
    localparam logic [4:0] OP_V4  = 5'd5;
    localparam logic [4:0] OP_V5  = 5'd6;
    localparam logic [4:0] OP_V6  = 5'd7;
    localparam logic [4:0] OP_V7  = 5'd8;
    localparam logic [4:0] OP_V8  = 5'd9;
    localparam logic [4:0] OP_V9  = 5'd10;
    localparam logic [4:0] OP_M27 = 5'd11;
    localparam logic [4:0] OP_M28 = 5'd12;
    localparam logic [4:0] OP_M29 = 5'd13;
    localparam logic [4:0] OP_M30 = 5'd14;
    localparam logic [4:0] OP_E22 = 5'd15;
    localparam logic [4:0] OP_E23 = 5'd16;
    localparam logic [4:0] OP_E24 = 5'd17;
    localparam logic [4:0] OP_E25 = 5'd18;
    localparam logic [4:0] OP_E26 = 5'd19;
    localparam logic [4:0] OP_E27 = 5'd20;
    localparam logic [4:0] OP_E28 = 5'd21;
    localparam logic [4:0] OP_E29 = 5'd22;
    localparam logic [4:0] OP_E30 = 5'd23;

    // {last step of its phase, micro-sequence, voice}
    localparam int          STEPS = 101;
    localparam logic [6:0]  STEP_LAST = 7'(STEPS - 1);
    localparam logic [8:0]  STEP_ROM [0:STEPS-1] = '{
        {1'b0, OP_V5, 3'd0}, {1'b1, OP_V2, 3'd1},  // Phase 0
        {1'b0, OP_V6, 3'd0}, {1'b0, OP_V3A, 3'd1}, {1'b0, OP_V3B, 3'd1}, {1'b1, OP_V3C, 3'd1},  // Phase 1
        {1'b0, OP_V7, 3'd0}, {1'b0, OP_V1, 3'd3}, {1'b1, OP_V4, 3'd1},  // Phase 2
        {1'b0, OP_V8, 3'd0}, {1'b0, OP_V5, 3'd1}, {1'b1, OP_V2, 3'd2},  // Phase 3
        {1'b0, OP_V9, 3'd0}, {1'b0, OP_V6, 3'd1}, {1'b0, OP_V3A, 3'd2}, {1'b0, OP_V3B, 3'd2}, {1'b1, OP_V3C, 3'd2},  // Phase 4
        {1'b0, OP_V7, 3'd1}, {1'b0, OP_V1, 3'd4}, {1'b1, OP_V4, 3'd2},  // Phase 5
        {1'b0, OP_V8, 3'd1}, {1'b0, OP_V5, 3'd2}, {1'b1, OP_V2, 3'd3},  // Phase 6
        {1'b0, OP_V9, 3'd1}, {1'b0, OP_V6, 3'd2}, {1'b0, OP_V3A, 3'd3}, {1'b0, OP_V3B, 3'd3}, {1'b1, OP_V3C, 3'd3},  // Phase 7
        {1'b0, OP_V7, 3'd2}, {1'b0, OP_V1, 3'd5}, {1'b1, OP_V4, 3'd3},  // Phase 8
        {1'b0, OP_V8, 3'd2}, {1'b0, OP_V5, 3'd3}, {1'b1, OP_V2, 3'd4},  // Phase 9
        {1'b0, OP_V9, 3'd2}, {1'b0, OP_V6, 3'd3}, {1'b0, OP_V3A, 3'd4}, {1'b0, OP_V3B, 3'd4}, {1'b1, OP_V3C, 3'd4},  // Phase 10
        {1'b0, OP_V7, 3'd3}, {1'b0, OP_V1, 3'd6}, {1'b1, OP_V4, 3'd4},  // Phase 11
        {1'b0, OP_V8, 3'd3}, {1'b0, OP_V5, 3'd4}, {1'b1, OP_V2, 3'd5},  // Phase 12
        {1'b0, OP_V9, 3'd3}, {1'b0, OP_V6, 3'd4}, {1'b0, OP_V3A, 3'd5}, {1'b0, OP_V3B, 3'd5}, {1'b1, OP_V3C, 3'd5},  // Phase 13
        {1'b0, OP_V7, 3'd4}, {1'b0, OP_V1, 3'd7}, {1'b1, OP_V4, 3'd5},  // Phase 14
        {1'b0, OP_V8, 3'd4}, {1'b0, OP_V5, 3'd5}, {1'b1, OP_V2, 3'd6},  // Phase 15
        {1'b0, OP_V9, 3'd4}, {1'b0, OP_V6, 3'd5}, {1'b0, OP_V3A, 3'd6}, {1'b0, OP_V3B, 3'd6}, {1'b1, OP_V3C, 3'd6},  // Phase 16
        {1'b0, OP_V1, 3'd0}, {1'b0, OP_V7, 3'd5}, {1'b1, OP_V4, 3'd6},  // Phase 17
        {1'b0, OP_V8, 3'd5}, {1'b0, OP_V5, 3'd6}, {1'b1, OP_V2, 3'd7},  // Phase 18
        {1'b0, OP_V9, 3'd5}, {1'b0, OP_V6, 3'd6}, {1'b0, OP_V3A, 3'd7}, {1'b0, OP_V3B, 3'd7}, {1'b1, OP_V3C, 3'd7},  // Phase 19
        {1'b0, OP_V1, 3'd1}, {1'b0, OP_V7, 3'd6}, {1'b1, OP_V4, 3'd7},  // Phase 20
        {1'b0, OP_V8, 3'd6}, {1'b0, OP_V5, 3'd7}, {1'b1, OP_V2, 3'd0},  // Phase 21
        {1'b0, OP_V3A, 3'd0}, {1'b0, OP_V9, 3'd6}, {1'b0, OP_V6, 3'd7}, {1'b1, OP_E22, 3'd0},  // Phase 22
        {1'b0, OP_V7, 3'd7}, {1'b1, OP_E23, 3'd0},  // Phase 23
        {1'b0, OP_V8, 3'd7}, {1'b1, OP_E24, 3'd0},  // Phase 24
        {1'b0, OP_V3B, 3'd0}, {1'b0, OP_V9, 3'd7}, {1'b1, OP_E25, 3'd0},  // Phase 25
        {1'b1, OP_E26, 3'd0},  // Phase 26
        {1'b0, OP_M27, 3'd0}, {1'b1, OP_E27, 3'd0},  // Phase 27
        {1'b0, OP_M28, 3'd0}, {1'b1, OP_E28, 3'd0},  // Phase 28
        {1'b0, OP_M29, 3'd0}, {1'b1, OP_E29, 3'd0},  // Phase 29
        {1'b0, OP_M30, 3'd0}, {1'b0, OP_E30, 3'd0}, {1'b1, OP_V3C, 3'd0},  // Phase 30
        {1'b0, OP_V4, 3'd0}, {1'b1, OP_V1, 3'd2}   // Phase 31
    };

    // Gaussian interpolation curve, one half (from the hardware's table)
    localparam logic [10:0] GAUSS [0:511] = '{
        11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0, 11'd0,
        11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd1, 11'd2, 11'd2, 11'd2, 11'd2, 11'd2,
        11'd2, 11'd2, 11'd3, 11'd3, 11'd3, 11'd3, 11'd3, 11'd4, 11'd4, 11'd4, 11'd4, 11'd4, 11'd5, 11'd5, 11'd5, 11'd5,
        11'd6, 11'd6, 11'd6, 11'd6, 11'd7, 11'd7, 11'd7, 11'd8, 11'd8, 11'd8, 11'd9, 11'd9, 11'd9, 11'd10, 11'd10, 11'd10,
        11'd11, 11'd11, 11'd11, 11'd12, 11'd12, 11'd13, 11'd13, 11'd14, 11'd14, 11'd15, 11'd15, 11'd15, 11'd16, 11'd16, 11'd17, 11'd17,
        11'd18, 11'd19, 11'd19, 11'd20, 11'd20, 11'd21, 11'd21, 11'd22, 11'd23, 11'd23, 11'd24, 11'd24, 11'd25, 11'd26, 11'd27, 11'd27,
        11'd28, 11'd29, 11'd29, 11'd30, 11'd31, 11'd32, 11'd32, 11'd33, 11'd34, 11'd35, 11'd36, 11'd36, 11'd37, 11'd38, 11'd39, 11'd40,
        11'd41, 11'd42, 11'd43, 11'd44, 11'd45, 11'd46, 11'd47, 11'd48, 11'd49, 11'd50, 11'd51, 11'd52, 11'd53, 11'd54, 11'd55, 11'd56,
        11'd58, 11'd59, 11'd60, 11'd61, 11'd62, 11'd64, 11'd65, 11'd66, 11'd67, 11'd69, 11'd70, 11'd71, 11'd73, 11'd74, 11'd76, 11'd77,
        11'd78, 11'd80, 11'd81, 11'd83, 11'd84, 11'd86, 11'd87, 11'd89, 11'd90, 11'd92, 11'd94, 11'd95, 11'd97, 11'd99, 11'd100, 11'd102,
        11'd104, 11'd106, 11'd107, 11'd109, 11'd111, 11'd113, 11'd115, 11'd117, 11'd118, 11'd120, 11'd122, 11'd124, 11'd126, 11'd128, 11'd130, 11'd132,
        11'd134, 11'd137, 11'd139, 11'd141, 11'd143, 11'd145, 11'd147, 11'd150, 11'd152, 11'd154, 11'd156, 11'd159, 11'd161, 11'd163, 11'd166, 11'd168,
        11'd171, 11'd173, 11'd175, 11'd178, 11'd180, 11'd183, 11'd186, 11'd188, 11'd191, 11'd193, 11'd196, 11'd199, 11'd201, 11'd204, 11'd207, 11'd210,
        11'd212, 11'd215, 11'd218, 11'd221, 11'd224, 11'd227, 11'd230, 11'd233, 11'd236, 11'd239, 11'd242, 11'd245, 11'd248, 11'd251, 11'd254, 11'd257,
        11'd260, 11'd263, 11'd267, 11'd270, 11'd273, 11'd276, 11'd280, 11'd283, 11'd286, 11'd290, 11'd293, 11'd297, 11'd300, 11'd304, 11'd307, 11'd311,
        11'd314, 11'd318, 11'd321, 11'd325, 11'd328, 11'd332, 11'd336, 11'd339, 11'd343, 11'd347, 11'd351, 11'd354, 11'd358, 11'd362, 11'd366, 11'd370,
        11'd374, 11'd378, 11'd381, 11'd385, 11'd389, 11'd393, 11'd397, 11'd401, 11'd405, 11'd410, 11'd414, 11'd418, 11'd422, 11'd426, 11'd430, 11'd434,
        11'd439, 11'd443, 11'd447, 11'd451, 11'd456, 11'd460, 11'd464, 11'd469, 11'd473, 11'd477, 11'd482, 11'd486, 11'd491, 11'd495, 11'd499, 11'd504,
        11'd508, 11'd513, 11'd517, 11'd522, 11'd527, 11'd531, 11'd536, 11'd540, 11'd545, 11'd550, 11'd554, 11'd559, 11'd563, 11'd568, 11'd573, 11'd577,
        11'd582, 11'd587, 11'd592, 11'd596, 11'd601, 11'd606, 11'd611, 11'd615, 11'd620, 11'd625, 11'd630, 11'd635, 11'd640, 11'd644, 11'd649, 11'd654,
        11'd659, 11'd664, 11'd669, 11'd674, 11'd678, 11'd683, 11'd688, 11'd693, 11'd698, 11'd703, 11'd708, 11'd713, 11'd718, 11'd723, 11'd728, 11'd732,
        11'd737, 11'd742, 11'd747, 11'd752, 11'd757, 11'd762, 11'd767, 11'd772, 11'd777, 11'd782, 11'd787, 11'd792, 11'd797, 11'd802, 11'd806, 11'd811,
        11'd816, 11'd821, 11'd826, 11'd831, 11'd836, 11'd841, 11'd846, 11'd851, 11'd855, 11'd860, 11'd865, 11'd870, 11'd875, 11'd880, 11'd884, 11'd889,
        11'd894, 11'd899, 11'd904, 11'd908, 11'd913, 11'd918, 11'd923, 11'd927, 11'd932, 11'd937, 11'd941, 11'd946, 11'd951, 11'd955, 11'd960, 11'd965,
        11'd969, 11'd974, 11'd978, 11'd983, 11'd988, 11'd992, 11'd997, 11'd1001, 11'd1005, 11'd1010, 11'd1014, 11'd1019, 11'd1023, 11'd1027, 11'd1032, 11'd1036,
        11'd1040, 11'd1045, 11'd1049, 11'd1053, 11'd1057, 11'd1061, 11'd1066, 11'd1070, 11'd1074, 11'd1078, 11'd1082, 11'd1086, 11'd1090, 11'd1094, 11'd1098, 11'd1102,
        11'd1106, 11'd1109, 11'd1113, 11'd1117, 11'd1121, 11'd1125, 11'd1128, 11'd1132, 11'd1136, 11'd1139, 11'd1143, 11'd1146, 11'd1150, 11'd1153, 11'd1157, 11'd1160,
        11'd1164, 11'd1167, 11'd1170, 11'd1174, 11'd1177, 11'd1180, 11'd1183, 11'd1186, 11'd1190, 11'd1193, 11'd1196, 11'd1199, 11'd1202, 11'd1205, 11'd1207, 11'd1210,
        11'd1213, 11'd1216, 11'd1219, 11'd1221, 11'd1224, 11'd1227, 11'd1229, 11'd1232, 11'd1234, 11'd1237, 11'd1239, 11'd1241, 11'd1244, 11'd1246, 11'd1248, 11'd1251,
        11'd1253, 11'd1255, 11'd1257, 11'd1259, 11'd1261, 11'd1263, 11'd1265, 11'd1267, 11'd1269, 11'd1270, 11'd1272, 11'd1274, 11'd1275, 11'd1277, 11'd1279, 11'd1280,
        11'd1282, 11'd1283, 11'd1284, 11'd1286, 11'd1287, 11'd1288, 11'd1290, 11'd1291, 11'd1292, 11'd1293, 11'd1294, 11'd1295, 11'd1296, 11'd1297, 11'd1297, 11'd1298,
        11'd1299, 11'd1300, 11'd1300, 11'd1301, 11'd1302, 11'd1302, 11'd1303, 11'd1303, 11'd1303, 11'd1304, 11'd1304, 11'd1304, 11'd1304, 11'd1304, 11'd1305, 11'd1305
    };

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    (* ramstyle = "M9K, no_rw_check" *) logic [7:0]  r_regs [0:127];
    (* ramstyle = "M9K, no_rw_check" *) logic [15:0] r_buf [0:127];    // {voice, index}
    (* ramstyle = "M9K, no_rw_check" *) logic [14:0] r_hist [0:15];    // {channel, index}
    logic [7:0]  r_reg_q;                       // Register memory read
    logic [15:0] r_buf_q;                       // BRR buffer read
    logic [14:0] r_hist_q;                      // Echo history read
    logic [10:0] r_gauss_q;                     // Gaussian curve read
    // Sequencer
    logic        r_busy;                        // A phase is running
    logic [6:0]  r_step;                        // Next or current step
    logic [3:0]  r_uop;                         // Position in the micro-sequence
    // Global registers
    logic [7:0]  r_mvol [0:1];
    logic [7:0]  r_evol [0:1];
    logic [7:0]  r_koff;
    logic [7:0]  r_flg;
    logic [7:0]  r_endx;
    logic [7:0]  r_efb;
    logic [7:1]  r_pmon;                        // Voice 0 has no modulation
    logic [7:0]  r_non;
    logic [7:0]  r_eon;
    logic [7:0]  r_dir;
    logic [7:0]  r_esa;
    logic [3:0]  r_edl;
    // Per voice
    logic [14:0] r_interp_pos [0:7];            // Fractional position; $1000 is one sample
    logic [15:0] r_brr_adr [0:7];               // Current BRR block
    logic [3:0]  r_brr_ofs [0:7];               // Next byte within the block
    logic [1:0]  r_buf_pos [0:7];               // Next write to the buffer, in groups of 4
    logic [2:0]  r_kon_delay [0:7];             // Key-on setup samples left
    logic [1:0]  r_env_mode [0:7];
    logic [10:0] r_env [0:7];
    logic        r_env_bent [0:7];              // Hidden level is past the GAIN bend point
    logic [7:0]  r_envx_out [0:7];              // Next ENVX
    // Values shared from step to step, as on the chip
    logic        r_every_other;                 // Toggles every sample; KON and KOFF on 1
    logic [7:0]  r_new_kon;                     // Written by KON, cleared once acted on
    logic [7:0]  r_kon;
    logic [14:0] r_noise;
    logic [14:0] r_counter;                     // Rate counter, counts down
    logic [1:0]  r_counter_mod3;
    logic [2:0]  r_counter_mod5;
    logic [7:0]  r_lat_pmon;
    logic [7:0]  r_lat_non;
    logic [7:0]  r_lat_eon;
    logic [7:0]  r_lat_dir;
    logic [7:0]  r_lat_koff;
    logic [7:0]  r_lat_esa;
    logic        r_lat_echo_ro;                 // FLG bit 5: echo writes off
    logic [7:0]  r_srcn;
    logic [15:0] r_dir_adr;                     // Directory entry of the next V2
    logic [15:0] r_next_adr;                    // Start or loop address from the directory
    logic [7:0]  r_adsr0;
    logic [14:0] r_pitch;
    logic [7:0]  r_brr_hdr;
    logic [7:0]  r_brr_byte;
    logic [15:0] r_brr_nyb;                     // Four nibbles of the decode, top first
    logic [15:0] r_brr_p1;                      // Previous decoded sample
    logic [15:0] r_brr_p2;                      // The one before that
    logic [7:0]  r_looped;                      // Voice bit if V4 looped this sample
    logic [15:0] r_output;                      // Voice output after the envelope
    logic [19:0] r_acc;                         // Interpolation sum
    logic [7:0]  r_endx_buf;
    logic [7:0]  r_envx_buf;
    logic [7:0]  r_outx_buf;
    // Echo
    logic [2:0]  r_hist_pos;
    logic [14:0] r_echo_ofs;
    logic [14:0] r_echo_len;
    logic [15:0] r_echo_ptr;
    logic [7:1]  r_ram_lo;                      // Low byte of a 16-bit read; bit 0 is dropped
    logic [15:0] r_main_out [0:1];
    logic [15:0] r_echo_out [0:1];
    logic [19:0] r_echo_in [0:1];               // FIR sum, then 16 bits from E25
    logic [15:0] r_vol_part;                    // First half of a two-volume sum

    // Combinational signals
    logic        c_reg_rd;                      // Register memory read enable
    logic [6:0]  c_reg_radr;
    logic        c_reg_wr;
    logic [6:0]  c_reg_wadr;
    logic [7:0]  c_reg_wdat;
    logic [6:0]  c_buf_radr;
    logic [8:0]  c_gauss_adr;
    logic [3:0]  c_hist_radr;                   // {channel, index}
    logic signed [17:0] c_mul_a;
    logic signed [17:0] c_mul_b;
    logic        c_done;                        // Last micro-op of this step
    logic [3:0]  c_fir_uop;                     // FIR position within an echo step
    logic [2:0]  c_fir_i;                       // FIR coefficient number
    logic [4:0]  c_rate;                        // Rate under test
    // BRR decode of the top nibble of r_brr_nyb
    logic signed [19:0] c_brr_s;
    logic signed [19:0] c_brr_p1;
    logic signed [19:0] c_brr_p2;
    logic signed [19:0] c_brr_sum;
    logic [14:0] c_brr_clamped;                 // Doubled, so the top bit drops out
    logic [15:0] c_brr_out;
    // Envelope
    logic signed [12:0] c_env;                  // Level before the limit
    logic [10:0] c_env_next;                    // Next level
    logic [1:0]  c_env_mode_next;
    logic        c_env_bent_next;
    logic        c_env_store_level;             // Rate fired, or release
    logic [4:0]  c_env_rate;
    logic [7:0]  c_env_data;

    // Wire / connectivity signals
    wire  [8:0]  w_step_word;
    wire         w_last;                        // Step is the last of its phase
    wire  [4:0]  w_op;
    wire  [2:0]  w_v;
    wire  [7:0]  w_vbit;                        // This voice's bit
    // verilator lint_off UNUSEDSIGNAL
    wire  signed [35:0] w_mul_p;                // Only bits 30:6 are ever needed
    // verilator lint_on UNUSEDSIGNAL
    wire  signed [19:0] w_p6;                   // Product >> 6
    wire  signed [19:0] w_p7;                   // Product >> 7
    wire  signed [19:0] w_p11;                  // Product >> 11
    wire  [14:0] w_pitch_mod;                   // Pitch modulation amount (mod 2^15)
    wire  [15:0] w_env_input;                   // Interpolated or noise, before the envelope
    wire  [3:0]  w_interp_idx;                  // Interpolation sample, before the wrap
    wire         w_rate_fire;
    wire  [14:0] w_interp_step;                 // Next position, before the limit
    wire  [15:0] w_interp_sum;
    wire  [3:0]  w_brr_ofs_next;
    wire         w_is_fir;
    wire  [14:0] w_echo_ofs_next;
    wire  [14:0] w_echo_len_next;

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_busy      = r_busy;
    assign w_step_word = STEP_ROM[r_step];
    assign w_last      = w_step_word[8];
    assign w_op        = w_step_word[7:3];
    assign w_v         = w_step_word[2:0];
    assign w_vbit      = 8'(8'd1 << w_v);
    assign w_mul_p     = c_mul_a * c_mul_b;
    assign w_p6        = w_mul_p[25:6];
    assign w_p7        = w_mul_p[26:7];
    assign w_p11       = w_mul_p[30:11];
    assign w_pitch_mod = w_mul_p[24:10];
    assign w_is_fir    = (w_op == OP_E22) || (w_op == OP_E23) || (w_op == OP_E24)
                         || (w_op == OP_E25);
    assign w_env_input = r_lat_non[w_v] ? {r_noise, 1'b0} : clamp16_even(r_acc);
    assign w_interp_sum  = {1'b0, r_interp_pos[w_v] & 15'h3FFF} + {1'b0, r_pitch};
    assign w_interp_step = w_interp_sum[15] ? 15'h7FFF : w_interp_sum[14:0];
    assign w_brr_ofs_next = r_brr_ofs[w_v] + 4'd2;
    assign w_echo_len_next = (r_echo_ofs == 15'd0) ? {r_edl, 11'd0} : r_echo_len;
    assign w_echo_ofs_next = ((r_echo_ofs + 15'd4) >= w_echo_len_next) ? 15'd0 : (r_echo_ofs + 15'd4);

    // Saturate a signed sum to 16 bits
    function automatic logic [15:0] clamp16(input logic signed [19:0] x);
        if (x > 20'sd32767)       return 16'h7FFF;
        else if (x < -20'sd32768) return 16'h8000;
        else                      return x[15:0];
    endfunction

    // The same with bit 0 cleared
    function automatic logic [15:0] clamp16_even(input logic signed [19:0] x);
        return clamp16(x) & 16'hFFFE;
    endfunction

    // Sign-extend the low 16 bits (the chip's truncations to 16 bits)
    function automatic logic signed [19:0] sx16(input logic [15:0] x);
        return {{4{x[15]}}, x};
    endfunction

    // Buffer index modulo 12
    function automatic logic [3:0] buf_wrap(input logic [4:0] x);
        return (x >= 5'(BUF_SIZE)) ? 4'(x - 5'(BUF_SIZE)) : x[3:0];
    endfunction

    always_comb begin : RATE_SELECT
        c_rate = (w_op == OP_M30) ? r_flg[4:0] : c_env_rate;
    end : RATE_SELECT

    // Interpolation sample: r_interp_pos[14:12] + buffer position + 0..3; uop 1..4 reads 0..3
    assign w_interp_idx = buf_wrap(5'({2'b00, r_interp_pos[w_v][14:12]})
                                    + 5'({1'b0, r_buf_pos[w_v], 2'b00})
                                    + 5'(r_uop[2:0]) - 5'd1);

    always_comb begin : FIR_POSITION
        // Reads alternate: left history (with the coefficient) on even positions, right on odd;
        // each result arrives one clock later.
        c_fir_uop = (w_op == OP_E22) ? (r_uop - 4'd4) : r_uop;
        case (w_op)
            OP_E22:  c_fir_i = 3'd0;
            OP_E23:  c_fir_i = 3'd1 + c_fir_uop[3:1];
            OP_E24:  c_fir_i = 3'd3 + c_fir_uop[3:1];
            default: c_fir_i = 3'd6 + c_fir_uop[3:1];
        endcase
    end : FIR_POSITION

    always_comb begin : MEMORY_AND_MULTIPLIER
        c_reg_rd    = 1'b0;
        c_reg_radr  = i_reg_adr;
        c_reg_wr    = 1'b0;
        c_reg_wadr  = i_reg_adr;
        c_reg_wdat  = i_reg_wdat;
        c_buf_radr  = {w_v, 4'd0};
        c_gauss_adr = 9'd0;
        c_hist_radr = 4'd0;
        c_mul_a     = 18'sd0;
        c_mul_b     = 18'sd0;
        c_done      = 1'b1;
        o_ram_adr   = 16'd0;
        o_ram_wr    = 1'b0;
        o_ram_wdat  = 8'd0;

        if (!r_busy) begin
            c_reg_rd = 1'b1;
            c_reg_wr = i_reg_wr;
        end
        else if (w_is_fir && (w_op != OP_E23 || r_uop <= 4'd4) && (w_op != OP_E22 || r_uop >= 4'd4)) begin
            // Shared FIR section of E22-E25
            c_reg_rd    = !c_fir_uop[0];
            c_reg_radr  = {c_fir_i, V_FIR};
            c_hist_radr = {c_fir_uop[0], 3'(r_hist_pos + c_fir_i + 3'd1)};
            c_mul_a     = {{3{r_hist_q[14]}}, r_hist_q};
            c_mul_b     = {{10{r_reg_q[7]}}, r_reg_q};
            case (w_op)
                OP_E22:  c_done = (r_uop == 4'd6);
                OP_E23:  c_done = 1'b0;
                OP_E24:  c_done = (r_uop == 4'd6);
                default: c_done = (r_uop == 4'd4);
            endcase
        end
        else begin
            case (w_op)
                OP_V1: begin
                    c_reg_rd   = (r_uop == 4'd0);
                    c_reg_radr = {w_v, V_SRCN};
                    c_done     = (r_uop == 4'd1);
                end
                OP_V2: begin
                    o_ram_adr  = r_dir_adr + ((r_kon_delay[w_v] != 3'd0) ? 16'd0 : 16'd2)
                                 + ((r_uop == 4'd0) ? 16'd0 : 16'd1);
                    c_reg_rd   = (r_uop != 4'd2);
                    c_reg_radr = {w_v, (r_uop == 4'd0) ? V_ADSR0 : V_PITCHL};
                    c_done     = (r_uop == 4'd2);
                end
                OP_V3A: begin
                    c_reg_rd   = (r_uop == 4'd0);
                    c_reg_radr = {w_v, V_PITCHH};
                    c_done     = (r_uop == 4'd1);
                end
                OP_V3B: begin
                    o_ram_adr = (r_uop == 4'd0) ? (r_brr_adr[w_v] + 16'(r_brr_ofs[w_v]))
                                                : r_brr_adr[w_v];
                    c_done    = (r_uop == 4'd2);
                end
                OP_V3C: begin
                    c_done = (r_uop == 4'd8);
                    case (r_uop)
                        4'd0: begin                     // Pitch modulation
                            c_mul_a = {{7{r_output[15]}}, r_output[15:5]};
                            c_mul_b = {3'b000, r_pitch};
                        end
                        4'd1, 4'd2, 4'd3, 4'd4, 4'd5: begin  // Interpolate: reads, then products
                            c_buf_radr = {w_v, w_interp_idx};
                            case (r_uop)
                                4'd1:    c_gauss_adr = {1'b0, ~r_interp_pos[w_v][11:4]};
                                4'd2:    c_gauss_adr = {1'b1, ~r_interp_pos[w_v][11:4]};
                                4'd3:    c_gauss_adr = {1'b1, r_interp_pos[w_v][11:4]};
                                default: c_gauss_adr = {1'b0, r_interp_pos[w_v][11:4]};
                            endcase
                            c_mul_a = {{2{r_buf_q[15]}}, r_buf_q};
                            c_mul_b = {7'd0, r_gauss_q};
                        end
                        4'd6: begin                     // Envelope applied; fetch its register
                            c_mul_a    = {{2{w_env_input[15]}}, w_env_input};
                            c_mul_b    = {7'd0, r_env[w_v]};
                            c_reg_rd   = 1'b1;
                            c_reg_radr = {w_v, r_adsr0[7] ? V_ADSR1 : V_GAIN};
                        end
                        default: ;
                    endcase
                end
                OP_V4: begin
                    case (r_uop)
                        4'd0: begin
                            o_ram_adr  = r_brr_adr[w_v] + 16'(r_brr_ofs[w_v]) + 16'd1;
                            c_buf_radr = {w_v, buf_wrap(5'({1'b0, r_buf_pos[w_v], 2'b00}) + 5'd11)};
                        end
                        4'd1:
                            c_buf_radr = {w_v, buf_wrap(5'({1'b0, r_buf_pos[w_v], 2'b00}) + 5'd10)};
                        4'd7: begin
                            c_reg_rd   = 1'b1;
                            c_reg_radr = {w_v, V_VOLL};
                        end
                        4'd8: begin
                            c_mul_a = {{2{r_output[15]}}, r_output};
                            c_mul_b = {{10{r_reg_q[7]}}, r_reg_q};
                        end
                        default: ;
                    endcase
                    c_done = (r_uop == 4'd8);
                end
                OP_V5: begin
                    c_reg_rd   = (r_uop == 4'd0);
                    c_reg_radr = {w_v, V_VOLR};
                    c_mul_a    = {{2{r_output[15]}}, r_output};
                    c_mul_b    = {{10{r_reg_q[7]}}, r_reg_q};
                    c_done     = (r_uop == 4'd1);
                end
                OP_V8: begin
                    c_reg_wr   = 1'b1;
                    c_reg_wadr = {w_v, V_OUTX};
                    c_reg_wdat = r_outx_buf;
                end
                OP_V9: begin
                    c_reg_wr   = 1'b1;
                    c_reg_wadr = {w_v, V_ENVX};
                    c_reg_wdat = r_envx_buf;
                end
                OP_M30: c_done = (r_uop == 4'd1);
                OP_E22: begin                           // Left echo sample read
                    o_ram_adr = r_echo_ptr + ((r_uop == 4'd2) ? 16'd1 : 16'd0);
                    c_done    = 1'b0;
                end
                OP_E23: begin                           // Right echo sample read
                    o_ram_adr = r_echo_ptr + ((r_uop == 4'd5) ? 16'd2 : 16'd3);
                    c_done    = (r_uop == 4'd7);
                end
                OP_E26: begin
                    c_done = (r_uop == 4'd3);
                    case (r_uop)
                        4'd0: begin
                            c_mul_a = {{2{r_main_out[0][15]}}, r_main_out[0]};
                            c_mul_b = {{10{r_mvol[0][7]}}, r_mvol[0]};
                        end
                        4'd1: begin
                            c_mul_a = {{2{r_echo_in[0][15]}}, r_echo_in[0][15:0]};
                            c_mul_b = {{10{r_evol[0][7]}}, r_evol[0]};
                        end
                        4'd2: begin
                            c_mul_a = {{2{r_echo_in[0][15]}}, r_echo_in[0][15:0]};
                            c_mul_b = {{10{r_efb[7]}}, r_efb};
                        end
                        default: begin
                            c_mul_a = {{2{r_echo_in[1][15]}}, r_echo_in[1][15:0]};
                            c_mul_b = {{10{r_efb[7]}}, r_efb};
                        end
                    endcase
                end
                OP_E27: begin
                    c_done = (r_uop == 4'd1);
                    if (r_uop == 4'd0) begin
                        c_mul_a = {{2{r_main_out[1][15]}}, r_main_out[1]};
                        c_mul_b = {{10{r_mvol[1][7]}}, r_mvol[1]};
                    end
                    else begin
                        c_mul_a = {{2{r_echo_in[1][15]}}, r_echo_in[1][15:0]};
                        c_mul_b = {{10{r_evol[1][7]}}, r_evol[1]};
                    end
                end
                OP_E29: begin
                    o_ram_adr  = r_echo_ptr + ((r_uop == 4'd0) ? 16'd0 : 16'd1);
                    o_ram_wr   = !r_lat_echo_ro;
                    o_ram_wdat = (r_uop == 4'd0) ? r_echo_out[0][7:0] : r_echo_out[0][15:8];
                    c_done     = (r_uop == 4'd1);
                end
                OP_E30: begin
                    o_ram_adr  = r_echo_ptr + ((r_uop == 4'd0) ? 16'd2 : 16'd3);
                    o_ram_wr   = !r_lat_echo_ro;
                    o_ram_wdat = (r_uop == 4'd0) ? r_echo_out[1][7:0] : r_echo_out[1][15:8];
                    c_done     = (r_uop == 4'd1);
                end
                default: ;
            endcase
        end
    end : MEMORY_AND_MULTIPLIER

    // One BRR sample from the top nibble, the header and the two samples before it
    always_comb begin : BRR_DECODE
        c_brr_s = {{16{r_brr_nyb[15]}}, r_brr_nyb[15:12]};
        c_brr_s = (c_brr_s << r_brr_hdr[7:4]) >>> 1;
        if (r_brr_hdr[7:4] >= 4'hD) c_brr_s = r_brr_nyb[15] ? -20'sd2048 : 20'sd0;
        c_brr_p1 = sx16(r_brr_p1);
        c_brr_p2 = sx16(r_brr_p2) >>> 1;
        case (r_brr_hdr[3:2])
            2'd0:    c_brr_sum = c_brr_s;
            2'd1:    c_brr_sum = c_brr_s + (c_brr_p1 >>> 1) + ((-c_brr_p1) >>> 5);
            2'd2:    c_brr_sum = c_brr_s + c_brr_p1 - c_brr_p2 + (c_brr_p2 >>> 4)
                                 + (((-20'sd3) * c_brr_p1) >>> 6);
            default: c_brr_sum = c_brr_s + c_brr_p1 - c_brr_p2
                                 + (((-20'sd13) * c_brr_p1) >>> 7)
                                 + ((20'sd3 * c_brr_p2) >>> 4);
        endcase
        c_brr_clamped = 15'(clamp16(c_brr_sum));
        c_brr_out = {c_brr_clamped, 1'b0};
    end : BRR_DECODE

    // One envelope step. r_reg_q is ADSR1 or GAIN by now.
    always_comb begin : ENVELOPE
        c_env             = {2'b00, r_env[w_v]};
        c_env_data        = r_reg_q;
        c_env_rate        = 5'd31;
        c_env_mode_next   = r_env_mode[w_v];
        c_env_bent_next   = r_env_bent[w_v];
        c_env_store_level = 1'b1;
        c_env_next        = r_env[w_v];
        if (r_env_mode[w_v] == ENV_RELEASE) begin
            c_env_next = (r_env[w_v] < ENV_RELEASE_STEP) ? 11'd0 : (r_env[w_v] - ENV_RELEASE_STEP);
        end
        else begin
            if (r_adsr0[7]) begin
                if (r_env_mode[w_v] == ENV_ATTACK) begin
                    c_env_rate = {r_adsr0[3:0], 1'b1};
                    c_env      = c_env + ((c_env_rate != 5'd31) ? ENV_ATTACK_STEP : ENV_ATTACK_FAST);
                end
                else begin
                    c_env      = exp_decay(c_env);
                    c_env_rate = (r_env_mode[w_v] == ENV_DECAY)
                                 ? {1'b1, r_adsr0[6:4], 1'b0} : c_env_data[4:0];
                end
            end
            else if (!c_env_data[7]) begin              // GAIN direct
                c_env      = {2'b00, c_env_data[6:0], 4'd0};
                c_env_rate = 5'd31;
            end
            else begin
                c_env_rate = c_env_data[4:0];
                case (c_env_data[6:5])
                    2'd0:    c_env = c_env - ENV_ATTACK_STEP;
                    2'd1:    c_env = exp_decay(c_env);
                    2'd2:    c_env = c_env + ENV_ATTACK_STEP;
                    default: c_env = c_env + (r_env_bent[w_v] ? ENV_BENT_STEP : ENV_ATTACK_STEP);
                endcase
            end
            if ((r_env_mode[w_v] == ENV_DECAY) && (c_env[12:8] == {2'b00, c_env_data[7:5]}))
                c_env_mode_next = ENV_SUSTAIN;
            // The hidden level is compared unsigned, so a negative one counts as past the bend.
            c_env_bent_next = (c_env[12:11] != 2'b00) || (c_env[10:9] == 2'b11);
            c_env_next      = c_env[10:0];
            if (c_env[12:11] != 2'b00) begin
                c_env_next = c_env[12] ? 11'd0 : ENV_MAX;
                if (r_env_mode[w_v] == ENV_ATTACK) c_env_mode_next = ENV_DECAY;
            end
            c_env_store_level = w_rate_fire;
        end
    end : ENVELOPE

    // Exponential decrease: level - 1 - (level - 1) >> 8
    function automatic logic signed [12:0] exp_decay(input logic signed [12:0] x);
        logic signed [12:0] y;
        y = x - 13'sd1;
        return y - (y >>> 8);
    endfunction

    // ENDX changes on its own and FLG has a reset value; the rest reads from the memory
    assign o_reg_rdat = (i_reg_adr == R_ENDX) ? r_endx : (i_reg_adr == R_FLG) ? r_flg : r_reg_q;

    //-----------------------------------------------------------------------------------
    //  Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : MEMORIES
        if (c_reg_rd) r_reg_q <= r_regs[c_reg_radr];
        if (c_reg_wr) r_regs[c_reg_wadr] <= c_reg_wdat;
        r_buf_q   <= r_buf[c_buf_radr];
        r_gauss_q <= GAUSS[c_gauss_adr];
        r_hist_q  <= r_hist[c_hist_radr];
        if (r_busy && (w_op == OP_V4) && (r_uop >= 4'd3) && (r_uop <= 4'd6))
            r_buf[{w_v, r_buf_pos[w_v], 2'(r_uop - 4'd3)}] <= c_brr_out;
        if (r_busy && (w_op == OP_E22) && (r_uop == 4'd3))
            r_hist[{1'b0, r_hist_pos}] <= {i_ram_rdat, r_ram_lo};
        if (r_busy && (w_op == OP_E23) && (r_uop == 4'd7))
            r_hist[{1'b1, r_hist_pos}] <= {i_ram_rdat, r_ram_lo};
    end : MEMORIES

    always_ff @(posedge i_clk) begin : STATE
        if (!i_rst_n) begin
            r_busy   <= 1'b0;
            r_step        <= '0;
            r_uop         <= '0;
            r_koff        <= '0;
            r_flg         <= FLG_RESET;
            r_endx        <= '0;
            r_efb         <= '0;
            r_pmon        <= '0;
            r_non         <= '0;
            r_eon         <= '0;
            r_dir         <= '0;
            r_esa         <= '0;
            r_edl         <= '0;
            for (int i = 0; i < 2; i++) begin
                r_mvol[i]     <= '0;
                r_evol[i]     <= '0;
                r_main_out[i] <= '0;
                r_echo_out[i] <= '0;
                r_echo_in[i]  <= '0;
            end
            for (int i = 0; i < 8; i++) begin
                r_interp_pos[i] <= '0;
                r_brr_adr[i]    <= '0;
                r_brr_ofs[i]    <= 4'd1;
                r_buf_pos[i]    <= '0;
                r_kon_delay[i]  <= '0;
                r_env_mode[i]   <= ENV_RELEASE;
                r_env[i]        <= '0;
                r_env_bent[i]   <= 1'b0;
                r_envx_out[i]   <= '0;
            end
            r_every_other <= 1'b1;
            r_new_kon     <= '0;
            r_kon         <= '0;
            r_noise       <= NOISE_RESET;
            r_counter     <= '0;
            r_counter_mod3 <= '0;
            r_counter_mod5 <= '0;
            r_lat_pmon    <= '0;
            r_lat_non     <= '0;
            r_lat_eon     <= '0;
            r_lat_dir     <= '0;
            r_lat_koff    <= '0;
            r_lat_esa     <= '0;
            r_lat_echo_ro <= 1'b0;
            r_srcn        <= '0;
            r_dir_adr     <= '0;
            r_next_adr    <= '0;
            r_adsr0       <= '0;
            r_pitch       <= '0;
            r_brr_hdr     <= '0;
            r_brr_byte    <= '0;
            r_brr_nyb     <= '0;
            r_brr_p1      <= '0;
            r_brr_p2      <= '0;
            r_looped      <= '0;
            r_output      <= '0;
            r_acc         <= '0;
            r_endx_buf    <= '0;
            r_envx_buf    <= '0;
            r_outx_buf    <= '0;
            r_hist_pos    <= '0;
            r_echo_ofs    <= '0;
            r_echo_len    <= '0;
            r_echo_ptr    <= '0;
            r_ram_lo      <= '0;
            r_vol_part    <= '0;
            o_left        <= '0;
            o_right       <= '0;
            o_valid       <= 1'b0;
        end
        else begin
            o_valid <= 1'b0;

            //---------------------------------------------------------------------------
            // Register writes, between phases
            //---------------------------------------------------------------------------
            if (!r_busy && i_reg_wr) begin
                case (i_reg_adr)
                    R_MVOLL: r_mvol[0] <= i_reg_wdat;
                    R_MVOLR: r_mvol[1] <= i_reg_wdat;
                    R_EVOLL: r_evol[0] <= i_reg_wdat;
                    R_EVOLR: r_evol[1] <= i_reg_wdat;
                    R_KON:   r_new_kon <= i_reg_wdat;
                    R_KOFF:  r_koff    <= i_reg_wdat;
                    R_FLG:   r_flg     <= i_reg_wdat;
                    R_ENDX: begin                   // Always cleared, whatever is written
                        r_endx     <= 8'd0;
                        r_endx_buf <= 8'd0;
                    end
                    R_EFB:   r_efb  <= i_reg_wdat;
                    R_PMON:  r_pmon <= i_reg_wdat[7:1];
                    R_NON:   r_non  <= i_reg_wdat;
                    R_EON:   r_eon  <= i_reg_wdat;
                    R_DIR:   r_dir  <= i_reg_wdat;
                    R_ESA:   r_esa  <= i_reg_wdat;
                    R_EDL:   r_edl  <= i_reg_wdat[3:0];
                    default: ;
                endcase
                if (i_reg_adr[3:0] == V_ENVX) r_envx_buf <= i_reg_wdat;
                if (i_reg_adr[3:0] == V_OUTX) r_outx_buf <= i_reg_wdat;
            end

            //---------------------------------------------------------------------------
            // Sequencer
            //---------------------------------------------------------------------------
            if (i_ce && !r_busy) begin
                r_busy <= 1'b1;
                r_uop       <= 4'd0;
            end
            else if (r_busy) begin
                if (c_done) begin
                    r_uop  <= 4'd0;
                    r_step <= (r_step == STEP_LAST) ? 7'd0 : (r_step + 7'd1);
                    if (w_last) r_busy <= 1'b0;
                end
                else begin
                    r_uop <= r_uop + 4'd1;
                end

                //-----------------------------------------------------------------------
                // Micro-operations
                //-----------------------------------------------------------------------
                case (w_op)
                    OP_V1: begin
                        if (r_uop == 4'd0) r_dir_adr <= {r_lat_dir, 8'd0} + {6'd0, r_srcn, 2'd0};
                        else               r_srcn    <= r_reg_q;
                    end
                    OP_V2: begin
                        case (r_uop)
                            4'd1: begin
                                r_next_adr[7:0] <= i_ram_rdat;
                                r_adsr0         <= r_reg_q;
                            end
                            4'd2: begin
                                r_next_adr[15:8] <= i_ram_rdat;
                                r_pitch          <= {7'd0, r_reg_q};
                            end
                            default: ;
                        endcase
                    end
                    OP_V3A: if (r_uop == 4'd1) r_pitch <= {1'b0, r_reg_q[5:0], r_pitch[7:0]};
                    OP_V3B: begin
                        if (r_uop == 4'd1) r_brr_byte <= i_ram_rdat;
                        if (r_uop == 4'd2) r_brr_hdr  <= i_ram_rdat;
                    end
                    OP_V3C: begin
                        case (r_uop)
                            4'd0: begin
                                if (r_lat_pmon[w_v]) r_pitch <= r_pitch + w_pitch_mod;
                                if (r_kon_delay[w_v] != 3'd0) begin
                                    if (r_kon_delay[w_v] == 3'd5) begin
                                        r_brr_adr[w_v] <= r_next_adr;
                                        r_brr_ofs[w_v] <= 4'd1;
                                        r_buf_pos[w_v] <= 2'd0;
                                        r_brr_hdr      <= 8'd0;
                                    end
                                    r_env[w_v]       <= 11'd0;
                                    r_env_bent[w_v]  <= 1'b0;
                                    r_kon_delay[w_v] <= r_kon_delay[w_v] - 3'd1;
                                    r_interp_pos[w_v] <= ((r_kon_delay[w_v] - 3'd1) & 3'd3) != 3'd0
                                                         ? INTERP_DECODE : 15'd0;
                                    r_pitch <= 15'd0;
                                end
                            end
                            4'd2: r_acc <= w_p11;
                            4'd3, 4'd4: r_acc <= r_acc + w_p11;
                            4'd5: r_acc <= sx16(r_acc[15:0]) + w_p11;
                            4'd6: begin
                                r_output        <= {w_p11[15:1], 1'b0};
                                r_envx_out[w_v] <= {1'b0, r_env[w_v][10:4]};
                            end
                            4'd7: begin
                                if (r_flg[7] || (r_brr_hdr[1:0] == 2'd1)) begin
                                    r_env_mode[w_v] <= ENV_RELEASE;
                                    r_env[w_v]      <= 11'd0;
                                end
                                if (r_every_other) begin
                                    if (r_lat_koff[w_v]) r_env_mode[w_v] <= ENV_RELEASE;
                                    if (r_kon[w_v]) begin
                                        r_kon_delay[w_v] <= 3'd5;
                                        r_env_mode[w_v]  <= ENV_ATTACK;
                                    end
                                end
                            end
                            4'd8: begin
                                if (r_kon_delay[w_v] == 3'd0) begin
                                    r_env_mode[w_v] <= c_env_mode_next;
                                    r_env_bent[w_v] <= c_env_bent_next;
                                    if (c_env_store_level) r_env[w_v] <= c_env_next;
                                end
                            end
                            default: ;
                        endcase
                    end
                    OP_V4: begin
                        case (r_uop)
                            4'd0: begin
                                r_looped <= 8'd0;
                                if (r_interp_pos[w_v] < INTERP_DECODE) r_uop <= 4'd7;
                            end
                            4'd1: begin
                                r_brr_nyb <= {r_brr_byte, i_ram_rdat};
                                r_brr_p1  <= r_buf_q;
                            end
                            4'd2: r_brr_p2 <= r_buf_q;
                            4'd3, 4'd4, 4'd5, 4'd6: begin
                                r_brr_nyb <= {r_brr_nyb[11:0], 4'd0};
                                r_brr_p1  <= c_brr_out;
                                r_brr_p2  <= r_brr_p1;
                                if (r_uop == 4'd6) begin
                                    r_buf_pos[w_v] <= (r_buf_pos[w_v] == 2'd2) ? 2'd0
                                                                               : (r_buf_pos[w_v] + 2'd1);
                                    r_brr_ofs[w_v] <= w_brr_ofs_next;
                                    if (w_brr_ofs_next >= BRR_BLOCK) begin
                                        r_brr_ofs[w_v] <= 4'd1;
                                        r_brr_adr[w_v] <= r_brr_adr[w_v] + BRR_NEXT_BLOCK;
                                        if (r_brr_hdr[0]) begin
                                            r_brr_adr[w_v] <= r_next_adr;
                                            r_looped       <= w_vbit;
                                        end
                                    end
                                end
                            end
                            4'd7: r_interp_pos[w_v] <= w_interp_step;
                            4'd8: begin
                                r_main_out[0] <= clamp16(sx16(r_main_out[0]) + w_p7);
                                if (r_lat_eon[w_v])
                                    r_echo_out[0] <= clamp16(sx16(r_echo_out[0]) + w_p7);
                            end
                            default: ;
                        endcase
                    end
                    OP_V5: begin
                        if (r_uop == 4'd1) begin
                            r_main_out[1] <= clamp16(sx16(r_main_out[1]) + w_p7);
                            if (r_lat_eon[w_v])
                                r_echo_out[1] <= clamp16(sx16(r_echo_out[1]) + w_p7);
                            r_endx_buf <= (r_kon_delay[w_v] == 3'd5)
                                          ? ((r_endx | r_looped) & ~w_vbit) : (r_endx | r_looped);
                        end
                    end
                    OP_V6: r_outx_buf <= r_output[15:8];
                    OP_V7: begin
                        r_endx     <= r_endx_buf;
                        r_envx_buf <= r_envx_out[w_v];
                    end
                    OP_M27: r_lat_pmon <= {r_pmon, 1'b0};
                    OP_M28: begin
                        r_lat_non <= r_non;
                        r_lat_eon <= r_eon;
                        r_lat_dir <= r_dir;
                    end
                    OP_M29: begin
                        r_every_other <= !r_every_other;
                        if (!r_every_other) r_new_kon <= r_new_kon & ~r_kon;
                    end
                    OP_M30: begin
                        if (r_uop == 4'd0) begin
                            if (r_every_other) begin
                                r_kon      <= r_new_kon;
                                r_lat_koff <= r_koff;
                            end
                            r_counter      <= (r_counter == 15'd0) ? COUNTER_LAST
                                                                   : (r_counter - 15'd1);
                            r_counter_mod3 <= (r_counter_mod3 == 2'd0) ? 2'd2
                                                                       : (r_counter_mod3 - 2'd1);
                            r_counter_mod5 <= (r_counter_mod5 == 3'd0) ? 3'd4
                                                                       : (r_counter_mod5 - 3'd1);
                        end
                        else if (w_rate_fire) begin
                            r_noise <= {r_noise[1] ^ r_noise[0], r_noise[14:1]};
                        end
                    end
                    OP_E22: begin
                        if (r_uop == 4'd0) begin
                            r_hist_pos <= r_hist_pos + 3'd1;
                            r_echo_ptr <= {r_lat_esa, 8'd0} + {1'b0, r_echo_ofs};
                        end
                        if (r_uop == 4'd2) r_ram_lo <= i_ram_rdat[7:1];
                        if (r_uop >= 4'd4) begin
                            if (c_fir_uop == 4'd1) r_echo_in[0] <= w_p6;
                            if (c_fir_uop == 4'd2) r_echo_in[1] <= w_p6;
                        end
                    end
                    OP_E23: begin
                        if (r_uop <= 4'd4 && r_uop != 4'd0) begin
                            r_echo_in[r_uop[0] ? 0 : 1] <= r_echo_in[r_uop[0] ? 0 : 1] + w_p6;
                        end
                        if (r_uop == 4'd6) r_ram_lo <= i_ram_rdat[7:1];
                    end
                    OP_E24: begin
                        if (r_uop != 4'd0)
                            r_echo_in[r_uop[0] ? 0 : 1] <= r_echo_in[r_uop[0] ? 0 : 1] + w_p6;
                    end
                    OP_E25: begin
                        case (r_uop)
                            4'd1: r_echo_in[0] <= r_echo_in[0] + w_p6;
                            4'd2: r_echo_in[1] <= r_echo_in[1] + w_p6;
                            4'd3: r_echo_in[0] <= {4'd0, clamp16_even(sx16(r_echo_in[0][15:0]) + sx16(w_p6[15:0]))};
                            4'd4: r_echo_in[1] <= {4'd0, clamp16_even(sx16(r_echo_in[1][15:0]) + sx16(w_p6[15:0]))};
                            default: ;
                        endcase
                    end
                    OP_E26: begin
                        case (r_uop)
                            4'd0: r_vol_part    <= w_p7[15:0];
                            4'd1: r_main_out[0] <= clamp16(sx16(r_vol_part) + sx16(w_p7[15:0]));
                            4'd2: r_echo_out[0] <= clamp16_even(sx16(r_echo_out[0]) + sx16(w_p7[15:0]));
                            default: r_echo_out[1] <= clamp16_even(sx16(r_echo_out[1]) + sx16(w_p7[15:0]));
                        endcase
                    end
                    OP_E27: begin
                        if (r_uop == 4'd0) begin
                            r_vol_part <= w_p7[15:0];
                        end
                        else begin
                            o_left  <= r_flg[6] ? 16'd0 : r_main_out[0];
                            o_right <= r_flg[6] ? 16'd0 : clamp16(sx16(r_vol_part) + sx16(w_p7[15:0]));
                            o_valid <= 1'b1;
                            r_main_out[0] <= 16'd0;
                            r_main_out[1] <= 16'd0;
                        end
                    end
                    OP_E28: r_lat_echo_ro <= r_flg[5];
                    OP_E29: begin
                        if (r_uop == 4'd0) begin
                            r_lat_esa  <= r_esa;
                            r_echo_len <= w_echo_len_next;
                            r_echo_ofs <= w_echo_ofs_next;
                        end
                        else begin
                            r_echo_out[0] <= 16'd0;
                            r_lat_echo_ro <= r_flg[5];
                        end
                    end
                    OP_E30: if (r_uop == 4'd1) r_echo_out[1] <= 16'd0;
                    default: ;
                endcase
            end
        end
    end : STATE

    //-----------------------------------------------------------------------------------
    //  Module instances
    //-----------------------------------------------------------------------------------
    snes_dsp_rate
    u_rate
    (   //-----------------------------------------//------------------------------------
        // Rate test                               // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_rate             ( c_rate            ), // [I][5]   Rate number
        .i_cnt_low          ( r_counter[10:0]   ), // [I][11]  Low bits of the counter
        .i_cnt_mod3         ( r_counter_mod3    ), // [I][2]   Counter modulo 3
        .i_cnt_mod5         ( r_counter_mod5    ), // [I][3]   Counter modulo 5
        .o_fire             ( w_rate_fire       )); // [O][1]   This rate fires now

endmodule : snes_dsp
`default_nettype wire
