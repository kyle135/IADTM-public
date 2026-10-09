//---------------------------------------------------------------------------------------
//  Copyright (c) 2025 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        display_port.sv
//  Module:      display_port
//  Description:
//      Behavioral DisplayPort link prototype: HPD synchronisation, a simplified
//      link-training sequence, per-lane 8b/10b symbol generation, lane mapping and an
//      AUX-channel idle stub. Symbols are produced by dp_8b10b_encoder (standard
//      Widmer-Franaszek 8b/10b with per-lane running disparity). Scrambling, the exact
//      TPS2/TPS3 sequences, AUX transactions and the physical serialiser are not
//      implemented.
//---------------------------------------------------------------------------------------
`default_nettype none
module display_port
#(  //------------------------------------------//-----------------------------
    // Parameter                                // Descriptions
    //------------------------------------------//-----------------------------
    parameter int  NLANES        = 4,           // Number of main-link lanes (1, 2, or 4)
    parameter int  LINK_BW       = 2,           // Link BW: 1=RBR(1.62Gbps), 2=HBR(2.7Gbps), 3=HBR2(5.4Gbps)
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
    output wire        cec                      // Consumer Electronics Control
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

    // Link training states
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
    logic [19:0] train_timer;       // Link-training timeout counter
    logic        aux_oe;            // AUX output-enable (1 = drive, 0 = tristate)
    logic        aux_tx;            // AUX transmit data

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
    // Link Training State Machine
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            link_state  <= S_IDLE;
            train_timer <= '0;
        end else begin
            train_timer <= train_timer + 1'b1;
            case (link_state)
                S_IDLE: begin
                    if (hpd_r) begin
                        link_state  <= S_CLOCK_RECOVERY;
                        train_timer <= '0;
                    end
                end
                S_CLOCK_RECOVERY: begin
                    // Send TP1 (TPS1) for 500 us equivalent
                    if (&train_timer) link_state <= S_CHANNEL_EQ;
                end
                S_CHANNEL_EQ: begin
                    // Send TP2 (TPS2) for 500 us equivalent
                    if (&train_timer) link_state <= S_LINK_READY;
                end
                S_LINK_READY: begin
                    link_state <= S_VIDEO_STREAM;
                end
                S_VIDEO_STREAM: begin
                    if (!hpd_r) link_state <= S_IDLE; // HPD pulled low → disconnect
                end
                default: link_state <= S_IDLE;
            endcase
        end
    end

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
    // AUX Channel (Manchester-II encoded, behavioral tristate stub)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            aux_oe <= 1'b0;
            aux_tx <= 1'b1;
        end else begin
            // In S_CLOCK_RECOVERY / S_CHANNEL_EQ drive AUX with DPCD handshake (stub: idle=1)
            aux_oe <= (link_state == S_CLOCK_RECOVERY || link_state == S_CHANNEL_EQ);
            aux_tx <= 1'b1; // stub: always drive AUX-idle (stop bit)
        end
    end
    assign aux_ch_p = aux_oe ? aux_tx  : 1'bz;
    assign aux_ch_n = aux_oe ? ~aux_tx : 1'bz;

    //-----------------------------------------------------------------------------------
    // Sideband
    //-----------------------------------------------------------------------------------
    assign cad = hpd_r;   // Cable Adapter Detected mirrors stable HPD
    assign cec = 1'b0;    // CEC: not implemented — drive low

endmodule : display_port
`default_nettype wire
