// Author: Kyle D. Gilsdorf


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
    // 8b/10b K-codes used in DP idle pattern and link training
    localparam logic [9:0] K28_5_POS = 10'b0101111100; // K28.5+ (comma)
    localparam logic [9:0] K28_5_NEG = 10'b1010000011; // K28.5- (comma)
    localparam logic [9:0] BS        = 10'b0011111010; // BS (blanking start)
    localparam logic [9:0] BE        = 10'b0011111000; // BE (blanking end)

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
    logic [9:0]  symbol;            // Temporary symbol for active-video encoding
    logic        rd_next;           // Temporary running-disparity update

    // Per-lane 10-bit encoded symbols (behavioral, pre-serialiser)
    logic [9:0]  lane_sym [0:3];    // 10-bit encoded symbols for lanes 0-3
    logic        lane_bit [0:3];    // Current serialised bit (LSB of running shift reg)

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
    // 8b/10b Encode Task (behavioral, simplified DP 1.1 / DVI subset)
    //   Returns a 10-bit encoded symbol and an updated running disparity.
    //-----------------------------------------------------------------------------------
    task automatic encode_8b10b (
        input  logic [7:0] d,
        input  logic       rd,
        output logic [9:0] sym,
        output logic       rd_out
    );
        logic [5:0] sx;   // 5b/6b intermediate
        logic [3:0] tx;   // 3b/4b intermediate
        integer ones;
        // Simplified: count ones and choose polarity so running disparity converges
        sx = {1'b0, d[4:0]};
        tx = {1'b0, d[7:5]};
        ones = $countones({sx, tx});
        if ((!rd && ones >= 5) || (rd && ones <= 5)) begin
            sym = {~d[7], ~d[6], ~d[5], ~d[4], ~d[3], ~d[2], ~d[1], ~d[0], 2'b01};
            rd_out = ~rd;
        end else begin
            sym = {d[7], d[6], d[5], d[4], d[3], d[2], d[1], d[0], 2'b10};
            rd_out = rd;
        end
    endtask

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
    // Symbol Generation per Lane (behavioral)
    //   During link training: send training pattern (comma characters)
    //   During active video: encode pixel data with 8b/10b
    //   During blanking:     send BS/BE + fill words
    //-----------------------------------------------------------------------------------
    logic rd [0:3]; // Running disparity per lane
    always_ff @(posedge clk or negedge rst_n) begin : SYMBOL_GEN
        if (!rst_n) begin
            for (int i = 0; i < 4; i++) begin
                lane_sym[i] <= K28_5_POS;
                rd[i]       <= 1'b0;
            end
        end else begin
            case (link_state)
                S_CLOCK_RECOVERY: begin
                    // TPS1: alternate K28.5 on all lanes
                    for (int i = 0; i < 4; i++)
                        lane_sym[i] <= rd[i] ? K28_5_NEG : K28_5_POS;
                end
                S_CHANNEL_EQ: begin
                    // TPS2: use same comma pattern (simplified)
                    for (int i = 0; i < 4; i++)
                        lane_sym[i] <= rd[i] ? K28_5_NEG : K28_5_POS;
                end
                S_VIDEO_STREAM: begin
                    if (de) begin
                        // Active video: encode RGB across lanes (simplified: R→L0, G→L1, B→L2, 0→L3)
                        encode_8b10b(pixel_data[23:16], rd[0], symbol, rd_next);
                        lane_sym[0] <= symbol;
                        rd[0] <= rd_next;

                        encode_8b10b(pixel_data[15:8],  rd[1], symbol, rd_next);
                        lane_sym[1] <= symbol;
                        rd[1] <= rd_next;

                        encode_8b10b(pixel_data[7:0],   rd[2], symbol, rd_next);
                        lane_sym[2] <= symbol;
                        rd[2] <= rd_next;

                        encode_8b10b(8'h00,              rd[3], symbol, rd_next);
                        lane_sym[3] <= symbol;
                        rd[3] <= rd_next;
                    end else begin
                        // Blanking: fill with BS/BE / idle
                        for (int i = 0; i < 4; i++)
                            lane_sym[i] <= (hsync || vsync) ? BE : BS;
                    end
                end
                default: begin
                    for (int i = 0; i < 4; i++)
                        lane_sym[i] <= K28_5_POS;
                end
            endcase
        end
    end : SYMBOL_GEN

    //-----------------------------------------------------------------------------------
    // Behavioral Serialiser (drives LSB of current symbol)
    // In real implementation replace with OSERDESE2 / ALTLVDS_TX primitives.
    //-----------------------------------------------------------------------------------
    generate
        genvar g;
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
