//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        snes_dsp_rate.sv
//  Module:      snes_dsp_rate
//  Description:
//      Rate test of the S-DSP envelope and noise clocks. Rate 0 never fires; every other
//      rate fires when (counter + offset) is a multiple of its period. Each period is
//      2^k x 1, 3 or 5, and the three offsets go with those factors, so the test needs
//      only the low bits of the sum and the counter's residues modulo 3 and 5.
//
//  Date:        2026-11-05
//---------------------------------------------------------------------------------------
`default_nettype none
module snes_dsp_rate
(   //------------------------------------------//---------------------------------------
    // Rate test                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [4:0]    i_rate,               // Rate number
    input  wire  [10:0]   i_cnt_low,            // Low bits of the counter
    input  wire  [1:0]    i_cnt_mod3,           // Counter modulo 3
    input  wire  [2:0]    i_cnt_mod5,           // Counter modulo 5
    output logic          o_fire                // This rate fires now
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [10:0] OFFSET_3   = 11'd1040;  // Rates of 2^k x 3; 1040 mod 3 = 2
    localparam logic [10:0] OFFSET_5   = 11'd536;   // Rates of 2^k x 5; 536 mod 5 = 1
    localparam logic [1:0]  MOD3_FIRES = 2'd1;      // (1 + 2) mod 3 = 0
    localparam logic [2:0]  MOD5_FIRES = 3'd4;      // (4 + 1) mod 5 = 0
    // k of each period, rate 0 unused: 2048, 1536, 1280, 1024, 768, 640, 512, ... 2, 1
    localparam logic [3:0]  RATE_K [0:31] = '{
        4'd0, 4'd11, 4'd9, 4'd8, 4'd10, 4'd8, 4'd7, 4'd9,
        4'd7, 4'd6, 4'd8, 4'd6, 4'd5, 4'd7, 4'd5, 4'd4,
        4'd6, 4'd4, 4'd3, 4'd5, 4'd3, 4'd2, 4'd4, 4'd2,
        4'd1, 4'd3, 4'd1, 4'd0, 4'd2, 4'd0, 4'd1, 4'd0
    };

    //-----------------------------------------------------------------------------------
    //  Local nets
    //-----------------------------------------------------------------------------------
    // Combinational signals
    logic [1:0]  c_class;                       // 0: 2^k, 1: 2^k x 3, 2: 2^k x 5
    logic [10:0] c_sum;                         // Low bits of counter + offset
    logic [10:0] c_mask;                        // Low k bits

    //-----------------------------------------------------------------------------------
    //  Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : RATE_TEST
        // From rate 1 the classes repeat 2^k, 2^k x 3, 2^k x 5 up to rate 29; 30 and 31 are 2^k.
        c_class = 2'd0;
        if (i_rate >= 5'd2 && i_rate <= 5'd29) begin
            case (i_rate)
                5'd2, 5'd5, 5'd8, 5'd11, 5'd14, 5'd17, 5'd20, 5'd23, 5'd26, 5'd29: c_class = 2'd1;
                5'd3, 5'd6, 5'd9, 5'd12, 5'd15, 5'd18, 5'd21, 5'd24, 5'd27:        c_class = 2'd2;
                default:                                                           c_class = 2'd0;
            endcase
        end
        c_sum  = i_cnt_low + ((c_class == 2'd1) ? OFFSET_3 : (c_class == 2'd2) ? OFFSET_5 : 11'd0);
        c_mask = (RATE_K[i_rate] >= 4'd11) ? 11'h7FF : ~(11'h7FF << RATE_K[i_rate]);
        o_fire = (i_rate != 5'd0) && ((c_sum & c_mask) == 11'd0)
                 && ((c_class != 2'd1) || (i_cnt_mod3 == MOD3_FIRES))
                 && ((c_class != 2'd2) || (i_cnt_mod5 == MOD5_FIRES));
    end : RATE_TEST

endmodule : snes_dsp_rate
`default_nettype wire
