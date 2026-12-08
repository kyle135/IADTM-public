//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        eth10_responder.sv
//  Module:      eth10_responder
//  Description:
//      A minimal IPv4 host in logic on ethernet_mac's AXI-Stream ports: it answers ARP
//      requests and pings for MY_IP and sends a UDP status beacon. The MAC does the
//      framing: on receive it checks and strips the FCS and marks bad frames (tuser);
//      on transmit it adds the preamble, pads to 60 bytes and appends the FCS.
//
//      Receive: the MAC's stream is always accepted. Each frame is written to a 2 KB
//      buffer and its first 42 bytes to registers, unless a reply is waiting or going
//      out, in which case it is only counted. On tlast a frame with tuser clear is good;
//      one with tuser set is bad.
//
//      Replies, built on the fly from the received frame while it is sent:
//        ARP request (broadcast or to MY_MAC, Ethernet/IPv4, target MY_IP): an ARP
//          reply to the sender (42 bytes; the MAC pads it).
//        ICMP echo request (to MY_MAC and MY_IP, IHL 5, not fragmented): the same frame
//          back with the MACs and IPs swapped, type 0, and the ICMP checksum adjusted
//          (+0x0800, end-around carry; the IP checksum is unchanged by the swap).
//      Beacon (i_beacon_en, every BEACON_PERIOD clocks): a UDP broadcast from MY_IP
//      port 5000 to 255.255.255.255 port 5000, IP checksum fixed at elaboration, UDP
//      checksum 0 (none). Payload, 20 bytes: "IADTM10T", a 32-bit sequence number, then
//      16-bit counts of good frames, bad frames, ARP replies and ping replies (all big
//      endian), taken when the beacon starts.
//
//      Half duplex: a frame is started only after the line has been quiet (no receive
//      carrier, transmitter idle) for IFG clocks. The transmit stream drops tvalid for
//      three clocks after each byte while the next is fetched; that suits a MAC whose
//      gmii_tx_ce strobes are at least four clocks apart (80 for 10BASE-T).
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module eth10_responder
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter logic [47:0] MY_MAC        = 48'h02_49_41_44_54_4D, // Locally administered
    parameter logic [31:0] MY_IP         = 32'hC0_A8_0A_02,       // 192.168.10.2
    parameter int          BEACON_PERIOD = 100_000_000,           // Clocks (1 s)
    parameter int          IFG           = 1_200                  // Quiet clocks before TX
)(  //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Clock
    input  wire           i_rst,                // Synchronous reset, active high
    // From the MAC (axis_rx_*)
    input  wire  [7:0]    i_rx_tdata,           //
    input  wire           i_rx_tvalid,          //
    output wire           o_rx_tready,          // Always ready
    input  wire           i_rx_tlast,           //
    input  wire           i_rx_tuser,           // Bad frame (with tlast)
    // To the MAC (axis_tx_*)
    output logic [7:0]    o_tx_tdata,           //
    output logic          o_tx_tvalid,          //
    input  wire           i_tx_tready,          //
    output logic          o_tx_tlast,           //
    // Line state, for the quiet check
    input  wire           i_rx_active,          // Receive carrier
    input  wire           i_tx_busy,            // Transmitter sending
    // Control and status
    input  wire           i_beacon_en,          // Send the beacon
    output logic [15:0]   o_rx_good,            // Good frames received
    output logic [15:0]   o_rx_bad,             // Bad frames received (MAC tuser)
    output logic [15:0]   o_arp_cnt,            // ARP replies sent
    output logic [15:0]   o_ping_cnt,           // Ping replies sent
    output logic          o_rx_good_p,          // Pulse: good frame
    output logic          o_rx_bad_p,           // Pulse: bad frame
    output logic          o_arp_p,              // Pulse: ARP reply sent
    output logic          o_ping_p,             // Pulse: ping reply sent
    output logic          o_tx_p                // Pulse: any frame handed to the MAC
);

    localparam int HDR_LEN    = 42;
    localparam int BEACON_LEN = 62;
    localparam int ARP_LEN    = 42;             // The MAC pads it to 60

    // IPv4 header checksum of the beacon (all fields constant)
    function automatic logic [15:0] beacon_ip_csum(input logic [31:0] ip);
        logic [31:0] s;
        s = 32'h4500 + 32'h0030 + 32'h0000 + 32'h0000 + 32'h4011 +
            {16'h0, ip[31:16]} + {16'h0, ip[15:0]} + 32'hFFFF + 32'hFFFF;
        s = {16'h0, s[15:0]} + {16'h0, s[31:16]};
        s = {16'h0, s[15:0]} + {16'h0, s[31:16]};
        return ~s[15:0];
    endfunction
    localparam logic [15:0] BEACON_CSUM = beacon_ip_csum(MY_IP);

    function automatic logic [7:0] mac_byte(input logic [47:0] m, input int k);
        return m[47 - 8*k -: 8];
    endfunction
    function automatic logic [7:0] ip_byte(input logic [31:0] a, input int k);
        return a[31 - 8*k -: 8];
    endfunction

    //-----------------------------------------------------------------------------------
    // Receive buffer
    //-----------------------------------------------------------------------------------
    logic [7:0]           r_mem [0:2047];
    logic [7:0]           r_hdr [0:HDR_LEN-1];
    logic [11:0]          r_wp;                 // Bytes of this frame so far
    logic [11:0]          r_len;                // Length of the stored frame
    logic                 r_first;              // Next byte starts a frame
    logic                 r_cap;                // This frame is being stored

    assign o_rx_tready = 1'b1;

    wire                  w_rx_beat  = i_rx_tvalid;   // tready is always high
    wire                  w_can_cap;                  // Buffer free for a new frame

    always_ff @(posedge i_clk)
        if (w_rx_beat && (r_first ? w_can_cap : r_cap) && !r_wp[11])
            r_mem[r_wp[10:0]] <= i_rx_tdata;

    //-----------------------------------------------------------------------------------
    // Frame classification (from the header registers)
    //-----------------------------------------------------------------------------------
    logic                 c_dst_bcast, c_dst_me, c_is_arp, c_is_ping;
    always_comb begin
        c_dst_bcast = 1'b1;
        c_dst_me    = 1'b1;
        for (int k = 0; k < 6; k++) begin
            if (r_hdr[k] != 8'hFF)               c_dst_bcast = 1'b0;
            if (r_hdr[k] != mac_byte(MY_MAC, k)) c_dst_me    = 1'b0;
        end
        c_is_arp = (c_dst_bcast || c_dst_me) &&
                   r_hdr[12] == 8'h08 && r_hdr[13] == 8'h06 &&
                   r_hdr[14] == 8'h00 && r_hdr[15] == 8'h01 &&      // Ethernet
                   r_hdr[16] == 8'h08 && r_hdr[17] == 8'h00 &&      // IPv4
                   r_hdr[18] == 8'h06 && r_hdr[19] == 8'h04 &&
                   r_hdr[20] == 8'h00 && r_hdr[21] == 8'h01;        // Request
        for (int k = 0; k < 4; k++)
            if (r_hdr[38 + k] != ip_byte(MY_IP, k)) c_is_arp = 1'b0;
        c_is_ping = c_dst_me &&
                    r_hdr[12] == 8'h08 && r_hdr[13] == 8'h00 &&
                    r_hdr[14] == 8'h45 &&                           // IPv4, IHL 5
                    (r_hdr[20] & 8'h3F) == 8'h00 && r_hdr[21] == 8'h00 && // Unfragmented
                    r_hdr[23] == 8'h01 &&                           // ICMP
                    r_hdr[34] == 8'h08 && r_hdr[35] == 8'h00;       // Echo request
        for (int k = 0; k < 4; k++)
            if (r_hdr[30 + k] != ip_byte(MY_IP, k)) c_is_ping = 1'b0;
    end

    // ICMP checksum after type 8 -> 0
    wire  [16:0]          w_cs_sum = {1'b0, r_hdr[36], r_hdr[37]} + 17'h0800;
    wire  [15:0]          w_cs_new = w_cs_sum[15:0] + {15'h0, w_cs_sum[16]};

    //-----------------------------------------------------------------------------------
    // Transmit
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { K_ARP, K_PING, K_BEACON } kind_t;
    typedef enum logic [1:0] { T_IDLE, T_WAIT, T_SEND } tstate_t;

    tstate_t              r_tst;
    kind_t                r_kind;
    logic                 r_reply_pend;
    kind_t                r_reply_kind;
    logic                 r_beacon_pend;
    logic [11:0]          r_tx_len;
    logic [11:0]          r_idx;
    logic [1:0]           r_prep;
    logic [7:0]           r_mem_q;
    logic [$clog2(IFG+1)-1:0] r_quiet;
    logic [$clog2(BEACON_PERIOD+1)-1:0] r_btimer;
    logic [31:0]          r_seq;
    logic [15:0]          r_snap [0:3];         // Counters taken for the beacon

    assign w_can_cap = (r_tst == T_IDLE) && !r_reply_pend;

    always_ff @(posedge i_clk) r_mem_q <= r_mem[r_idx[10:0]];

    // Byte r_idx of the frame being sent
    logic [7:0]           c_byte;
    always_comb begin
        int i;
        i = int'(r_idx);
        c_byte = 8'h00;
        if (i >= 6 && i < 12) begin
            c_byte = mac_byte(MY_MAC, i - 6);
        end else begin
            case (r_kind)
                K_ARP: begin
                    if (i < 6)                 c_byte = r_hdr[6 + i];
                    else if (i < 20)           c_byte = r_hdr[i];          // Type, htype..
                    else if (i == 20)          c_byte = 8'h00;
                    else if (i == 21)          c_byte = 8'h02;             // Reply
                    else if (i < 28)           c_byte = mac_byte(MY_MAC, i - 22);
                    else if (i < 32)           c_byte = ip_byte(MY_IP, i - 28);
                    else                       c_byte = r_hdr[i - 10];     // Requester
                end
                K_PING: begin
                    if (i < 6)                 c_byte = r_hdr[6 + i];
                    else if (i < 26)           c_byte = r_hdr[i];
                    else if (i < 30)           c_byte = r_hdr[i + 4];      // Source = us
                    else if (i < 34)           c_byte = r_hdr[i - 4];      // Dest = sender
                    else if (i == 34)          c_byte = 8'h00;             // Echo reply
                    else if (i == 35)          c_byte = r_hdr[35];
                    else if (i == 36)          c_byte = w_cs_new[15:8];
                    else if (i == 37)          c_byte = w_cs_new[7:0];
                    else if (i < HDR_LEN)      c_byte = r_hdr[i];
                    else                       c_byte = r_mem_q;
                end
                default: begin                                             // Beacon
                    case (i)
                        0, 1, 2, 3, 4, 5:      c_byte = 8'hFF;
                        12: c_byte = 8'h08;  13: c_byte = 8'h00;
                        14: c_byte = 8'h45;  15: c_byte = 8'h00;
                        16: c_byte = 8'h00;  17: c_byte = 8'h30;           // IP length 48
                        18: c_byte = 8'h00;  19: c_byte = 8'h00;
                        20: c_byte = 8'h00;  21: c_byte = 8'h00;
                        22: c_byte = 8'h40;  23: c_byte = 8'h11;           // TTL 64, UDP
                        24: c_byte = BEACON_CSUM[15:8];
                        25: c_byte = BEACON_CSUM[7:0];
                        26, 27, 28, 29:        c_byte = ip_byte(MY_IP, i - 26);
                        30, 31, 32, 33:        c_byte = 8'hFF;
                        34: c_byte = 8'h13;  35: c_byte = 8'h88;           // Port 5000
                        36: c_byte = 8'h13;  37: c_byte = 8'h88;
                        38: c_byte = 8'h00;  39: c_byte = 8'h1C;           // UDP length 28
                        40: c_byte = 8'h00;  41: c_byte = 8'h00;           // No checksum
                        42: c_byte = "I";    43: c_byte = "A";
                        44: c_byte = "D";    45: c_byte = "T";
                        46: c_byte = "M";    47: c_byte = "1";
                        48: c_byte = "0";    49: c_byte = "T";
                        50: c_byte = r_seq[31:24]; 51: c_byte = r_seq[23:16];
                        52: c_byte = r_seq[15:8];  53: c_byte = r_seq[7:0];
                        54: c_byte = r_snap[0][15:8]; 55: c_byte = r_snap[0][7:0];
                        56: c_byte = r_snap[1][15:8]; 57: c_byte = r_snap[1][7:0];
                        58: c_byte = r_snap[2][15:8]; 59: c_byte = r_snap[2][7:0];
                        60: c_byte = r_snap[3][15:8]; 61: c_byte = r_snap[3][7:0];
                        default: c_byte = 8'h00;
                    endcase
                end
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Control
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin
        o_rx_good_p <= 1'b0;
        o_rx_bad_p  <= 1'b0;
        o_arp_p     <= 1'b0;
        o_ping_p    <= 1'b0;
        o_tx_p      <= 1'b0;
        if (i_rst) begin
            r_wp <= '0; r_len <= '0; r_first <= 1'b1; r_cap <= 1'b0;
            for (int k = 0; k < HDR_LEN; k++) r_hdr[k] <= 8'h00;
            r_tst <= T_IDLE; r_kind <= K_BEACON; r_reply_pend <= 1'b0; r_reply_kind <= K_ARP;
            r_beacon_pend <= 1'b0; r_tx_len <= '0; r_idx <= '0; r_prep <= '0;
            r_quiet <= '0; r_btimer <= '0; r_seq <= '0;
            for (int k = 0; k < 4; k++) r_snap[k] <= '0;
            o_tx_tdata <= '0; o_tx_tvalid <= 1'b0; o_tx_tlast <= 1'b0;
            o_rx_good <= '0; o_rx_bad <= '0; o_arp_cnt <= '0; o_ping_cnt <= '0;
        end else begin
            //---------------------------------------------------------------- receive
            if (w_rx_beat) begin
                logic cap;
                logic [11:0] n;
                cap = r_first ? w_can_cap : r_cap;
                n   = r_first ? 12'd0 : r_wp;
                if (cap && n < 12'(HDR_LEN)) r_hdr[n] <= i_rx_tdata;
                r_wp    <= (n == 12'hFFF) ? n : n + 1'b1;
                r_cap   <= cap;
                r_first <= i_rx_tlast;
                if (i_rx_tlast) begin
                    if (i_rx_tuser) begin
                        o_rx_bad   <= o_rx_bad + 1'b1;
                        o_rx_bad_p <= 1'b1;
                    end else begin
                        o_rx_good   <= o_rx_good + 1'b1;
                        o_rx_good_p <= 1'b1;
                    end
                    if (cap && !i_rx_tuser) begin
                        r_len <= n + 1'b1;
                        r_reply_pend <= 1'b1;   // Cleared below if it is neither
                    end
                end
            end

            //---------------------------------------------------------------- beacon timer
            if (r_btimer == ($clog2(BEACON_PERIOD+1))'(BEACON_PERIOD - 1)) begin
                r_btimer <= '0;
                if (i_beacon_en) r_beacon_pend <= 1'b1;
            end else begin
                r_btimer <= r_btimer + 1'b1;
            end

            //---------------------------------------------------------------- line quiet
            if (i_rx_active || i_tx_busy)                  r_quiet <= '0;
            else if (r_quiet != ($clog2(IFG+1))'(IFG))     r_quiet <= r_quiet + 1'b1;

            //---------------------------------------------------------------- transmit
            case (r_tst)
                T_IDLE: begin
                    // A stored good frame: classify it (r_hdr is complete by now)
                    if (r_reply_pend && r_first && !w_rx_beat) begin
                        if (c_is_arp)       begin r_reply_kind <= K_ARP;  r_tst <= T_WAIT; end
                        else if (c_is_ping) begin r_reply_kind <= K_PING; r_tst <= T_WAIT; end
                        else                      r_reply_pend <= 1'b0;   // Not for us
                    end else if (r_beacon_pend && !r_reply_pend && r_first) begin
                        r_tst <= T_WAIT;
                    end
                end
                T_WAIT: begin
                    if (r_quiet == ($clog2(IFG+1))'(IFG)) begin
                        r_tst <= T_SEND; r_idx <= '0; r_prep <= 2'd3;
                        if (r_reply_pend) begin
                            r_kind   <= r_reply_kind;
                            r_tx_len <= (r_reply_kind == K_ARP) ? 12'(ARP_LEN) : r_len;
                        end else begin
                            r_kind   <= K_BEACON;
                            r_tx_len <= 12'(BEACON_LEN);
                            r_snap[0] <= o_rx_good;  r_snap[1] <= o_rx_bad;
                            r_snap[2] <= o_arp_cnt;  r_snap[3] <= o_ping_cnt;
                        end
                    end
                end
                T_SEND: begin
                    if (r_prep != 2'd0) begin
                        r_prep <= r_prep - 1'b1;
                        if (r_prep == 2'd1) begin
                            o_tx_tdata  <= c_byte;
                            o_tx_tvalid <= 1'b1;
                            o_tx_tlast  <= (r_idx == r_tx_len - 12'd1);
                        end
                    end else if (o_tx_tvalid && i_tx_tready) begin
                        o_tx_tvalid <= 1'b0;
                        if (o_tx_tlast) begin
                            r_tst  <= T_IDLE;
                            o_tx_p <= 1'b1;
                            case (r_kind)
                                K_ARP:   begin o_arp_cnt  <= o_arp_cnt + 1'b1;  o_arp_p  <= 1'b1;
                                               r_reply_pend <= 1'b0; end
                                K_PING:  begin o_ping_cnt <= o_ping_cnt + 1'b1; o_ping_p <= 1'b1;
                                               r_reply_pend <= 1'b0; end
                                default: begin r_beacon_pend <= 1'b0; r_seq <= r_seq + 1'b1; end
                            endcase
                        end else begin
                            r_idx  <= r_idx + 1'b1;
                            r_prep <= 2'd3;
                        end
                    end
                end
                default: r_tst <= T_IDLE;
            endcase
        end
    end

endmodule
`default_nettype wire
