//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_probe.sv
//  Module:      pcie_probe
//  Description:
//      Watches the ML505's hard PCI Express block from inside Xilinx's Endpoint Block
//      Plus (HW-031). scripts/pcie_probe_insert.py instantiates it in the build's copy
//      of pcie_top.v, next to PCIE_EP, so nothing between there and the FPGA's top needs
//      new ports; it has JTAG registers of its own:
//
//        USER2 (IR 0x3C3)  56 words of 32 bits, state and counts (o_status below)
//        USER3 (IR 0x3E2)  88 bits: {address[15:0], entry[71:0]}. A scan that writes
//                          {address[15:0], 0xA7} selects the entry the next scan reads;
//                          one that writes 0xA5 empties every memory and starts again.
//                          address[14:12]: 0 received packets, 1 received TLPs,
//                          2 transmitted packets, 3 transmitted TLPs, 4 state changes.
//
//      The state log stores every change of the link and data link state with a 40-bit
//      time (i_core_clk cycles, 4 ns): the first 256 changes stay, the other 256 entries
//      hold the latest ones. The packet memories empty themselves whenever the MAC
//      reports the link up, so they hold the start of the latest link.
//
//      USER2 words: 0 signature B7E10001. 1 live signals (w_live). 2 {transaction-layer
//      status, VC status, DL up/down, 0, error vector}. 3 {state changes, times the link
//      came up}. 4-13 the hard block's statistics: DLLPs received and transmitted,
//      ordered sets, TLPs, configuration TLPs, other configuration TLPs (each received,
//      transmitted). 14-20 the seven bits of the error vector, 21 MAC receiver errors,
//      in cycles. 22-30 received packets by kind (pcie_sniffer), 31 {TLP, all} entries
//      used; 32-41 the same transmitted. 42-53 the hard block's credit counters, 12 bits
//      each, indexed by {kind, channel}: kind 0 transmit consumed, 1 transmit limit
//      (granted by the link partner), 2 receive allocated, 3 received; channel 0-5 =
//      PH, NPH, CplH, PD, NPD, CplD (the ones the core itself samples). 54-55 time.
//
//      Capture-DR samples the counts without synchronizers: read twice if one is moving.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module pcie_probe
(   //------------------------------------------//---------------------------------------
    // Clocks                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_core_clk,           // 250 MHz
    input  wire           i_user_clk,           // 62.5 MHz, same PLL
    //------------------------------------------//---------------------------------------
    // Lane 0 symbols, MAC side                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rx_k,
    input  wire [7:0]     i_rx_data,
    input  wire           i_tx_k,
    input  wire [7:0]     i_tx_data,
    //------------------------------------------//---------------------------------------
    // Hard block state (i_core_clk)            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [3:0]     i_ltssm,              // L0LTSSMSTATE
    input  wire           i_mac_link_up,        // L0MACLINKUP
    input  wire [7:0]     i_dl_up_down,         // L0DLUPDOWN
    input  wire [7:0]     i_vc_status,          // L0DLLVCSTATUS (open in Xilinx's source)
    input  wire [7:0]     i_tc_status,          // LLKTCSTATUS ([0] is the core's link up)
    input  wire [6:0]     i_dll_error,          // L0DLLERRORVECTOR
    input  wire [1:0]     i_mac_error,          // L0RXMACLINKERROR
    input  wire [9:0]     i_stats,              // L0STATS*: {cfg other tx, rx, cfg tx, rx,
                                                //   TLP tx, rx, OS tx, rx, DLLP tx, rx}
    input  wire [15:0]    i_live,               // Resets and locks, shown as they are
    //------------------------------------------//---------------------------------------
    // Credit counters (i_user_clk)             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [6:0]     i_credit_sel,         // MGMTSTATSCREDITSEL, driven by the core
    input  wire [11:0]    i_credit              // MGMTSTATSCREDIT
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [31:0] SIGNATURE = 32'hB7E1_0001;
    localparam int AW     = 12;                 // Packet memories: 4096 entries
    localparam int WORDS  = 56;                 // USER2 words
    localparam int STATES = 32;                 // Width of the logged state

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals, i_core_clk (no reset: the flip-flops start at 0)
    logic [39:0]   r_time = '0;
    logic [STATES-1:0] r_state = '0, r_state_prev = '0;
    logic          r_log_we = 1'b0;
    logic [71:0]   r_log_entry = '0;
    logic [8:0]    r_log_ptr = '0;
    logic [15:0]   r_log_count = '0;
    logic [15:0]   r_up_count = '0;
    logic          r_up_prev = 1'b0;
    logic          r_arm = 1'b0, r_clear = 1'b0;
    logic [2:0]    r_clear_sync = '0;
    logic [17:0]   r_pulse = '0;                // Statistics and errors, registered
    logic [575:0]  r_count = '0;                // Eighteen of 32 bits
    logic          r_rx_k = 1'b0, r_tx_k = 1'b0;
    logic [7:0]    r_rx_data = '0, r_tx_data = '0;
    logic [71:0]   r_log [0:511];
    // Registered signals, i_user_clk
    logic          r_clear_tog = 1'b0;
    logic [4:0]    r_sel1 = '0, r_sel2 = '0;    // The core's own delay from select to data
    logic [383:0]  r_credit = '0;               // Thirty-two of 12 bits
    logic [71:0]   r_q_log, r_rd_log;
    logic [71:0]   r_entry = '0;

    // Wire / connectivity signals
    wire  [32*WORDS-1:0] w_status;
    wire  [31:0]   w_live;
    wire  [287:0]  w_rx_counts, w_tx_counts;
    wire  [AW:0]   w_rx_all_len, w_rx_tlp_len, w_tx_all_len, w_tx_tlp_len;
    wire  [35:0]   w_rx_all, w_rx_tlp, w_tx_all, w_tx_tlp;
    wire           w_clear;
    wire  [15:0]   w_adr;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_live = {11'd0, i_mac_link_up, i_ltssm, i_live};
    assign w_status = {
        24'd0, r_time,                                                          // 55, 54
        r_credit,                                                               // 53-42
        {{(15-AW){1'b0}}, w_tx_tlp_len}, {{(15-AW){1'b0}}, w_tx_all_len},       // 41
        w_tx_counts,                                                            // 40-32
        {{(15-AW){1'b0}}, w_rx_tlp_len}, {{(15-AW){1'b0}}, w_rx_all_len},       // 31
        w_rx_counts,                                                            // 30-22
        r_count,                                                                // 21-4
        r_log_count, r_up_count,                                                // 3
        i_tc_status, i_vc_status, i_dl_up_down, 1'b0, i_dll_error,              // 2
        w_live, SIGNATURE};                                                     // 1, 0

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_core_clk) begin : SAMPLE
        r_time    <= r_time + 1'b1;
        r_rx_k    <= i_rx_k;
        r_rx_data <= i_rx_data;
        r_tx_k    <= i_tx_k;
        r_tx_data <= i_tx_data;
        r_pulse   <= {|i_mac_error, i_dll_error, i_stats};
    end : SAMPLE

    always_ff @(posedge i_core_clk) begin : COUNT
        for (int n = 0; n < 18; n = n + 1)
            if (r_pulse[n]) r_count[32*n +: 32] <= r_count[32*n +: 32] + 32'd1;
    end : COUNT

    always_ff @(posedge i_core_clk) begin : CONTROL
        r_clear_sync <= {r_clear_sync[1:0], r_clear_tog};
        r_clear      <= r_clear_sync[2] ^ r_clear_sync[1];
        r_up_prev    <= r_state[28];
        r_arm        <= r_clear | (r_state[28] & ~r_up_prev);
        if (r_state[28] & ~r_up_prev) r_up_count <= r_up_count + 1'b1;
    end : CONTROL

    always_ff @(posedge i_core_clk) begin : LOG_CHANGES
        r_state      <= {i_live[2:0], i_mac_link_up, i_tc_status, i_vc_status, i_dl_up_down, i_ltssm};
        r_state_prev <= r_state;
        r_log_we     <= (r_state != r_state_prev);
        r_log_entry  <= {r_state, r_time};
        if (r_log_we) r_log[r_log_ptr] <= r_log_entry;
        if (r_clear) begin
            r_log_ptr   <= '0;
            r_log_count <= '0;
        end
        else if (r_log_we) begin
            r_log_ptr   <= (&r_log_ptr) ? 9'd256 : r_log_ptr + 1'b1;
            r_log_count <= r_log_count + 1'b1;
        end
    end : LOG_CHANGES

    always_ff @(posedge i_user_clk) begin : CREDITS
        r_sel1 <= i_credit_sel[6:2];
        r_sel2 <= r_sel1;
        for (int n = 0; n < 32; n = n + 1)
            if (r_sel2 == n) r_credit[12*n +: 12] <= i_credit;
    end : CREDITS

    always_ff @(posedge i_user_clk) begin : READ_PORT
        if (w_clear) r_clear_tog <= ~r_clear_tog;
        r_q_log  <= r_log[w_adr[8:0]];
        r_rd_log <= r_q_log;
        case (w_adr[14:12])
            3'd0:    r_entry <= {36'd0, w_rx_all};
            3'd1:    r_entry <= {36'd0, w_rx_tlp};
            3'd2:    r_entry <= {36'd0, w_tx_all};
            3'd3:    r_entry <= {36'd0, w_tx_tlp};
            default: r_entry <= r_rd_log;
        endcase
    end : READ_PORT

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    pcie_sniffer #(.AW(AW)) u_rx
    (   .i_clk     ( i_core_clk   ), .i_arm     ( r_arm        ), .i_time   ( r_time[26:0] ),
        .i_k       ( r_rx_k       ), .i_data    ( r_rx_data    ), .o_counts ( w_rx_counts  ),
        .o_all_len ( w_rx_all_len ), .o_tlp_len ( w_rx_tlp_len ),
        .i_rd_clk  ( i_user_clk   ), .i_rd_adr  ( w_adr[AW-1:0] ),
        .o_rd_all  ( w_rx_all     ), .o_rd_tlp  ( w_rx_tlp     ));

    pcie_sniffer #(.AW(AW)) u_tx
    (   .i_clk     ( i_core_clk   ), .i_arm     ( r_arm        ), .i_time   ( r_time[26:0] ),
        .i_k       ( r_tx_k       ), .i_data    ( r_tx_data    ), .o_counts ( w_tx_counts  ),
        .o_all_len ( w_tx_all_len ), .o_tlp_len ( w_tx_tlp_len ),
        .i_rd_clk  ( i_user_clk   ), .i_rd_adr  ( w_adr[AW-1:0] ),
        .o_rd_all  ( w_tx_all     ), .o_rd_tlp  ( w_tx_tlp     ));

    ml505_jtag_debug #(.W(32*WORDS), .CHAIN(2)) u_status
    (   .i_clk ( i_user_clk ), .i_rst_n ( 1'b1 ), .i_status ( w_status ),
        .o_cmd ( ), .o_cfg ( ), .o_op ( ), .o_op_data ( ));

    ml505_jtag_debug #(.W(88), .CHAIN(3), .OW(16)) u_entry
    (   .i_clk ( i_user_clk ), .i_rst_n ( 1'b1 ), .i_status ( {w_adr, r_entry} ),
        .o_cmd ( w_clear ), .o_cfg ( ), .o_op ( ), .o_op_data ( w_adr ));
endmodule : pcie_probe
`default_nettype wire
