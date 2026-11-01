//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ethernet_mac.sv
// Module:      ethernet_mac
// Description: Ethernet MAC (IEEE 802.3) datapath, GMII to AXI-Stream.
//
//              TX: an AXI-Stream frame (the source supplies at least 60 bytes for a
//              legal frame; the MAC does not pad) goes out as 7 preamble bytes, the
//              SFD, the payload and, with CRC_EN, the 4-byte FCS, then at least
//              IFG_BYTES idle cycles. axis_tx_tready is high only while the payload is
//              sent, and the source must keep tvalid high until tlast.
//
//              RX: after the preamble and SFD, the bytes of a frame go through an
//              RX_FIFO_DEPTH-entry FIFO to an AXI-Stream master; tlast marks the last
//              byte and axis_rx_tuser, on that beat, marks a bad frame. With CRC_EN the
//              FCS is checked and stripped, and a frame shorter than 64 or longer than
//              1518 bytes (FCS included) is bad; without it, frame bytes pass through
//              unchecked. A GMII receive error marks the frame bad, and so does a full
//              FIFO: GMII cannot pause, so under sustained backpressure a frame arrives
//              marked bad (cut short) or is dropped whole, never corrupted unmarked.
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
    parameter integer CRC_EN = 1,     // Enable the FCS: TX appends it, RX checks and strips it
    parameter integer RX_FIFO_DEPTH = 64 // RX FIFO entries (a power of 2, at least 4)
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
    output wire [7:0] axis_rx_tdata,  // AXI-Stream receive data
    output wire       axis_rx_tvalid, // AXI-Stream receive valid
    input  wire       axis_rx_tready, // AXI-Stream receive ready
    output wire       axis_rx_tlast,  // AXI-Stream receive last
    output wire       axis_rx_tuser   // AXI-Stream receive bad frame (valid with tlast)
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // Ethernet MAC Local Parameters
    localparam [7:0]  PREAMBLE    = 8'h55;       // Ethernet preamble byte
    localparam [7:0]  SFD         = 8'hD5;       // Start frame delimiter byte
    localparam integer IFG_BYTES  = 12;          // Inter-frame gap in bytes
    localparam [31:0] CRC32_POLY  = 32'hEDB88320;// CRC-32 polynomial used for Ethernet CRC calculation
    localparam [31:0] CRC32_RESIDUE = 32'hDEBB20E3; // CRC register after a frame and its correct FCS
    localparam integer FCS_LEN    = (CRC_EN != 0) ? 4 : 0; // RX bytes held back as a possible FCS
    localparam integer RX_MIN_LEN = 64;          // Shortest legal frame, FCS included (CRC_EN)
    localparam integer RX_MAX_LEN = 1518;        // Longest legal untagged frame, FCS included (CRC_EN)
    localparam integer RX_AW      = $clog2(RX_FIFO_DEPTH); // RX FIFO address width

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

    typedef enum logic [1:0] {                  // Receive state machine states
        RX_IDLE     = 2'd0,                     // Idle state
        RX_PREAMBLE = 2'd1,                     // Receiving preamble
        RX_PAYLOAD  = 2'd2                      // Receiving the frame (DA through FCS)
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
    reg [31:0] rx_crc;                  // Receive CRC register, over every frame byte
    reg [31:0] crc_rx_next;             // Next value of the receive CRC
    reg [7:0]  rx_dly [0:3];            // Last FCS_LEN bytes, held until more arrive
    reg [2:0]  rx_dly_n;                // Bytes in rx_dly
    reg [7:0]  rx_hold;                 // Newest frame byte past rx_dly: tlast if no other follows
    reg        rx_hold_v;               // rx_hold holds a byte
    reg        rx_err;                  // Frame bad so far: GMII receive error or FIFO full
    reg [10:0] rx_len;                  // Frame bytes after the SFD, saturating at 2047
    wire [7:0] rx_emerge;               // Byte leaving rx_dly (or gmii_rxd, without the FCS)
    wire       rx_emerge_v;             // rx_emerge is valid this cycle
    wire       rx_bad;                  // Frame ending now is bad
    // RX FIFO: {tuser, tlast, tdata}   //------------------------------------
    reg [9:0]       rx_fifo [0:RX_FIFO_DEPTH-1];
    reg [RX_AW:0]   rx_wr_ptr;          // Write pointer, one wrap bit
    reg [RX_AW:0]   rx_rd_ptr;          // Read pointer, one wrap bit
    wire [RX_AW:0]  rx_count = rx_wr_ptr - rx_rd_ptr;
    reg             rx_push;            // Write {rx_push_user, rx_push_last, rx_push_data}
    wire [RX_AW:0]  rx_used  = rx_count + (RX_AW+1)'(rx_push); // entries, push in flight included
    wire            rx_data_room = (rx_used < (RX_AW+1)'(RX_FIFO_DEPTH - 1)); // keeps a slot for tlast
    wire            rx_end_room  = (rx_used < (RX_AW+1)'(RX_FIFO_DEPTH));
    reg             rx_push_last, rx_push_user;
    reg [7:0]       rx_push_data;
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

    // A received frame byte leaves the FCS delay line once FCS_LEN newer bytes are in it,
    // so the FCS is never forwarded
    assign rx_emerge   = (FCS_LEN == 0) ? gmii_rxd : rx_dly[0];
    assign rx_emerge_v = (rx_state == RX_PAYLOAD) && gmii_rx_dv &&
                         ((FCS_LEN == 0) || (rx_dly_n == 3'(FCS_LEN)));
    assign rx_bad      = rx_err ||
                         (CRC_EN != 0 && (rx_crc != CRC32_RESIDUE ||
                                          rx_len < 11'(RX_MIN_LEN) || rx_len > 11'(RX_MAX_LEN)));

    // RX AXI-Stream master: the FIFO head
    assign axis_rx_tvalid = (rx_count != '0);
    assign {axis_rx_tuser, axis_rx_tlast, axis_rx_tdata} = rx_fifo[rx_rd_ptr[RX_AW-1:0]];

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
                            ifg_cnt      <= 5'd0;                   // Reset the IFG counter for a frame without FCS
                        end                                         //
                    end else begin                                  // No valid payload byte, move to IFG
                        gmii_tx_en <= 1'b0;                         // Disable GMII transmit enable
                        tx_state   <= TX_IFG;                       // Move to Inter-Frame Gap (IFG) state
                        ifg_cnt    <= 5'd0;                         // Reset Inter-Frame Gap (IFG) counter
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
                    if (fcs_byte_cnt == 2'd3) begin                 // Last FCS byte goes out with tx_en still high;
                        tx_state   <= TX_IFG;                       // TX_IFG drops tx_en on the next cycle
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

    //-----------------------------------------------------------------------------------
    // RX framing: preamble and SFD, FCS delay line, the held byte, and the push into the
    // FIFO. A byte is pushed once the next one shows it is not the last; when rx_dv
    // falls, the held byte is pushed with tlast and the frame's tuser. Data pushes stop
    // one entry short of full, so a frame that has a byte in the FIFO can always be
    // ended; a frame that never got one in is dropped whole.
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_state     <= RX_IDLE;
            rx_crc       <= 32'hFFFFFFFF;
            rx_dly_n     <= 3'd0;
            rx_hold      <= 8'h00;
            rx_hold_v    <= 1'b0;
            rx_err       <= 1'b0;
            rx_len       <= 11'd0;
            rx_push      <= 1'b0;
            rx_push_last <= 1'b0;
            rx_push_user <= 1'b0;
            rx_push_data <= 8'h00;
            for (int i = 0; i < 4; i++) rx_dly[i] <= 8'h00;
        end else begin
            rx_push <= 1'b0;
            case (rx_state)
                RX_IDLE: begin                              // Waiting for the preamble
                    if (gmii_rx_dv && gmii_rxd == PREAMBLE)
                        rx_state <= RX_PREAMBLE;
                end
                RX_PREAMBLE: begin                          // Waiting for the SFD
                    if (!gmii_rx_dv)
                        rx_state <= RX_IDLE;
                    else if (gmii_rxd == SFD) begin
                        rx_state  <= RX_PAYLOAD;
                        rx_crc    <= 32'hFFFFFFFF;
                        rx_dly_n  <= 3'd0;
                        rx_hold_v <= 1'b0;
                        rx_err    <= 1'b0;
                        rx_len    <= 11'd0;
                    end
                end
                RX_PAYLOAD: begin
                    if (gmii_rx_dv) begin                   // A frame byte
                        rx_crc <= crc_rx_next;
                        if (rx_len != 11'h7FF) rx_len <= rx_len + 1'b1;
                        if (gmii_rx_er) rx_err <= 1'b1;
                        if (FCS_LEN != 0) begin             // Shift it into the FCS delay line
                            if (rx_dly_n == 3'(FCS_LEN)) begin
                                for (int i = 0; i < 3; i++) rx_dly[i] <= rx_dly[i+1];
                                rx_dly[3] <= gmii_rxd;      // FCS_LEN is 4 here
                            end else begin
                                rx_dly[rx_dly_n[1:0]] <= gmii_rxd;
                                rx_dly_n <= rx_dly_n + 1'b1;
                            end
                        end
                        if (rx_emerge_v) begin              // A frame byte past the FCS
                            if (rx_hold_v) begin            // The held one is not the last
                                if (rx_data_room) begin
                                    rx_push      <= 1'b1;
                                    rx_push_last <= 1'b0;
                                    rx_push_user <= 1'b0;
                                    rx_push_data <= rx_hold;
                                end else
                                    rx_err <= 1'b1;         // FIFO full: byte lost, frame bad
                            end
                            rx_hold   <= rx_emerge;
                            rx_hold_v <= 1'b1;
                        end
                    end else begin                          // End of frame
                        if (rx_hold_v && rx_end_room) begin
                            rx_push      <= 1'b1;
                            rx_push_last <= 1'b1;
                            rx_push_user <= rx_bad;
                            rx_push_data <= rx_hold;
                        end
                        rx_hold_v <= 1'b0;
                        rx_state  <= RX_IDLE;
                    end
                end
                default: rx_state <= RX_IDLE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // RX FIFO. The push is registered, so rx_data_room and rx_end_room look one cycle
    // ahead: they count a push still in flight as written.
    //-----------------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rx_push) rx_fifo[rx_wr_ptr[RX_AW-1:0]] <= {rx_push_user, rx_push_last, rx_push_data};
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_wr_ptr <= '0;
            rx_rd_ptr <= '0;
        end else begin
            if (rx_push)                          rx_wr_ptr <= rx_wr_ptr + 1'b1;
            if (axis_rx_tvalid && axis_rx_tready) rx_rd_ptr <= rx_rd_ptr + 1'b1;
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
