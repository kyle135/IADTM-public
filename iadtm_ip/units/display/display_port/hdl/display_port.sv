//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        display_port.sv
//  Module:      display_port
//  Description:
//      Behavioral DisplayPort link prototype: HPD synchronisation, AUX-channel DPCD
//      exchange and sink-driven link training (dp_aux_ctrl, dp_link_trainer), per-lane
//      8b/10b symbol generation and lane mapping. Symbols are produced by
//      dp_8b10b_encoder (standard Widmer-Franaszek 8b/10b with per-lane running
//      disparity). Scrambling, the exact TPS2/TPS3 sequences and the physical serialiser
//      are not implemented.
//
//      On a stable HPD the trainer reads the sink's DPCD capabilities, settles on a link
//      rate and lane count, and trains the link with TPS1 and TPS2 / TPS3, following the
//      sink's status and adjust requests. The main link sends idle (K28.5) until then,
//      TPS1 (D10.2) while the sink acquires clock recovery, K28.5 for the equalisation
//      pattern, then video. link_up, link_fail and the trained rate, lane count, swing
//      and pre-emphasis are on the link-status ports.
//---------------------------------------------------------------------------------------
`default_nettype none
module display_port
#(  //------------------------------------------//-----------------------------
    // Parameter                                // Descriptions
    //------------------------------------------//-----------------------------
    parameter int  CLK_KHZ       = 100_000,     // clk frequency in kHz (AUX timing, training waits)
    parameter int  NLANES        = 4,           // Number of main-link lanes (1, 2, or 4)
    parameter int  LINK_BW       = 2,           // Highest link rate: 1=RBR(1.62Gbps), 2=HBR(2.7Gbps), 3=HBR2(5.4Gbps)
    parameter int  PIXEL_CLK_KHZ = 148_500,     // Pixel clock in kHz (148.5 MHz = 1080p@60)
    parameter int  H_ACTIVE      = 1920,        // Horizontal active pixels
    parameter int  V_ACTIVE      = 1080         // Vertical active lines

)  (//------------------------------------------//-----------------------------
    // Global Signals                           // Descriptions
    //------------------------------------------//-----------------------------
    input  wire        clk,                     // System / link clock
    input  wire        rst_n,                    // Reset (active low)
    //------------------------------------------//-----------------------------
    // Pixel Interface                          // Descriptions
    //------------------------------------------//-----------------------------
    input  wire [23:0] pixel_data,              // RGB pixel data {R[7:0], G[7:0], B[7:0]}
    input  wire        hsync,                   // Horizontal sync
    input  wire        vsync,                   // Vertical sync
    input  wire        de,                      // Data enable (active video)
    //------------------------------------------//-----------------------------
    // DisplayPort Main Link (differential)     // Descriptions
    //------------------------------------------//-----------------------------
    output wire        link_lane_0_p,           // Link Lane 0 Positive
    output wire        link_lane_0_n,           // Link Lane 0 Negative
    output wire        link_lane_1_p,           // Link Lane 1 Positive
    output wire        link_lane_1_n,           // Link Lane 1 Negative
    output wire        link_lane_2_p,           // Link Lane 2 Positive
    output wire        link_lane_2_n,           // Link Lane 2 Negative
    output wire        link_lane_3_p,           // Link Lane 3 Positive
    output wire        link_lane_3_n,           // Link Lane 3 Negative
    //------------------------------------------//-----------------------------
    // AUX Channel (bidirectional)              // Descriptions
    //------------------------------------------//-----------------------------
    inout  wire        aux_ch_p,                // Auxiliary Channel Positive
    inout  wire        aux_ch_n,                // Auxiliary Channel Negative
    //------------------------------------------//-----------------------------
    // Sideband                                 // Descriptions
    //------------------------------------------//-----------------------------
    input  wire        hpd,                     // Hot Plug Detect
    output wire        cad,                     // Cable Adapter Detected
    output wire        cec,                     // Consumer Electronics Control
    //------------------------------------------//-----------------------------
    // Link Status                              // Descriptions
    //------------------------------------------//-----------------------------
    output wire        link_up,                 // Training done: the link carries video
    output wire        link_fail,               // Training failed (until HPD drops)
    output wire [2:0]  link_fail_code,          // 1 AUX, 2 sink capabilities, 3 clock recovery, 4 equalisation
    output wire [7:0]  link_rate,               // LINK_BW_SET code: 0x06 RBR, 0x0A HBR, 0x14 HBR2
    output wire [2:0]  link_lanes,              // Lane count in use
    output wire [7:0]  lane_swing,              // Voltage swing level, 2 bits per lane (lane 0 in [1:0])
    output wire [7:0]  lane_preemph             // Pre-emphasis level, 2 bits per lane
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // Characters sent on the main link (byte = {y[2:0], x[4:0]} for Kx.y / Dx.y)
    localparam logic [7:0] CH_K28_5 = 8'hBC;   // K28.5: comma; also the blanking-start (BS) symbol
    localparam logic [7:0] CH_K27_7 = 8'hFB;   // K27.7: blanking-end (BE) symbol
    localparam logic [7:0] CH_D10_2 = 8'h4A;   // D10.2: training pattern 1 (alternating 0101...)
    // K28.5 with running disparity RD- (abcdei fghj = 0011111010, sent a first), used at reset
    localparam logic [9:0] SYM_K28_5_RDN = 10'b0101111100;

    // Link states, from the trainer's pattern: idle (also while the DPCD is read), TPS1,
    // TPS2 / TPS3, then the video stream
    typedef enum logic [2:0] {
        S_IDLE          = 3'd0,
        S_CLOCK_RECOVERY = 3'd1,
        S_CHANNEL_EQ    = 3'd2,
        S_LINK_READY    = 3'd3,
        S_VIDEO_STREAM  = 3'd4
    } link_state_t;

    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    link_state_t link_state;
    logic [7:0]  hpd_sync;          // HPD synchroniser shift register
    logic        hpd_r;             // Registered HPD (stable)

    // AUX request / completion between the trainer and the AUX engine
    wire         w_aux_req_valid;
    wire         w_aux_req_ready;
    wire [3:0]   w_aux_req_cmd;
    wire [19:0]  w_aux_req_addr;
    wire [4:0]   w_aux_req_len;
    wire [127:0] w_aux_req_wdata;
    wire         w_aux_done;
    wire [2:0]   w_aux_status;
    wire [4:0]   w_aux_rlen;
    wire [127:0] w_aux_rdata;
    wire         w_aux_oe;          // AUX output-enable (1 = drive, 0 = tristate)
    wire         w_aux_tx;          // AUX transmit level

    wire [1:0]   w_pattern;         // Main-link pattern the trainer asks for
    wire         w_trained;

    // Per-lane 8b/10b encoder I/O and the registered 10-bit symbols (pre-serialiser)
    logic [7:0]  lane_data [0:3];   // Character to encode on each lane
    logic        lane_k    [0:3];   // 1 = control character
    logic [9:0]  enc_sym   [0:3];   // Encoder output symbols
    logic        enc_rd    [0:3];   // Encoder output running disparity
    logic [9:0]  lane_sym  [0:3];   // 10-bit encoded symbols for lanes 0-3 ({j..a}, a sent first)
    logic        lane_bit  [0:3];   // Current serialised bit (LSB of the symbol)
    logic        rd        [0:3];   // Running disparity per lane (0 = RD-, 1 = RD+)

    //-----------------------------------------------------------------------------------
    // HPD Synchroniser (2-stage)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) hpd_sync <= 8'h00;
        else       hpd_sync <= {hpd_sync[6:0], hpd};
    end
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) hpd_r <= 1'b0;
        else       hpd_r <= &hpd_sync; // assert only when all 8 stages agree
    end

    //-----------------------------------------------------------------------------------
    // AUX engine and link trainer
    //-----------------------------------------------------------------------------------
    dp_aux_ctrl
    #(  .CLK_KHZ     ( CLK_KHZ ))
    u_aux
    (   .clk         ( clk              ),
        .rst_n       ( rst_n            ),
        .i_req_valid ( w_aux_req_valid  ),
        .o_req_ready ( w_aux_req_ready  ),
        .i_req_cmd   ( w_aux_req_cmd    ),
        .i_req_addr  ( w_aux_req_addr   ),
        .i_req_len   ( w_aux_req_len    ),
        .i_req_wdata ( w_aux_req_wdata  ),
        .o_done      ( w_aux_done       ),
        .o_status    ( w_aux_status     ),
        .o_rlen      ( w_aux_rlen       ),
        .o_rdata     ( w_aux_rdata      ),
        .o_aux_oe    ( w_aux_oe         ),
        .o_aux_tx    ( w_aux_tx         ),
        .i_aux_p     ( aux_ch_p         ),
        .i_aux_n     ( aux_ch_n         ));

    dp_link_trainer
    #(  .CLK_KHZ     ( CLK_KHZ ),
        .NLANES      ( NLANES  ),
        .LINK_BW     ( LINK_BW ))
    u_trainer
    (   .clk         ( clk              ),
        .rst_n       ( rst_n            ),
        .i_hpd       ( hpd_r            ),
        .o_req_valid ( w_aux_req_valid  ),
        .i_req_ready ( w_aux_req_ready  ),
        .o_req_cmd   ( w_aux_req_cmd    ),
        .o_req_addr  ( w_aux_req_addr   ),
        .o_req_len   ( w_aux_req_len    ),
        .o_req_wdata ( w_aux_req_wdata  ),
        .i_done      ( w_aux_done       ),
        .i_status    ( w_aux_status     ),
        .i_rlen      ( w_aux_rlen       ),
        .i_rdata     ( w_aux_rdata      ),
        .o_pattern   ( w_pattern        ),
        .o_trained   ( w_trained        ),
        .o_fail      ( link_fail        ),
        .o_fail_code ( link_fail_code   ),
        .o_link_rate ( link_rate        ),
        .o_lanes     ( link_lanes       ),
        .o_swing     ( lane_swing       ),
        .o_preemph   ( lane_preemph     ));

    assign link_up = w_trained;

    //-----------------------------------------------------------------------------------
    // Link state: the main-link phase that follows the trainer's pattern
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : LINK_STATE
        if (!rst_n) begin
            link_state <= S_IDLE;
        end else if (!w_trained) begin
            link_state <= (w_pattern == 2'd1) ? S_CLOCK_RECOVERY :
                          (w_pattern != 2'd0) ? S_CHANNEL_EQ     : S_IDLE;
        end else begin
            link_state <= (link_state == S_LINK_READY || link_state == S_VIDEO_STREAM) ?
                          S_VIDEO_STREAM : S_LINK_READY;
        end
    end : LINK_STATE

    //-----------------------------------------------------------------------------------
    // Character selection per lane
    //   Idle / TPS2 (simplified): K28.5 on every lane
    //   TPS1:                     D10.2 on every lane
    //   Active video:             R -> lane 0, G -> lane 1, B -> lane 2, 0 -> lane 3
    //   Blanking:                 BS (K28.5), or BE (K27.7) while a sync is asserted
    //-----------------------------------------------------------------------------------
    always_comb begin : CHAR_SELECT
        for (int i = 0; i < 4; i++) begin
            lane_data[i] = CH_K28_5;
            lane_k[i]    = 1'b1;
        end
        case (link_state)
            S_CLOCK_RECOVERY: begin
                for (int i = 0; i < 4; i++) begin
                    lane_data[i] = CH_D10_2;
                    lane_k[i]    = 1'b0;
                end
            end
            S_VIDEO_STREAM: begin
                if (de) begin
                    lane_data[0] = pixel_data[23:16];
                    lane_data[1] = pixel_data[15:8];
                    lane_data[2] = pixel_data[7:0];
                    lane_data[3] = 8'h00;
                    for (int i = 0; i < 4; i++) lane_k[i] = 1'b0;
                end
                else begin
                    for (int i = 0; i < 4; i++)
                        lane_data[i] = (hsync || vsync) ? CH_K27_7 : CH_K28_5;
                end
            end
            default: ;
        endcase
    end : CHAR_SELECT

    //-----------------------------------------------------------------------------------
    // 8b/10b encoders (one per lane, running disparity carried in rd[])
    //-----------------------------------------------------------------------------------
    generate
        genvar g;
        for (g = 0; g < 4; g++) begin : LANE_ENC
            // o_k_err is not used: only legal control characters (K28.5, K27.7) are ever requested
            /* verilator lint_off PINCONNECTEMPTY */
            dp_8b10b_encoder u_enc
            (   .i_data  ( lane_data[g] ),
                .i_k     ( lane_k[g]    ),
                .i_rd    ( rd[g]        ),
                .o_sym   ( enc_sym[g]   ),
                .o_rd    ( enc_rd[g]    ),
                .o_k_err (              ));
            /* verilator lint_on PINCONNECTEMPTY */
        end : LANE_ENC
    endgenerate

    //-----------------------------------------------------------------------------------
    // Symbol register per lane. Reset leaves K28.5 (RD-) as the last symbol sent, so the
    // next symbol starts at RD+.
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin : SYMBOL_GEN
        if (!rst_n) begin
            for (int i = 0; i < 4; i++) begin
                lane_sym[i] <= SYM_K28_5_RDN;
                rd[i]       <= 1'b1;
            end
        end else begin
            for (int i = 0; i < 4; i++) begin
                lane_sym[i] <= enc_sym[i];
                rd[i]       <= enc_rd[i];
            end
        end
    end : SYMBOL_GEN

    //-----------------------------------------------------------------------------------
    // Behavioral Serialiser (drives LSB of current symbol)
    // In real implementation replace with OSERDESE2 / ALTLVDS_TX primitives.
    //-----------------------------------------------------------------------------------
    generate
        for (g = 0; g < 4; g++) begin : LANE_SERIAL
            assign lane_bit[g] = lane_sym[g][0];
        end
    endgenerate

    // Drive differential outputs: lane active only when NLANES covers that lane
    assign link_lane_0_p = lane_bit[0];
    assign link_lane_0_n = ~lane_bit[0];
    assign link_lane_1_p = (NLANES >= 2) ? lane_bit[1] : 1'bz;
    assign link_lane_1_n = (NLANES >= 2) ? ~lane_bit[1] : 1'bz;
    assign link_lane_2_p = (NLANES >= 4) ? lane_bit[2] : 1'bz;
    assign link_lane_2_n = (NLANES >= 4) ? ~lane_bit[2] : 1'bz;
    assign link_lane_3_p = (NLANES >= 4) ? lane_bit[3] : 1'bz;
    assign link_lane_3_n = (NLANES >= 4) ? ~lane_bit[3] : 1'bz;

    //-----------------------------------------------------------------------------------
    // AUX channel pair: driven by dp_aux_ctrl, released (p == n) otherwise
    //-----------------------------------------------------------------------------------
    assign aux_ch_p = w_aux_oe ?  w_aux_tx : 1'bz;
    assign aux_ch_n = w_aux_oe ? ~w_aux_tx : 1'bz;

    //-----------------------------------------------------------------------------------
    // Sideband
    //-----------------------------------------------------------------------------------
    assign cad = hpd_r;   // Cable Adapter Detected mirrors stable HPD
    assign cec = 1'b0;    // CEC: not implemented — drive low

endmodule : display_port
`default_nettype wire
