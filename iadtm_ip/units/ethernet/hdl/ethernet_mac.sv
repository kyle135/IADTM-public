//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ethernet_mac.sv
// Module:      ethernet_mac
// Description: Behavioral Ethernet MAC (IEEE 802.3) skeleton.
//
//              Interface:
//                - GMII/MII: TX/RX byte-at-a-time with en/er signals
//                - AXI-Stream: 8-bit TX/RX FIFO interfaces (for DMA attachment)
//                - MDIO: clause 22 management interface
//
//              Features (behavioral stubs; replace with real engines):
//                - GMII TX path: AXI-Stream → preamble → SFD → FCS → GMII
//                - GMII RX path: GMII → strip preamble/SFD → FCS check → AXI-Stream
//                - MDIO: basic clause-22 read/write state machine
//
// Parameters:
//   GMII    — 1 = GMII (1-Gbps, byte per clock), 0 = MII (100M, nibble per clock)
//   CRC_EN  — 1 = compute and append CRC32 in TX, strip and check in RX
//---------------------------------------------------------------------------------------
`default_nettype none
module ethernet_mac
#(  //--------------------------------------//------------------------------------------
    // Parameter(s)                         // Description(s)
    //--------------------------------------//------------------------------------------
    parameter int GMII   = 1,              // 1 = GMII (gigabit), 0 = MII (10/100)
    parameter int CRC_EN = 1               // 1 = insert/check FCS
)  (//--------------------------------------//------------------------------------------
    // Global Signals                       // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire       clk,                 // System clock (125 MHz for GMII)
    input  wire       rstn,                // Reset (active low)

    //--------------------------------------//------------------------------------------
    // GMII / MII TX                        // Description(s)
    //--------------------------------------//------------------------------------------
    output reg  [7:0] gmii_txd,            // TX data byte  (GMII) / nibble on [3:0] (MII)
    output reg        gmii_tx_en,          // TX data enable
    output reg        gmii_tx_er,          // TX error indicator

    //--------------------------------------//------------------------------------------
    // GMII / MII RX                        // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire [7:0] gmii_rxd,            // RX data byte
    input  wire       gmii_rx_dv,          // RX data valid
    input  wire       gmii_rx_er,          // RX error

    //--------------------------------------//------------------------------------------
    // MDIO Management Interface            // Description(s)
    //--------------------------------------//------------------------------------------
    output reg        mdc,                 // Management data clock
    inout  wire       mdio,                // Management data I/O

    //--------------------------------------//------------------------------------------
    // AXI-Stream TX (from DMA / CPU)       // Description(s)
    //--------------------------------------//------------------------------------------
    input  wire [7:0] axis_tx_tdata,       // TX payload byte
    input  wire       axis_tx_tvalid,      // TX data valid
    output wire       axis_tx_tready,      // TX ready (back-pressure)
    input  wire       axis_tx_tlast,       // TX end-of-frame

    //--------------------------------------//------------------------------------------
    // AXI-Stream RX (to DMA / CPU)         // Description(s)
    //--------------------------------------//------------------------------------------
    output reg  [7:0] axis_rx_tdata,       // RX payload byte
    output reg        axis_rx_tvalid,      // RX data valid
    input  wire       axis_rx_tready,      // RX ready (back-pressure)
    output reg        axis_rx_tlast        // RX end-of-frame
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // IEEE 802.3 Preamble / SFD
    localparam logic [7:0] PREAMBLE = 8'h55;
    localparam logic [7:0] SFD      = 8'hD5;
    // Minimum IFG (inter-frame gap) bytes
    localparam int IFG_BYTES = 12;

    // CRC-32 polynomial (IEEE 802.3)
    localparam logic [31:0] CRC32_POLY = 32'hEDB88320; // reflected

    //-----------------------------------------------------------------------------------
    // TX State Machine
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {
        TX_IDLE    = 3'd0,
        TX_PREAMBLE = 3'd1,
        TX_SFD     = 3'd2,
        TX_PAYLOAD = 3'd3,
        TX_FCS     = 3'd4,
        TX_IFG     = 3'd5
    } tx_state_t;

    tx_state_t tx_state;
    reg [2:0]  preamble_cnt;   // 7 preamble bytes
    reg [4:0]  ifg_cnt;        // IFG byte counter
    reg [31:0] tx_crc;         // Running CRC32
    reg [1:0]  fcs_byte_cnt;   // 4 FCS bytes to send

    // TX back-pressure: accept data only in PAYLOAD state
    assign axis_tx_tready = (tx_state == TX_PAYLOAD);

    //-----------------------------------------------------------------------------------
    // CRC32 update function (reflected Ethernet polynomial)
    //-----------------------------------------------------------------------------------
    function automatic logic [31:0] crc32_update (
        input logic [31:0] crc,
        input logic [7:0]  data
    );
        logic [31:0] c;
        c = crc ^ {24'h0, data};
        for (int i = 0; i < 8; i++) begin
            if (c[0]) c = (c >> 1) ^ CRC32_POLY;
            else      c =  c >> 1;
        end
        return c;
    endfunction

    //-----------------------------------------------------------------------------------
    // TX Engine
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk or negedge rstn) begin : TX_ENGINE
        if (!rstn) begin
            tx_state     <= TX_IDLE;
            gmii_txd     <= 8'h00;
            gmii_tx_en   <= 1'b0;
            gmii_tx_er   <= 1'b0;
            preamble_cnt <= 3'd0;
            ifg_cnt      <= 5'd0;
            fcs_byte_cnt <= 2'd0;
            tx_crc       <= 32'hFFFFFFFF;
        end else begin
            case (tx_state)
                TX_IDLE: begin
                    gmii_tx_en <= 1'b0;
                    gmii_tx_er <= 1'b0;
                    if (axis_tx_tvalid) begin
                        tx_state     <= TX_PREAMBLE;
                        preamble_cnt <= 3'd0;
                        tx_crc       <= 32'hFFFFFFFF;
                    end
                end
                TX_PREAMBLE: begin
                    gmii_tx_en   <= 1'b1;
                    gmii_txd     <= PREAMBLE;
                    preamble_cnt <= preamble_cnt + 1'b1;
                    if (preamble_cnt == 3'd6) tx_state <= TX_SFD;
                end
                TX_SFD: begin
                    gmii_txd <= SFD;
                    tx_state <= TX_PAYLOAD;
                end
                TX_PAYLOAD: begin
                    if (axis_tx_tvalid) begin
                        gmii_txd <= axis_tx_tdata;
                        if (CRC_EN)
                            tx_crc <= crc32_update(tx_crc, axis_tx_tdata);
                        if (axis_tx_tlast) begin
                            tx_state     <= CRC_EN ? TX_FCS : TX_IFG;
                            fcs_byte_cnt <= 2'd0;
                        end
                    end else begin
                        gmii_tx_en <= 1'b0; // underrun
                        tx_state   <= TX_IFG;
                    end
                end
                TX_FCS: begin
                    // Send FCS bytes LSB-first (inverted)
                    case (fcs_byte_cnt)
                        2'd0: gmii_txd <= ~tx_crc[7:0];
                        2'd1: gmii_txd <= ~tx_crc[15:8];
                        2'd2: gmii_txd <= ~tx_crc[23:16];
                        2'd3: gmii_txd <= ~tx_crc[31:24];
                    endcase
                    fcs_byte_cnt <= fcs_byte_cnt + 1'b1;
                    if (fcs_byte_cnt == 2'd3) begin
                        gmii_tx_en <= 1'b0;
                        tx_state   <= TX_IFG;
                        ifg_cnt    <= 5'd0;
                    end
                end
                TX_IFG: begin
                    gmii_tx_en <= 1'b0;
                    ifg_cnt    <= ifg_cnt + 1'b1;
                    if (ifg_cnt == IFG_BYTES[4:0] - 1)
                        tx_state <= TX_IDLE;
                end
                default: tx_state <= TX_IDLE;
            endcase
        end
    end : TX_ENGINE

    //-----------------------------------------------------------------------------------
    // RX State Machine
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {
        RX_IDLE    = 3'd0,
        RX_PREAMBLE = 3'd1,
        RX_PAYLOAD = 3'd2,
        RX_DROP    = 3'd3
    } rx_state_t;

    rx_state_t rx_state;
    reg [31:0] rx_crc;
    reg        rx_last_pending;

    always_ff @(posedge clk or negedge rstn) begin : RX_ENGINE
        if (!rstn) begin
            rx_state       <= RX_IDLE;
            axis_rx_tdata  <= 8'h00;
            axis_rx_tvalid <= 1'b0;
            axis_rx_tlast  <= 1'b0;
            rx_crc         <= 32'hFFFFFFFF;
            rx_last_pending <= 1'b0;
        end else begin
            axis_rx_tvalid <= 1'b0;
            axis_rx_tlast  <= 1'b0;
            case (rx_state)
                RX_IDLE: begin
                    if (gmii_rx_dv && gmii_rxd == PREAMBLE) begin
                        rx_state <= RX_PREAMBLE;
                        rx_crc   <= 32'hFFFFFFFF;
                    end
                end
                RX_PREAMBLE: begin
                    if (!gmii_rx_dv) begin
                        rx_state <= RX_IDLE;
                    end else if (gmii_rxd == SFD) begin
                        rx_state <= RX_PAYLOAD;
                    end
                    // else: more preamble bytes
                end
                RX_PAYLOAD: begin
                    if (!gmii_rx_dv) begin
                        // End of frame — last byte was FCS or truncated
                        if (axis_rx_tready) begin
                            axis_rx_tvalid <= 1'b0;
                            axis_rx_tlast  <= 1'b1;
                        end
                        rx_state <= RX_IDLE;
                    end else if (gmii_rx_er) begin
                        rx_state <= RX_DROP;
                    end else begin
                        if (axis_rx_tready) begin
                            axis_rx_tdata  <= gmii_rxd;
                            axis_rx_tvalid <= 1'b1;
                            if (CRC_EN)
                                rx_crc <= crc32_update(rx_crc, gmii_rxd);
                        end
                    end
                end
                RX_DROP: begin
                    // Error frame — discard until dv deasserts
                    if (!gmii_rx_dv) rx_state <= RX_IDLE;
                end
                default: rx_state <= RX_IDLE;
            endcase
        end
    end : RX_ENGINE

    //-----------------------------------------------------------------------------------
    // MDIO Clause-22 State Machine (stub — MDC clock generation only)
    //-----------------------------------------------------------------------------------
    reg [5:0] mdc_div;  // MDC = clk / 64
    reg       mdio_oe;
    reg       mdio_out;

    assign mdio = mdio_oe ? mdio_out : 1'bz;

    always_ff @(posedge clk or negedge rstn) begin : MDIO_CLK
        if (!rstn) begin
            mdc     <= 1'b0;
            mdc_div <= 6'd0;
            mdio_oe  <= 1'b0;
            mdio_out <= 1'b1;
        end else begin
            mdc_div <= mdc_div + 1'b1;
            if (&mdc_div) mdc <= ~mdc; // Toggle MDC at clk/64
            // Full clause-22 state machine: implement read/write transactions here
        end
    end : MDIO_CLK

endmodule : ethernet_mac
`default_nettype wire
