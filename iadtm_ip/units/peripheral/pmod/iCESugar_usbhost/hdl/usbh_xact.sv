//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        usbh_xact.sv
//  Module:      usbh_xact
//  Description:
//      USB 1.1 host transaction engine on top of usbh_phy. One i_start runs one
//      transaction and ends with o_done and o_result:
//
//        SOF    Full speed: SOF token with i_frame. Low speed: the keep-alive EOP.
//        SETUP  SETUP token, DATA0 with i_out_len bytes (8 for a request), handshake.
//        OUT    OUT token, DATA0/DATA1 (i_data1) with i_out_len bytes (0-8), handshake.
//        IN     IN token, then the device's DATA0/DATA1 (payload up to 64 bytes),
//               NAK or STALL. Good data (PID check, CRC16 residual) is answered with
//               ACK and kept in a buffer read through i_in_idx / o_in_byte.
//
//      Tokens carry CRC5 and data packets CRC16, both computed LSB first as the USB
//      specification sends them (CRC5 polynomial x^5+x^2+1, CRC16 x^16+x^15+x^2+1,
//      both preset to all ones and sent inverted). A received data packet is good when
//      the CRC16 run over payload and CRC ends at the residual 16'hB001.
//
//      The host waits four bit times between its own packets and before its ACK, and
//      gives a device 24 bit times from the end of the host's packet to start answering.
//
//  Date:        2026-12-08
//---------------------------------------------------------------------------------------
`default_nettype none
module usbh_xact
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 48 MHz
    input  wire           i_rst_n,              // Active-low synchronous reset
    input  wire           i_ls,                 // 1 = low speed, 0 = full speed
    //------------------------------------------//---------------------------------------
    // Request                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_start,              // Start a transaction
    input  wire  [1:0]    i_kind,               // 0 SETUP, 1 OUT, 2 IN, 3 SOF
    input  wire  [6:0]    i_addr,               // Device address
    input  wire  [3:0]    i_endp,               // Endpoint
    input  wire  [10:0]   i_frame,              // Frame number (SOF)
    input  wire           i_data1,              // OUT: send DATA1 (SETUP is always DATA0)
    input  wire  [3:0]    i_out_len,            // SETUP/OUT payload bytes (0-8)
    input  wire  [63:0]   i_out_data,           // Payload, byte 0 in [7:0]
    //------------------------------------------//---------------------------------------
    // Result                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           o_busy,               // Transaction in progress
    output logic          o_done,               // Pulse: o_result is valid
    output logic [2:0]    o_result,             // See RES_* below
    output logic [6:0]    o_in_len,             // IN: payload bytes received
    input  wire  [5:0]    i_in_idx,             // IN payload byte to read
    output wire  [7:0]    o_in_byte,            // IN payload byte at i_in_idx
    //------------------------------------------//---------------------------------------
    // PHY                                      // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_tx_start,           // Start a packet or bare EOP
    output logic          o_tx_mode,            // 1 = bare EOP
    output logic [3:0]    o_tx_len,             // Packet bytes, PID included
    input  wire  [3:0]    i_tx_idx,             // Byte the PHY wants
    output wire  [7:0]    o_tx_byte,            // Byte at i_tx_idx
    input  wire           i_tx_done,            // Packet sent, line released
    input  wire           i_rx_active,          // Device packet in progress
    input  wire  [7:0]    i_rx_byte,            // Received byte
    input  wire           i_rx_valid,           // Received byte strobe
    input  wire           i_rx_eop,             // Received packet ended
    input  wire           i_rx_err              // Received packet was malformed
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Request kinds
    localparam logic [1:0] K_SETUP   = 2'd0;
    localparam logic [1:0] K_OUT     = 2'd1;
    localparam logic [1:0] K_IN      = 2'd2;
    localparam logic [1:0] K_SOF     = 2'd3;
    // Results
    localparam logic [2:0] RES_ACK   = 3'd0;    // Handshake ACK (or SOF sent)
    localparam logic [2:0] RES_NAK   = 3'd1;    // Handshake NAK
    localparam logic [2:0] RES_STALL = 3'd2;    // Handshake STALL
    localparam logic [2:0] RES_DATA0 = 3'd3;    // IN: good DATA0, ACK sent
    localparam logic [2:0] RES_DATA1 = 3'd4;    // IN: good DATA1, ACK sent
    localparam logic [2:0] RES_TOUT  = 3'd5;    // No answer in time
    localparam logic [2:0] RES_ERR   = 3'd6;    // Bad packet, PID or CRC
    // PIDs (low nibble; the byte sent is {~pid, pid})
    localparam logic [3:0] PID_OUT   = 4'b0001;
    localparam logic [3:0] PID_IN    = 4'b1001;
    localparam logic [3:0] PID_SOF   = 4'b0101;
    localparam logic [3:0] PID_SETUP = 4'b1101;
    localparam logic [3:0] PID_DATA0 = 4'b0011;
    localparam logic [3:0] PID_DATA1 = 4'b1011;
    localparam logic [3:0] PID_ACK   = 4'b0010;
    localparam logic [3:0] PID_NAK   = 4'b1010;
    localparam logic [3:0] PID_STALL = 4'b1110;
    // Sequencer states
    localparam logic [3:0] X_IDLE    = 4'd0;
    localparam logic [3:0] X_TOKEN   = 4'd1;    // Token going out
    localparam logic [3:0] X_GAP     = 4'd2;    // Gap before the data packet
    localparam logic [3:0] X_DATA    = 4'd3;    // Data packet going out
    localparam logic [3:0] X_WAITHS  = 4'd4;    // Waiting for the handshake
    localparam logic [3:0] X_WAITIN  = 4'd5;    // Waiting for IN data
    localparam logic [3:0] X_ACKGAP  = 4'd6;    // Gap before our ACK
    localparam logic [3:0] X_ACK     = 4'd7;    // ACK going out
    localparam logic [3:0] X_EOP     = 4'd8;    // Keep-alive EOP going out
    localparam int         RXB_N     = 66;      // 64 payload bytes and the CRC

    //-----------------------------------------------------------------------------------
    // CRC helpers (LSB first)
    //-----------------------------------------------------------------------------------
    function automatic logic [4:0] f_crc5(input logic [10:0] bits);
        logic [4:0] c;
        c = 5'h1F;
        for (int i = 0; i < 11; i++) begin
            if (c[0] ^ bits[i]) c = {1'b0, c[4:1]} ^ 5'h14;
            else                c = {1'b0, c[4:1]};
        end
        return c ^ 5'h1F;
    endfunction

    function automatic logic [15:0] f_crc16_byte(input logic [15:0] crc, input logic [7:0] d);
        logic [15:0] c;
        c = crc ^ {8'h00, d};
        for (int i = 0; i < 8; i++) begin
            if (c[0]) c = {1'b0, c[15:1]} ^ 16'hA001;
            else      c = {1'b0, c[15:1]};
        end
        return c;
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_state;              // Sequencer state
    logic [1:0]           r_kind;               // Latched request kind
    logic [7:0]           r_txb [0:10];         // Packet being sent
    logic [7:0]           r_rxb [0:RXB_N-1];    // IN payload and CRC
    logic [6:0]           r_rxn;                // Bytes in r_rxb
    logic                 r_rxpid_seen;         // First byte (PID) of the answer seen
    logic [7:0]           r_rxpid;              // PID byte of the answer
    logic                 r_rxovf;              // Answer longer than r_rxb
    logic [15:0]          r_crc;                // Running CRC16 of the answer
    logic [13:0]          r_timer;              // Gap, timeout and watchdog counter
    logic                 r_data1;              // Latched i_data1
    logic [3:0]           r_out_len;            // Latched i_out_len
    logic [63:0]          r_out_data;           // Latched i_out_data
    logic                 r_seen;               // Device started answering
    logic [10:0]          c_tok_bits;           // Token's 11 bits
    logic [4:0]           c_crc5;               // Token CRC5
    logic [15:0]          c_dcrc;               // Data packet CRC16 (before inversion)
    logic [13:0]          c_bit4;               // Four bit times in clocks
    logic [13:0]          c_bit24;              // 24 bit times in clocks
    logic                 c_pid_ok;             // Answer's PID check nibble matches

    assign c_tok_bits = (i_kind == K_SOF) ? i_frame : {i_endp, i_addr};
    assign c_crc5     = f_crc5(c_tok_bits);
    assign c_bit4     = i_ls ? 14'd128 : 14'd16;
    assign c_bit24    = i_ls ? 14'd768 : 14'd96;
    assign c_pid_ok   = (r_rxpid[7:4] == ~r_rxpid[3:0]);

    always_comb begin : DATA_CRC
        c_dcrc = 16'hFFFF;
        for (int k = 0; k < 8; k++) begin
            if (k < int'(r_out_len)) c_dcrc = f_crc16_byte(c_dcrc, r_out_data[8*k +: 8]);
        end
    end : DATA_CRC

    assign o_busy    = (r_state != X_IDLE);
    assign o_tx_byte = r_txb[i_tx_idx];
    assign o_in_byte = r_rxb[i_in_idx];

    //-----------------------------------------------------------------------------------
    // Receive capture: every byte of the device's answer
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : RX_CAPTURE
        if (!i_rst_n || o_tx_start) begin
            r_rxn        <= 7'd0;
            r_rxpid_seen <= 1'b0;
            r_rxpid      <= 8'h00;
            r_rxovf      <= 1'b0;
            r_crc        <= 16'hFFFF;
        end
        else if (i_rx_valid) begin
            if (!r_rxpid_seen) begin
                r_rxpid      <= i_rx_byte;
                r_rxpid_seen <= 1'b1;
            end
            else if (r_rxn < 7'(RXB_N)) begin
                r_rxb[r_rxn] <= i_rx_byte;
                r_rxn        <= r_rxn + 7'd1;
                r_crc        <= f_crc16_byte(r_crc, i_rx_byte);
            end
            else begin
                r_rxovf      <= 1'b1;
            end
        end
    end : RX_CAPTURE

    //-----------------------------------------------------------------------------------
    // Sequencer
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SEQUENCER
        if (!i_rst_n) begin
            r_state    <= X_IDLE;
            r_kind     <= K_SOF;
            r_timer    <= 14'd0;
            r_seen     <= 1'b0;
            r_data1    <= 1'b0;
            r_out_len  <= 4'd0;
            r_out_data <= 64'd0;
            o_done     <= 1'b0;
            o_result   <= RES_ACK;
            o_in_len   <= 7'd0;
            o_tx_start <= 1'b0;
            o_tx_mode  <= 1'b0;
            o_tx_len   <= 4'd1;
            for (int k = 0; k < 11; k++) r_txb[k] <= 8'h00;
        end
        else begin
            o_done     <= 1'b0;
            o_tx_start <= 1'b0;
            case (r_state)
                X_IDLE: begin
                    if (i_start) begin
                        r_kind     <= i_kind;
                        r_data1    <= i_data1;
                        r_out_len  <= (i_out_len > 4'd8) ? 4'd8 : i_out_len;
                        r_out_data <= i_out_data;
                        if (i_kind == K_SOF && i_ls) begin          // Keep-alive
                            o_tx_mode  <= 1'b1;
                            o_tx_start <= 1'b1;
                            r_state    <= X_EOP;
                        end
                        else begin
                            case (i_kind)
                                K_SETUP: r_txb[0] <= {~PID_SETUP, PID_SETUP};
                                K_OUT:   r_txb[0] <= {~PID_OUT,   PID_OUT};
                                K_IN:    r_txb[0] <= {~PID_IN,    PID_IN};
                                default: r_txb[0] <= {~PID_SOF,   PID_SOF};
                            endcase
                            r_txb[1]   <= c_tok_bits[7:0];
                            r_txb[2]   <= {c_crc5, c_tok_bits[10:8]};
                            o_tx_mode  <= 1'b0;
                            o_tx_len   <= 4'd3;
                            o_tx_start <= 1'b1;
                            r_state    <= X_TOKEN;
                        end
                    end
                end
                X_EOP: begin
                    if (i_tx_done) begin
                        o_tx_mode <= 1'b0;
                        o_result  <= RES_ACK;
                        o_done    <= 1'b1;
                        r_state   <= X_IDLE;
                    end
                end
                X_TOKEN: begin
                    if (i_tx_done) begin
                        r_timer <= 14'd0;
                        r_seen  <= 1'b0;
                        case (r_kind)
                            K_SOF: begin
                                o_result <= RES_ACK;
                                o_done   <= 1'b1;
                                r_state  <= X_IDLE;
                            end
                            K_IN:    r_state <= X_WAITIN;
                            default: begin
                                // Data packet: PID, payload, inverted CRC16 (low byte first).
                                r_txb[0] <= (r_kind == K_OUT && r_data1) ?
                                            {~PID_DATA1, PID_DATA1} : {~PID_DATA0, PID_DATA0};
                                for (int k = 0; k < 10; k++) begin
                                    if (k < int'(r_out_len))
                                        r_txb[k+1] <= r_out_data[8*(k % 8) +: 8];
                                    else if (k == int'(r_out_len))
                                        r_txb[k+1] <= ~c_dcrc[7:0];
                                    else if (k == int'(r_out_len) + 1)
                                        r_txb[k+1] <= ~c_dcrc[15:8];
                                end
                                o_tx_len <= r_out_len + 4'd3;
                                r_state  <= X_GAP;
                            end
                        endcase
                    end
                end
                X_GAP: begin
                    if (r_timer >= c_bit4) begin
                        o_tx_start <= 1'b1;
                        r_state    <= X_DATA;
                    end
                    else begin
                        r_timer <= r_timer + 14'd1;
                    end
                end
                X_DATA: begin
                    if (i_tx_done) begin
                        r_timer <= 14'd0;
                        r_seen  <= 1'b0;
                        r_state <= X_WAITHS;
                    end
                end
                X_WAITHS, X_WAITIN: begin
                    if (i_rx_active) r_seen <= 1'b1;
                    if (!r_seen && !i_rx_active) r_timer <= r_timer + 14'd1;
                    if (i_rx_eop) begin
                        if (i_rx_err || !r_rxpid_seen || !c_pid_ok || r_rxovf) begin
                            o_result <= RES_ERR;
                            o_done   <= 1'b1;
                            r_state  <= X_IDLE;
                        end
                        else if (r_rxpid[3:0] == PID_NAK && r_rxn == 7'd0) begin
                            o_result <= RES_NAK;
                            o_done   <= 1'b1;
                            r_state  <= X_IDLE;
                        end
                        else if (r_rxpid[3:0] == PID_STALL && r_rxn == 7'd0) begin
                            o_result <= RES_STALL;
                            o_done   <= 1'b1;
                            r_state  <= X_IDLE;
                        end
                        else if (r_state == X_WAITHS && r_rxpid[3:0] == PID_ACK &&
                                 r_rxn == 7'd0) begin
                            o_result <= RES_ACK;
                            o_done   <= 1'b1;
                            r_state  <= X_IDLE;
                        end
                        else if (r_state == X_WAITIN &&
                                 (r_rxpid[3:0] == PID_DATA0 || r_rxpid[3:0] == PID_DATA1) &&
                                 r_rxn >= 7'd2 && r_crc == 16'hB001) begin
                            o_result <= (r_rxpid[3:0] == PID_DATA1) ? RES_DATA1 : RES_DATA0;
                            o_in_len <= r_rxn - 7'd2;
                            r_timer  <= 14'd0;
                            r_state  <= X_ACKGAP;
                        end
                        else begin
                            o_result <= RES_ERR;
                            o_done   <= 1'b1;
                            r_state  <= X_IDLE;
                        end
                    end
                    else if ((!r_seen && !i_rx_active && r_timer >= c_bit24) ||
                             (r_timer == 14'h3FFF)) begin       // No answer, or one that never ends
                        o_result <= RES_TOUT;
                        o_done   <= 1'b1;
                        r_state  <= X_IDLE;
                    end
                end
                X_ACKGAP: begin
                    if (r_timer >= c_bit4) begin
                        r_txb[0]   <= {~PID_ACK, PID_ACK};
                        o_tx_len   <= 4'd1;
                        o_tx_start <= 1'b1;
                        r_state    <= X_ACK;
                    end
                    else begin
                        r_timer <= r_timer + 14'd1;
                    end
                end
                X_ACK: begin
                    if (i_tx_done) begin
                        o_done  <= 1'b1;                    // o_result already DATA0/1
                        r_state <= X_IDLE;
                    end
                end
                default: r_state <= X_IDLE;
            endcase
        end
    end : SEQUENCER

endmodule : usbh_xact
`default_nettype wire
