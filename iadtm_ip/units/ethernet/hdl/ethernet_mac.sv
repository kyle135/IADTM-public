//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        ethernet_mac.sv
// Module:      ethernet_mac
// Description: Ethernet MAC (IEEE 802.3) datapath, GMII to AXI-Stream.
//
//              TX: an AXI-Stream frame goes out as 7 preamble bytes, the SFD, the
//              payload and, with CRC_EN, the 4-byte FCS, then at least IFG_BYTES idle
//              cycles. With CRC_EN and TX_PAD, a payload shorter than 60 bytes is padded
//              with zero bytes to 60 (the FCS covers the padding), so every frame is at
//              least 64 bytes. axis_tx_tready is high while the payload is sent. The
//              source must keep tvalid high until tlast: a gap (an underrun) aborts the
//              frame on the wire with one byte of gmii_tx_er (tx_en still high, so the
//              PHY sends an error symbol and the receiver drops the frame), then the MAC
//              takes and discards the rest of that frame up to tlast and waits IFG_BYTES.
//
//              RX: after the preamble and SFD, the bytes of a frame go through an
//              RX_FIFO_DEPTH-entry FIFO to an AXI-Stream master; tlast marks the last
//              byte and axis_rx_tuser, on that beat, marks a bad frame. With CRC_EN the
//              FCS is checked and stripped, and a frame shorter than 64 or longer than
//              1518 bytes (FCS included; 1522 with a VLAN tag, TPID 0x8100 or 0x88A8
//              at bytes 12-13) is bad; without it, frame bytes pass through
//              unchecked. A GMII receive error marks the frame bad, and so does a full
//              FIFO: GMII cannot pause, so under sustained backpressure a frame arrives
//              marked bad (cut short) or is dropped whole, never corrupted unmarked.
//
//              GMII clock enables: the TX side moves one GMII byte on each clock with
//              gmii_tx_ce high (axis_tx_tready is high only on those clocks), and the RX
//              side samples gmii_rxd, gmii_rx_dv and gmii_rx_er only when gmii_rx_ce is
//              high. Tie both high for GMII. A slower PHY (10BASE-T: a byte every 80
//              clocks at 100 MHz) pulses them once per byte; the RX side then needs a
//              strobe with gmii_rx_dv low to end a frame. The IFG is 12 TX strobes.
//
//              MDIO: an IEEE 802.3 Clause 22 management master. A pulse on mdio_start
//              while mdio_busy is low starts a write (mdio_write = 1: mdio_wdata to
//              register mdio_reg_addr of PHY mdio_phy_addr) or a read (the register into
//              mdio_rdata, valid when mdio_busy falls). The frame is 32 preamble ones,
//              ST 01, OP (01 write, 10 read), PHYAD, REGAD, TA and 16 data bits, MSB
//              first. MDC is clk / 128 and runs freely; mdio_o changes on MDC falling
//              edges and mdio_i is sampled (through a two-flop synchroniser) just before
//              MDC rises. The pad is tri-state at the top level:
//              mdio = mdio_oe ? mdio_o : 1'bz, mdio_i = mdio, with a pull-up; during a
//              read the MAC releases it from the first turnaround bit. A PHY that does
//              not answer reads as 0xFFFF.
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
    parameter integer RX_FIFO_DEPTH = 64, // RX FIFO entries (a power of 2, at least 4)
    parameter integer TX_PAD = 1      // With CRC_EN: pad short TX payloads to 60 bytes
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
    input  wire       gmii_tx_ce,     // TX byte strobe: the TX side moves on these clocks (tie high for GMII)
    input  wire       gmii_rx_ce,     // RX byte strobe: gmii_rxd/rx_dv/rx_er sampled on these clocks (tie high for GMII)
    output reg        mdc,            // Management clock (clk / 128)
    input  wire       mdio_i,         // Management data in (from the MDIO pad)
    output reg        mdio_o,         // Management data out (to the MDIO pad)
    output reg        mdio_oe,        // Management data output enable (drive the pad)
    //--------------------------------//-------------------------------------------------
    // MDIO Master Control            // Descriptions
    //--------------------------------//-------------------------------------------------
    input  wire       mdio_start,     // Start a management frame (ignored while busy)
    input  wire       mdio_write,     // 1 = write, 0 = read (sampled with mdio_start)
    input  wire [4:0] mdio_phy_addr,  // PHY address (sampled with mdio_start)
    input  wire [4:0] mdio_reg_addr,  // Register address (sampled with mdio_start)
    input  wire [15:0] mdio_wdata,    // Write data (sampled with mdio_start)
    output reg  [15:0] mdio_rdata,    // Read data, valid when mdio_busy falls
    output wire       mdio_busy,      // A management frame is pending or in progress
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
    localparam integer RX_MAX_TAG = 1522;        // Longest legal VLAN-tagged frame (CRC_EN)
    localparam integer TX_MIN_LEN = 60;          // Shortest TX payload with padding (64 with the FCS)
    localparam bit     PAD_ON     = (CRC_EN != 0) && (TX_PAD != 0);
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
        TX_IFG      = 3'd5,                     // Inter-frame gap
        TX_PADDING  = 3'd6,                     // Padding a short payload with zero bytes
        TX_DISCARD  = 3'd7                      // After an underrun: drop the frame's rest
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
    wire [7:0] tx_crc_byte;             // Byte the transmit CRC takes this cycle
    reg [5:0]  tx_len;                  // Payload and pad bytes sent, saturating at 63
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
    reg [7:0]  rx_tpid_hi;              // Frame byte 12 (first byte of a possible VLAN TPID)
    reg        rx_tag;                  // Bytes 12-13 are a VLAN TPID: 1522-byte limit
    wire [7:0] rx_emerge;               // Byte leaving rx_dly (or gmii_rxd, without the FCS)
    wire       rx_emerge_v;             // rx_emerge is valid this cycle
    wire       rx_bad;                  // Frame ending now is bad
    // RX FIFO: {tuser, tlast, tdata}   //------------------------------------
    reg [9:0]       rx_fifo [0:RX_FIFO_DEPTH-1];
    reg [RX_AW:0]   rx_wr_ptr;          // Write pointer, one wrap bit
    reg [RX_AW:0]   rx_rd_ptr;          // Read pointer, one wrap bit
    reg [RX_AW:0]   rx_rd_nxt;          // rx_rd_ptr + 1
    reg [9:0]       rx_head;            // Copy of the entry at rx_rd_ptr: drives the AXI-Stream
    reg             rx_head_v;          // The FIFO is not empty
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
    reg [5:0]  mdc_div;                 // MDC clock divider: MDC toggles when it is all ones
    wire       mdc_rise = (&mdc_div) && !mdc;   // MDC rises at the end of this cycle
    wire       mdc_fall = (&mdc_div) &&  mdc;   // MDC falls at the end of this cycle
    reg [1:0]  mdio_sync;               // mdio_i synchroniser
    reg        mdio_pend;               // Frame accepted, waiting for an MDC falling edge
    reg        mdio_act;                // Frame on the wire
    reg        mdio_rd;                 // The frame is a read
    reg [63:0] mdio_sh;                 // Frame bits, MSB first
    reg [5:0]  mdio_bit;                // Bit on the wire (0-63)

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Transmit CRC Calculation: the payload byte, or a zero pad byte
    assign tx_crc_byte = (tx_state == TX_PADDING) ? 8'h00 : axis_tx_tdata;
    always @* begin
        crc_tx_next = tx_crc ^ {24'h0, tx_crc_byte};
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
    // AXI-Stream Transmit Ready: payload bytes, and the rest of a frame after an underrun
    assign axis_tx_tready = gmii_tx_ce && ((tx_state == TX_PAYLOAD) || (tx_state == TX_DISCARD));
    // MDIO master busy
    assign mdio_busy = mdio_pend || mdio_act;

    // A received frame byte leaves the FCS delay line once FCS_LEN newer bytes are in it,
    // so the FCS is never forwarded
    assign rx_emerge   = (FCS_LEN == 0) ? gmii_rxd : rx_dly[0];
    assign rx_emerge_v = gmii_rx_ce && (rx_state == RX_PAYLOAD) && gmii_rx_dv &&
                         ((FCS_LEN == 0) || (rx_dly_n == 3'(FCS_LEN)));
    assign rx_bad      = rx_err ||
                         (CRC_EN != 0 && (rx_crc != CRC32_RESIDUE || rx_len < 11'(RX_MIN_LEN) ||
                                          rx_len > (rx_tag ? 11'(RX_MAX_TAG) : 11'(RX_MAX_LEN))));

    // RX AXI-Stream master: the FIFO head, from a register. Reading the FIFO straight onto the
    // port missed 10 ns at sky130's slow corner with 64 entries.
    assign axis_rx_tvalid = rx_head_v;
    assign {axis_rx_tuser, axis_rx_tlast, axis_rx_tdata} = rx_head;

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
            tx_len       <= 6'd0;
        end else if (gmii_tx_ce) begin
            case (tx_state)
                TX_IDLE: begin                                      // Idle state, waiting for payload to transmit
                    gmii_tx_en <= 1'b0;                             // Disable GMII transmit enable in idle state
                    gmii_tx_er <= 1'b0;                             // Disable GMII transmit error in idle state
                    if (axis_tx_tvalid) begin                       // If there is a valid payload byte, move to preamble transmission
                        tx_state     <= TX_PREAMBLE;                // Move to preamble transmission state
                        preamble_cnt <= 3'd0;                       // Reset preamble counter
                        tx_crc       <= 32'hFFFFFFFF;               // Reset transmit CRC
                        tx_len       <= 6'd0;                       // No payload bytes sent yet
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
                        if (tx_len != 6'h3F) tx_len <= tx_len + 1'b1;
                        if (axis_tx_tlast) begin                    // Last byte of the payload: pad, FCS or IFG
                            fcs_byte_cnt <= 2'd0;                   // Reset FCS byte counter for FCS transmission
                            ifg_cnt      <= 5'd0;                   // Reset the IFG counter for a frame without FCS
                            if (PAD_ON && tx_len < 6'(TX_MIN_LEN - 1))
                                tx_state <= TX_PADDING;             // Fewer than 60 bytes: pad first
                            else
                                tx_state <= CRC_EN ? TX_FCS : TX_IFG;
                        end                                         //
                    end else begin                                  // Underrun: tvalid fell before tlast
                        gmii_tx_er <= 1'b1;                         // One error byte with tx_en still high,
                        gmii_txd   <= 8'h00;                        // so the receiver drops the frame
                        tx_state   <= TX_DISCARD;                   // Then drop the frame's remaining bytes
                    end                                             //
                end                                                 //
                TX_PADDING: begin                                   // Zero bytes up to 60 (CRC_EN, TX_PAD)
                    gmii_txd <= 8'h00;                              //
                    tx_crc   <= crc_tx_next;                        // tx_crc_byte is 0 here
                    tx_len   <= tx_len + 1'b1;                      //
                    if (tx_len == 6'(TX_MIN_LEN - 1)) begin         // This is byte 60
                        tx_state     <= TX_FCS;                     //
                        fcs_byte_cnt <= 2'd0;                       //
                    end                                             //
                end                                                 //
                TX_DISCARD: begin                                   // Underrun: end the frame, then
                    gmii_tx_en <= 1'b0;                             // take and drop the source's bytes
                    gmii_tx_er <= 1'b0;                             // up to its tlast
                    if (axis_tx_tvalid && axis_tx_tlast) begin      //
                        tx_state <= TX_IFG;                         //
                        ifg_cnt  <= 5'd0;                           //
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
            rx_tpid_hi   <= 8'h00;
            rx_tag       <= 1'b0;
            rx_push      <= 1'b0;
            rx_push_last <= 1'b0;
            rx_push_user <= 1'b0;
            rx_push_data <= 8'h00;
            for (int i = 0; i < 4; i++) rx_dly[i] <= 8'h00;
        end else begin
            rx_push <= 1'b0;
            if (gmii_rx_ce) case (rx_state)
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
                        rx_tag    <= 1'b0;
                    end
                end
                RX_PAYLOAD: begin
                    if (gmii_rx_dv) begin                   // A frame byte
                        rx_crc <= crc_rx_next;
                        if (rx_len != 11'h7FF) rx_len <= rx_len + 1'b1;
                        if (gmii_rx_er) rx_err <= 1'b1;
                        // A VLAN tag (TPID 0x8100, or 0x88A8 for a service tag) after the
                        // two addresses raises the size limit to 1522 bytes
                        if (rx_len == 11'd12) rx_tpid_hi <= gmii_rxd;
                        if (rx_len == 11'd13) rx_tag <= ({rx_tpid_hi, gmii_rxd} == 16'h8100) ||
                                                        ({rx_tpid_hi, gmii_rxd} == 16'h88A8);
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
    // ahead: they count a push still in flight as written. rx_head is loaded on the edge
    // that moves rx_rd_ptr, from the next entry or, if that is the one being written, from
    // the push, so the port sees each byte as soon as if it read the FIFO.
    //-----------------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rx_push) rx_fifo[rx_wr_ptr[RX_AW-1:0]] <= {rx_push_user, rx_push_last, rx_push_data};
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_wr_ptr <= '0;
            rx_rd_ptr <= '0;
            rx_rd_nxt <= (RX_AW+1)'(1);
            rx_head   <= '0;
            rx_head_v <= 1'b0;
        end else begin
            if (rx_push) rx_wr_ptr <= rx_wr_ptr + 1'b1;
            if (rx_head_v && axis_rx_tready) begin          // The head leaves
                rx_rd_ptr <= rx_rd_nxt;
                rx_rd_nxt <= rx_rd_nxt + 1'b1;
                rx_head_v <= rx_push || (rx_wr_ptr != rx_rd_nxt);
                rx_head   <= (rx_wr_ptr == rx_rd_nxt) ? {rx_push_user, rx_push_last, rx_push_data}
                                                      : rx_fifo[rx_rd_nxt[RX_AW-1:0]];
            end else if (!rx_head_v && rx_push) begin       // First entry of an empty FIFO
                rx_head_v <= 1'b1;
                rx_head   <= {rx_push_user, rx_push_last, rx_push_data};
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // MDIO master (Clause 22). Bit k of a frame is driven from the MDC falling edge that
    // starts its slot; the PHY samples it on the next rising edge, 64 clocks later. A
    // read releases the pad from bit 46 (the first turnaround bit); the PHY drives the
    // second turnaround bit and the data after MDC rising edges, and the MAC samples
    // data bits 48-63 just before the rising edge in their slots.
    //-----------------------------------------------------------------------------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            mdc        <= 1'b0;
            mdc_div    <= 6'd0;
            mdio_oe    <= 1'b0;
            mdio_o     <= 1'b1;
            mdio_sync  <= 2'b11;
            mdio_pend  <= 1'b0;
            mdio_act   <= 1'b0;
            mdio_rd    <= 1'b0;
            mdio_sh    <= 64'h0;
            mdio_bit   <= 6'd0;
            mdio_rdata <= 16'h0;
        end else begin
            mdc_div   <= mdc_div + 1'b1;
            if (&mdc_div) mdc <= ~mdc;
            mdio_sync <= {mdio_sync[0], mdio_i};

            if (mdio_start && !mdio_pend && !mdio_act) begin    // Accept a frame
                mdio_pend <= 1'b1;
                mdio_rd   <= !mdio_write;
                mdio_sh   <= mdio_write ? {32'hFFFF_FFFF, 2'b01, 2'b01, mdio_phy_addr,
                                           mdio_reg_addr, 2'b10, mdio_wdata}
                                        : {32'hFFFF_FFFF, 2'b01, 2'b10, mdio_phy_addr,
                                           mdio_reg_addr, 18'h3_FFFF};
            end

            if (mdc_rise && mdio_act && mdio_rd && (mdio_bit >= 6'd48))
                mdio_rdata <= {mdio_rdata[14:0], mdio_sync[1]};  // Read data, MSB first

            if (mdc_fall) begin
                if (mdio_pend) begin                            // Bit 0 of the frame
                    mdio_pend <= 1'b0;
                    mdio_act  <= 1'b1;
                    mdio_bit  <= 6'd0;
                    mdio_o    <= mdio_sh[63];
                    mdio_oe   <= 1'b1;
                end else if (mdio_act) begin
                    if (mdio_bit == 6'd63) begin                // Frame done: release the pad
                        mdio_act <= 1'b0;
                        mdio_oe  <= 1'b0;
                        mdio_o   <= 1'b1;
                    end else begin                              // Next bit
                        mdio_bit <= mdio_bit + 1'b1;
                        mdio_sh  <= {mdio_sh[62:0], 1'b1};
                        mdio_o   <= mdio_sh[62];
                        mdio_oe  <= !(mdio_rd && (mdio_bit + 1'b1 >= 6'd46));
                    end
                end
            end
        end
    end

endmodule : ethernet_mac
`default_nettype wire
