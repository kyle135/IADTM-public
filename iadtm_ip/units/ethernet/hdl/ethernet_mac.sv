//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ethernet_mac.sv
// Module:      ethernet_mac
// Description: Behavioral Ethernet MAC (IEEE 802.3) - iverilog compatible.
//
//
//
// Standard Ethernet frame
// ┌──────────────────────────────┬───────────────┬────────────────────────────────────────────────┐
// │ Field                        │ Size          │Purpose                                         │
// ├──────────────────────────────┼───────────────┼────────────────────────────────────────────────┤
// │ Preamble                     │ 7 bytes       │ Used for receiver synchronization.             │
// │ Start Frame Delimiter (SFD)  │ 1 byte        │ Marks the start of the frame. Value is 0xD5.   │
// │ Destination MAC address      │ 6 bytes       │ Identifies the intended receiver.              │
// │ Source MAC address           │ 6 bytes       │ Identifies the sender.                         │
// │ EtherType/Length             │ 2 bytes       │ Identifies the payload protocol/payload length.│
// │ Optional VLAN tag            │ 4 bytes       │ Carries IEEE 802.1Q VLAN and priority          │
// │ Payload and padding          │ 46–1500 bytes │ Contains the higher-level data, IPv4/IPv6/ARP  │
// │ Frame Check Sequence (FCS)   │ 4 bytes       │ CRC-32 used to detect transmission errors.     │
// └──────────────────────────────┴───────────────┴────────────────────────────────────────────────┘
//---------------------------------------------------------------------------------------
`default_nettype none
module ethernet_mac
#(  //--------------------------------//-------------------------------------------------
    // Parameters                     // Descriptions
    //--------------------------------//-------------------------------------------------
    parameter integer GMII   = 1,     // Enable GMII interface
    parameter integer CRC_EN = 1      // Enable CRC calculation
)  (//--------------------------------//-------------------------------------------------
    // Global Signals                 // Descriptions
    //--------------------------------//-------------------------------------------------
    input  wire       clk,            // System clock
    input  wire       rst_n,          // Active-low system reset
    //--------------------------------//-------------------------------------------------
    // GMII Interface Signals         // Descriptions
    //--------------------------------//-------------------------------------------------
    output reg  [7:0] gmii_txd,       // MAC → PHY Transmit data byte.
    output reg        gmii_tx_en,     // MAC → PHY Transmit enable.
    output reg        gmii_tx_er,     // MAC → PHY Transmit error.
    input  wire [7:0] gmii_rxd,       // PHY → MAC Received data byte recovered from the Ethernet connection.
    input  wire       gmii_rx_dv,     // PHY → MAC Receive data valid.
    input  wire       gmii_rx_er,     // PHY → MAC Receive error.
    output reg        mdc,            // Management clock
    inout  wire       mdio,           // Management data.
    //--------------------------------//-------------------------------------------------
    // AXI-Stream                     // Descriptions
    //--------------------------------//-------------------------------------------------
    input  wire [7:0] axis_tx_tdata,  // AXI-Stream transmit data
    input  wire       axis_tx_tvalid, // AXI-Stream transmit valid
    output wire       axis_tx_tready, // AXI-Stream transmit ready
    input  wire       axis_tx_tlast,  // AXI-Stream transmit last
    output reg  [7:0] axis_rx_tdata,  // AXI-Stream receive data
    output reg        axis_rx_tvalid, // AXI-Stream receive valid
    input  wire       axis_rx_tready, // AXI-Stream receive ready
    output reg        axis_rx_tlast   // AXI-Stream receive last
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // Ethernet MAC Local Parameters
    localparam [7:0]  PREAMBLE    = 8'h55;       // Ethernet preamble byte
    localparam [7:0]  SFD         = 8'hD5;       // Start frame delimiter byte
    localparam integer IFG_BYTES  = 12;          // Inter-frame gap in bytes
    localparam [31:0] CRC32_POLY  = 32'hEDB88320;// CRC-32 polynomial used for Ethernet CRC calculation

    //-----------------------------------------------------------------------------------
    // Type Definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [2:0] {                  // Transmit state machine states
        TX_IDLE     = 3'd0,                     // Idle state
        TX_PREAMBLE = 3'd1,                     // Transmitting preamble
        TX_SFD      = 3'd2,                     // Transmitting start frame delimiter
        TX_PAYLOAD  = 3'd3,                     // Transmitting payload
        TX_FCS      = 3'd4,                     // Transmitting frame check sequence
        TX_IFG      = 3'd5                      // Inter-frame gap
    } tx_state_t;

    typedef enum logic [2:0] {                  // Receive state machine states
        RX_IDLE     = 3'd0,                     // Idle state
        RX_PREAMBLE = 3'd1,                     // Receiving preamble
        RX_PAYLOAD  = 3'd2,                     // Receiving payload
        RX_DROP     = 3'd3                      // Dropping frame due to error
    } rx_state_t;
    
    //-----------------------------------------------------------------------------------
    // Internal Signals
    //-----------------------------------------------------------------------------------
    // TX (Transmit) Internal Signals   //------------------------------------
    tx_state_t tx_state;                // Transmit state machine current state
    reg [2:0]  preamble_cnt;            // Preamble byte counter
    reg [4:0]  ifg_cnt;                 // Inter-frame gap counter
    reg [31:0] tx_crc;                  // Transmit CRC register
    reg [1:0]  fcs_byte_cnt;            // FCS byte counter
    reg [31:0] crc_tx_next;             // Next value of the transmit CRC
    // RX (Receive) Internal Signals    //------------------------------------
    rx_state_t rx_state;                // Receive state machine current state
    reg [31:0] rx_crc;                  // Receive CRC register
    reg        rx_last_pending;         // Indicates if the last byte of the frame is pending
    reg [31:0] crc_rx_next;             // Next value of the receive CRC
    // Loop Variables                   //--------------------------------
    integer    crc_i;                   // Loop variable for CRC calculation 
    // MDIO (Management Data Input/Output) Internal Signals   //--------------------------------
    reg [5:0] mdc_div;                  // MDC clock divider
    reg       mdio_oe;                  // MDIO output enable
    reg       mdio_out;                 // MDIO output data

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Transmit CRC Calculation
    always @* begin
        crc_tx_next = tx_crc ^ {24'h0, axis_tx_tdata};
        for (crc_i = 0; crc_i < 8; crc_i = crc_i + 1) begin
            if (crc_tx_next[0])
                crc_tx_next = (crc_tx_next >> 1) ^ CRC32_POLY;
            else
                crc_tx_next = crc_tx_next >> 1;
        end
    end

    // Receive CRC Calculation
    always @* begin
        crc_rx_next = rx_crc ^ {24'h0, gmii_rxd};
        for (crc_i = 0; crc_i < 8; crc_i = crc_i + 1) begin
            if (crc_rx_next[0])
                crc_rx_next = (crc_rx_next >> 1) ^ CRC32_POLY;
            else
                crc_rx_next = crc_rx_next >> 1;
        end
    end
    // AXI-Stream Transmit Ready Signal Assignment
    assign axis_tx_tready = (tx_state == TX_PAYLOAD);
    // MDIO Tri-state Assignment
    assign mdio = mdio_oe ? mdio_out : 1'bz;                  // Tri-state MDIO line based on output enable

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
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
                TX_IDLE: begin                                      // Idle state, waiting for payload to transmit
                    gmii_tx_en <= 1'b0;                             // Disable GMII transmit enable in idle state
                    gmii_tx_er <= 1'b0;                             // Disable GMII transmit error in idle state
                    if (axis_tx_tvalid) begin                       // If there is a valid payload byte, move to preamble transmission
                        tx_state     <= TX_PREAMBLE;                // Move to preamble transmission state
                        preamble_cnt <= 3'd0;                       // Reset preamble counter
                        tx_crc       <= 32'hFFFFFFFF;               // Reset transmit CRC
                    end                                             //
                end                                                 //
                TX_PREAMBLE: begin                                  // Transmitting preamble
                    gmii_tx_en   <= 1'b1;                           // Enable GMII transmit
                    gmii_txd     <= PREAMBLE;                       // Transmit preamble byte
                    preamble_cnt <= preamble_cnt + 1'b1;            // Increment preamble counter
                    if (preamble_cnt == 3'd6) tx_state <= TX_SFD;   // Move to SFD after transmitting 7 preamble bytes
                end                                                 //
                TX_SFD: begin                                       // Transmitting Start Frame Delimiter (SFD)
                    gmii_txd <= SFD;                                // Transmit SFD byte
                    tx_state <= TX_PAYLOAD;                         // Move to payload transmission after SFD
                end                                                 //
                TX_PAYLOAD: begin                                   // Transmitting payload data
                    if (axis_tx_tvalid) begin                       // Transmit payload byte if valid
                        gmii_txd <= axis_tx_tdata;                  // Transmit payload byte on GMII
                        if (CRC_EN)                                 // Update transmit CRC if enabled
                            tx_crc <= crc_tx_next;                  // Update the CRC with the next value
                        if (axis_tx_tlast) begin                    // Last byte of the payload, move to FCS or IFG
                            tx_state <= CRC_EN ? TX_FCS : TX_IFG;   // Move to FCS if CRC is enabled, otherwise move to IFG
                            fcs_byte_cnt <= 2'd0;                   // Reset FCS byte counter for FCS transmission
                        end                                         //
                    end else begin                                  // No valid payload byte, move to IFG
                        gmii_tx_en <= 1'b0;                         // Disable GMII transmit enable
                        tx_state   <= TX_IFG;                       // Move to Inter-Frame Gap (IFG) state
                    end                                             //
                end                                                 //
                TX_FCS: begin                                       // Transmitting Frame Check Sequence (FCS) 
                    case (fcs_byte_cnt)                             // Select which byte of the FCS to transmit
                        2'd0: gmii_txd <= ~tx_crc[7:0];             // Transmit least significant byte of FCS
                        2'd1: gmii_txd <= ~tx_crc[15:8];            // Transmit second byte of FCS
                        2'd2: gmii_txd <= ~tx_crc[23:16];           // Transmit third byte of FCS
                        2'd3: gmii_txd <= ~tx_crc[31:24];           // Transmit most significant byte of FCS
                    endcase                                         //
                    fcs_byte_cnt <= fcs_byte_cnt + 1'b1;            // Increment FCS byte counter
                    if (fcs_byte_cnt == 2'd3) begin                 // Last byte of FCS transmitted, move to IFG
                        gmii_tx_en <= 1'b0;                         // Disable GMII transmit enable after last FCS byte
                        tx_state   <= TX_IFG;                       // Move to Inter-Frame Gap (IFG) state after transmitting FCS
                        ifg_cnt    <= 5'd0;                         // Reset Inter-Frame Gap (IFG) counter
                    end                                             // 
                end                                                 //
                TX_IFG: begin                                       // Inter-Frame Gap (IFG) state
                    gmii_tx_en <= 1'b0;                             // Disable GMII transmit enable during IFG
                    ifg_cnt    <= ifg_cnt + 1'b1;                   // Increment Inter-Frame Gap (IFG) counter
                    if (ifg_cnt == IFG_BYTES[4:0] - 1)              // Last IFG byte transmitted, move to IDLE state
                        tx_state <= TX_IDLE;                        // Move to IDLE state after completing IFG
                end                                                 //
                default: tx_state <= TX_IDLE;                       // Default case, move to IDLE state
            endcase
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state        <= RX_IDLE;                     // Reset receive state to IDLE on reset
            axis_rx_tdata   <= 8'h00;                       // Reset AXI-Stream receive data on reset
            axis_rx_tvalid  <= 1'b0;                        // Reset AXI-Stream receive valid signal on reset
            axis_rx_tlast   <= 1'b0;                        // Reset AXI-Stream receive last signal on reset
            rx_crc          <= 32'hFFFFFFFF;                // Reset receive CRC on reset
            rx_last_pending <= 1'b0;                        // Reset receive last pending flag on reset
        end else begin                                      // Normal operation, handle receive states
            axis_rx_tvalid <= 1'b0;                         // Clear AXI-Stream receive valid signal at the beginning of each clock cycle
            axis_rx_tlast  <= 1'b0;                         // Clear AXI-Stream receive last signal at the beginning of each clock cycle
            case (rx_state)                                 // Handle different receive states
                RX_IDLE: begin                              // IDLE state, waiting for preamble
                    if (gmii_rx_dv &&                       // If receive data is valid
                        gmii_rxd == PREAMBLE) begin         // and we detect start of preamble
                        rx_state <= RX_PREAMBLE;            // Move to PREAMBLE state upon detecting preamble
                        rx_crc   <= 32'hFFFFFFFF;           // Initialize CRC for new frame      
                    end
                end                                         //
                RX_PREAMBLE: begin                          // PREAMBLE state, waiting for start of frame delimiter (SFD)
                    if (!gmii_rx_dv)                        // If receive data is not valid, return to IDLE state
                        rx_state <= RX_IDLE;                // Return to IDLE state if receive data is not valid
                    else if (gmii_rxd == SFD)               // If start of frame delimiter (SFD) is detected, move to PAYLOAD state
                        rx_state <= RX_PAYLOAD;             // Move to PAYLOAD state to start receiving frame data
                end                                         // End of PREAMBLE state handling
                RX_PAYLOAD: begin                           // PAYLOAD state, handling the reception of frame data
                    if (!gmii_rx_dv) begin                  // If receive data is not valid, handle end of frame
                        if (axis_rx_tready) begin           // If AXI-Stream receive interface is ready, update valid and last signals
                            axis_rx_tvalid <= 1'b0;         // Clear valid signal as no more data is available
                            axis_rx_tlast  <= 1'b1;         // Indicate last transfer of the frame
                        end
                        rx_state <= RX_IDLE;
                    end else if (gmii_rx_er) begin
                        rx_state <= RX_DROP;
                    end else begin
                        if (axis_rx_tready) begin
                            axis_rx_tdata  <= gmii_rxd;
                            axis_rx_tvalid <= 1'b1;
                            if (CRC_EN)
                                rx_crc <= crc_rx_next;
                        end
                    end
                end
                RX_DROP: begin
                    if (!gmii_rx_dv) rx_state <= RX_IDLE;
                end
                default: rx_state <= RX_IDLE;
            endcase
        end
    end



    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mdc      <= 1'b0;
            mdc_div  <= 6'd0;
            mdio_oe  <= 1'b0;
            mdio_out <= 1'b1;
        end else begin
            mdc_div <= mdc_div + 1'b1;
            if (&mdc_div) mdc <= ~mdc;
        end
    end

endmodule : ethernet_mac
`default_nettype wire
