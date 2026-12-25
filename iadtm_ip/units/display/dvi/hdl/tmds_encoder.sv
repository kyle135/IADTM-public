//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Author:      Kyle D. Gilsdorf
// File:        tmds_encoder.sv
// Module:      tmds_encoder
// Description: Single-channel TMDS encoder per DVI 1.0 section 3.3, including
//              running-disparity (DC-balance) tracking across pixels - the
//              piece the display/hdmi unit's tmds_encode function explicitly
//              omits ("No DC bias correction in this stub"). This is a
//              synchronous module (not a combinational function) because
//              disparity is stateful: the encoding of pixel N depends on the
//              accumulated 1s/0s imbalance left by pixels 0..N-1.
//
//              During DE (active video): 8b -> 10b minimum-transition XOR/XNOR
//              encode, then one of two polarity choices is selected to drive
//              the running disparity counter back toward zero.
//              During blanking (DE=0): one of four fixed control tokens,
//              selected by c1/c0, and the disparity counter resets to 0 (the
//              spec requires DC balance only within/across the active-video
//              region between control periods, which start fresh).
//
//              Latency is one clock. PIPELINE = 1 registers the word between
//              the two steps, with c0, c1 and de, for a faster clock and one
//              more clock of latency; the symbols are the same.
//---------------------------------------------------------------------------------------
`default_nettype none
module tmds_encoder
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter bit PIPELINE = 1'b0           // 1 = register between steps 1 and 2
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       clk,                  // Pixel clock
    input  wire       rst_n,                // Active-low synchronous reset
    //--------------------------------------//-------------------------------------------
    // Inputs                               // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire [7:0] data,                 // 8-bit channel data (valid when de=1)
    input  wire       c0,                   // Control bit 0 (valid when de=0)
    input  wire       c1,                   // Control bit 1 (valid when de=0)
    input  wire       de,                   // Data enable: 1 = active video, 0 = control period
    //--------------------------------------//-------------------------------------------
    // Outputs                              // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg  [9:0] tmds                  // Encoded 10-bit TMDS symbol, registered
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg signed [4:0] r_cnt;                 // Running disparity accumulator
    reg        [8:0] w_qm;                  // Step-1 XOR/XNOR-encoded 9-bit word (combinational)
    integer           i;                     // XOR/XNOR chain build index

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    // Step 1 (DVI 1.0 fig 3-5): choose XNOR-chain vs XOR-chain by whichever
    // minimizes transitions, decided from the popcount of 'data' and data[0].
    function automatic [8:0] step1_encode;
        input [7:0] d;
        reg   [8:0] qm;
        integer     ones;
        integer     j;
        begin
            ones = 0;
            for (j = 0; j < 8; j = j + 1)
                ones = ones + d[j];
            qm[0] = d[0];
            if ((ones > 4) || ((ones == 4) && (d[0] == 1'b0))) begin
                for (j = 1; j < 8; j = j + 1)
                    qm[j] = ~(qm[j-1] ^ d[j]);
                qm[8] = 1'b0;
            end
            else begin
                for (j = 1; j < 8; j = j + 1)
                    qm[j] = qm[j-1] ^ d[j];
                qm[8] = 1'b1;
            end
            step1_encode = qm;
        end
    endfunction

    // Step 2 (DVI 1.0 fig 3-5): pick final polarity/inversion to drive the
    // running disparity counter toward zero, given the current count.
    function automatic [9:0] step2_encode;
        input [8:0]        qm;
        input signed [4:0] cnt;
        reg   [9:0]         q;
        integer              ones_lo, zeros_lo;
        integer              j;
        begin
            ones_lo  = 0;
            for (j = 0; j < 8; j = j + 1)
                ones_lo = ones_lo + qm[j];
            zeros_lo = 8 - ones_lo;

            if ((cnt == 0) || (ones_lo == zeros_lo)) begin
                q[9] = ~qm[8];
                q[8] =  qm[8];
                q[7:0] = qm[8] ? qm[7:0] : ~qm[7:0];
            end
            else if ((cnt > 0 && ones_lo > zeros_lo) || (cnt < 0 && zeros_lo > ones_lo)) begin
                q[9] = 1'b1;
                q[8] = qm[8];
                q[7:0] = ~qm[7:0];
            end
            else begin
                q[9] = 1'b0;
                q[8] = qm[8];
                q[7:0] = qm[7:0];
            end
            step2_encode = q;
        end
    endfunction

    // Disparity update matching the polarity choice made in step2_encode
    // above (recomputed rather than threaded through as extra state, since
    // it's a pure function of qm/cnt already available here).
    function automatic signed [4:0] step2_disparity;
        input [8:0]        qm;
        input signed [4:0] cnt;
        reg   signed [4:0] next_cnt;
        integer              ones_lo, zeros_lo;
        integer              j;
        begin
            ones_lo  = 0;
            for (j = 0; j < 8; j = j + 1)
                ones_lo = ones_lo + qm[j];
            zeros_lo = 8 - ones_lo;

            if ((cnt == 0) || (ones_lo == zeros_lo)) begin
                if (qm[8] == 1'b0)
                    next_cnt = cnt + (zeros_lo - ones_lo);
                else
                    next_cnt = cnt + (ones_lo - zeros_lo);
            end
            else if ((cnt > 0 && ones_lo > zeros_lo) || (cnt < 0 && zeros_lo > ones_lo)) begin
                next_cnt = cnt + {4'b0, qm[8]} + {4'b0, qm[8]} + (zeros_lo - ones_lo);
            end
            else begin
                next_cnt = cnt - ({4'b0, ~qm[8]} + {4'b0, ~qm[8]}) + (ones_lo - zeros_lo);
            end
            step2_disparity = next_cnt;
        end
    endfunction

    // always_comb (not always @(*)) so w_qm is also evaluated at time 0; with always @(*) an
    // input held at its initial value (e.g. black, data = 8'h00) never triggers it in Icarus.
    always_comb w_qm = step1_encode(data);

    // What step 2 works on: step 1's result and the controls, or registers of them
    wire [8:0] w_qm_s;
    wire       w_c0_s, w_c1_s, w_de_s;

    generate
        if (PIPELINE) begin : g_pipeline
            reg [8:0] r_qm;
            reg       r_c0, r_c1, r_de;

            always_ff @(posedge clk) begin : STEP1_REG
                if (!rst_n) begin
                    r_qm <= 9'd0;
                    r_c0 <= 1'b0;
                    r_c1 <= 1'b0;
                    r_de <= 1'b0;           // Control token 00, as the output's reset value
                end
                else begin
                    r_qm <= w_qm;
                    r_c0 <= c0;
                    r_c1 <= c1;
                    r_de <= de;
                end
            end : STEP1_REG

            assign w_qm_s = r_qm;
            assign w_c0_s = r_c0;
            assign w_c1_s = r_c1;
            assign w_de_s = r_de;
        end : g_pipeline
        else begin : g_direct
            assign w_qm_s = w_qm;
            assign w_c0_s = c0;
            assign w_c1_s = c1;
            assign w_de_s = de;
        end : g_direct
    endgenerate

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            r_cnt <= 5'sd0;
            tmds  <= 10'b1101010100; // control token {c1,c0}=00, a safe reset value
        end
        else if (!w_de_s) begin
            r_cnt <= 5'sd0; // disparity resets at the start of each control period
            case ({w_c1_s, w_c0_s})
                2'b00: tmds <= 10'b1101010100;
                2'b01: tmds <= 10'b0010101011;
                2'b10: tmds <= 10'b0101010100;
                2'b11: tmds <= 10'b1010101011;
            endcase
        end
        else begin
            tmds  <= step2_encode(w_qm_s, r_cnt);
            r_cnt <= step2_disparity(w_qm_s, r_cnt);
        end
    end

endmodule : tmds_encoder
`default_nettype wire
