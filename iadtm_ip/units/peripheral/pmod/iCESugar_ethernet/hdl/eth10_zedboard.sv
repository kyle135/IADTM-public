//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        eth10_zedboard.sv
//  Module:      eth10_zedboard
//  Description:
//      10BASE-T from FPGA pins through the iCESugar PMOD-Ethernet v1.0 in the
//      ZedBoard's JB. The module is only an RJ45 jack with magnetics (HR911130A), so
//      the FPGA is the PHY: it transmits Manchester on MDI0 (RJ45 pins 1/2) and
//      receives on MDI1 (pins 3/6), as an MDI port. A PC port with auto MDI-X, or a
//      crossover cable, makes the connection.
//
//      It answers ARP and ping for 192.168.10.2 (MAC 02:49:41:44:54:4D) and, with SW0
//      up, sends a UDP broadcast to port 5000 every second with its counters.
//
//      Layers: eth10_tx / eth10_rx are the 10BASE-T PHY (Manchester, link pulses, SFD
//      lock) with a GMII byte interface and byte strobes; the repository's ethernet_mac
//      (units/ethernet) does the framing (preamble, SFD, FCS, padding, CRC check) with
//      its GMII clock enables driven by those strobes; eth10_responder is the host on
//      the MAC's AXI-Stream ports.
//
//      Pins (module plugged straight in): JB4/JB10 MDI0 P/N (transmit), JB3/JB9 MDI1
//      P/N (receive). JB3 has the pad pull-up and JB9 the pull-down; the transformer
//      winding joins them, so the pair sits near mid-supply and the received signal
//      stays inside the supply rails. A 100 ohm resistor across JB3 and JB9 terminates
//      the pair (see the README).
//
//      SW0: beacon on. SW1: transmit polarity swapped. SW2: receive polarity swapped.
//      LD0 heartbeat, LD1 link pulses from the far end, LD2 receive carrier, LD3 good
//      frame, LD4 bad frame, LD5 ARP reply sent, LD6 ping reply sent, LD7 frame sent.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module eth10_zedboard
#(  //------------------------------------------//---------------------------------------
    // Parameters (shortened by the bench)      // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int BEACON_PERIOD = 100_000_000,  // Clocks between beacons (1 s)
    parameter int NLP_PERIOD    = 1_600_000,    // Clocks between link pulses (16 ms)
    parameter int STRETCH       = 5_000_000,    // LED pulse stretch (50 ms)
    parameter int LINK_HOLD     = 5_000_000     // LD1 stays on this long after a pulse
)(  //------------------------------------------//---------------------------------------
    // Ports                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz GCLK (Y9)
    input  wire  [7:0]    i_sw,                 // SW7-SW0
    output logic [7:0]    o_led,                // LD7-LD0
    output wire           o_td_p,               // JB4:  MDI0+ (RJ45 pin 1)
    output wire           o_td_n,               // JB10: MDI0- (RJ45 pin 2)
    input  wire           i_rd_p,               // JB3:  MDI1+ (RJ45 pin 3)
    input  wire           i_rd_n                // JB9:  MDI1- (RJ45 pin 6)
);

    //-----------------------------------------------------------------------------------
    // Reset and switches
    //-----------------------------------------------------------------------------------
    logic [3:0]           r_por = 4'hF;
    always_ff @(posedge i_clk_100) r_por <= {r_por[2:0], 1'b0};
    wire                  w_rst = r_por[3];

    logic [1:0][2:0]      r_sw;
    always_ff @(posedge i_clk_100) r_sw <= {r_sw[0], i_sw[2:0]};
    wire                  w_beacon_en = r_sw[1][0];
    wire                  w_tx_inv    = r_sw[1][1];
    wire                  w_rx_inv    = r_sw[1][2];

    // Receive pair: two-flop synchronisers
    (* ASYNC_REG = "TRUE" *) logic [1:0] r_rd_p, r_rd_n;
    always_ff @(posedge i_clk_100) begin
        r_rd_p <= {r_rd_p[0], i_rd_p};
        r_rd_n <= {r_rd_n[0], i_rd_n};
    end

    //-----------------------------------------------------------------------------------
    // PHY (eth10_rx, eth10_tx), MAC (ethernet_mac) and host (eth10_responder)
    //-----------------------------------------------------------------------------------
    wire                  w_sof, w_rvalid, w_eof, w_ractive, w_rnlp;
    wire  [7:0]           w_rdata;
    wire  [7:0]           w_gmii_rxd, w_gmii_txd;
    wire                  w_gmii_rx_dv, w_gmii_rx_ce, w_gmii_tx_en, w_gmii_tx_er, w_gmii_tx_ce;
    wire  [7:0]           w_rx_tdata, w_tx_tdata;
    wire                  w_rx_tvalid, w_rx_tready, w_rx_tlast, w_rx_tuser;
    wire                  w_tx_tvalid, w_tx_tready, w_tx_tlast;
    wire                  w_tbusy, w_tnlp;
    wire  [15:0]          w_good, w_bad, w_arp, w_ping;
    wire                  w_good_p, w_bad_p, w_arp_p, w_ping_p, w_tx_p;
    wire                  w_mdc, w_mdio_o, w_mdio_oe, w_mdio_busy;
    wire  [15:0]          w_mdio_rdata;

    eth10_rx u_rx (
        .i_clk      ( i_clk_100    ), .i_rst    ( w_rst        ),
        .i_p        ( r_rd_p[1]    ), .i_n      ( r_rd_n[1]    ), .i_invert ( w_rx_inv ),
        .o_sof      ( w_sof        ), .o_valid  ( w_rvalid     ), .o_data   ( w_rdata  ),
        .o_eof      ( w_eof        ), .o_active ( w_ractive    ), .o_nlp    ( w_rnlp   ),
        .o_rxd      ( w_gmii_rxd   ), .o_rx_dv  ( w_gmii_rx_dv ), .o_rx_ce  ( w_gmii_rx_ce ));

    ethernet_mac #(.GMII(1), .CRC_EN(1), .RX_FIFO_DEPTH(64), .TX_PAD(1)) u_mac (
        .clk            ( i_clk_100    ), .rst_n         ( ~w_rst       ),
        .gmii_txd       ( w_gmii_txd   ), .gmii_tx_en    ( w_gmii_tx_en ), .gmii_tx_er ( w_gmii_tx_er ),
        .gmii_rxd       ( w_gmii_rxd   ), .gmii_rx_dv    ( w_gmii_rx_dv ), .gmii_rx_er ( 1'b0         ),
        .gmii_tx_ce     ( w_gmii_tx_ce ), .gmii_rx_ce    ( w_gmii_rx_ce ),
        .mdc            ( w_mdc        ), .mdio_i        ( 1'b1         ), .mdio_o     ( w_mdio_o     ),
        .mdio_oe        ( w_mdio_oe    ), .mdio_start    ( 1'b0         ), .mdio_write ( 1'b0         ),
        .mdio_phy_addr  ( 5'd0         ), .mdio_reg_addr ( 5'd0         ),
        .mdio_wdata     ( 16'h0        ), .mdio_rdata    ( w_mdio_rdata ), .mdio_busy  ( w_mdio_busy  ),
        .axis_tx_tdata  ( w_tx_tdata   ), .axis_tx_tvalid( w_tx_tvalid  ), .axis_tx_tready ( w_tx_tready ),
        .axis_tx_tlast  ( w_tx_tlast   ),
        .axis_rx_tdata  ( w_rx_tdata   ), .axis_rx_tvalid( w_rx_tvalid  ), .axis_rx_tready ( w_rx_tready ),
        .axis_rx_tlast  ( w_rx_tlast   ), .axis_rx_tuser ( w_rx_tuser   ));

    eth10_responder #(.BEACON_PERIOD(BEACON_PERIOD)) u_resp (
        .i_clk       ( i_clk_100   ), .i_rst       ( w_rst       ),
        .i_rx_tdata  ( w_rx_tdata  ), .i_rx_tvalid ( w_rx_tvalid ), .o_rx_tready ( w_rx_tready ),
        .i_rx_tlast  ( w_rx_tlast  ), .i_rx_tuser  ( w_rx_tuser  ),
        .o_tx_tdata  ( w_tx_tdata  ), .o_tx_tvalid ( w_tx_tvalid ), .i_tx_tready ( w_tx_tready ),
        .o_tx_tlast  ( w_tx_tlast  ),
        .i_rx_active ( w_ractive   ), .i_tx_busy   ( w_tbusy | w_gmii_tx_en ),
        .i_beacon_en ( w_beacon_en ),
        .o_rx_good   ( w_good      ), .o_rx_bad    ( w_bad       ),
        .o_arp_cnt   ( w_arp       ), .o_ping_cnt  ( w_ping      ),
        .o_rx_good_p ( w_good_p    ), .o_rx_bad_p  ( w_bad_p     ),
        .o_arp_p     ( w_arp_p     ), .o_ping_p    ( w_ping_p    ), .o_tx_p ( w_tx_p ));

    logic                 r_td_p, r_td_n;
    eth10_tx #(.NLP_PERIOD(NLP_PERIOD)) u_tx (
        .i_clk    ( i_clk_100    ), .i_rst    ( w_rst        ),
        .i_txd    ( w_gmii_txd   ), .i_tx_en  ( w_gmii_tx_en ), .o_tx_ce ( w_gmii_tx_ce ),
        .i_invert ( w_tx_inv     ),
        .o_p      ( r_td_p       ), .o_n      ( r_td_n       ),
        .o_busy   ( w_tbusy      ), .o_nlp    ( w_tnlp       ));

    assign o_td_p = r_td_p;
    assign o_td_n = r_td_n;

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    localparam int SW = $clog2(STRETCH + 1);
    localparam int LW = $clog2(LINK_HOLD + 1);

    logic [SW-1:0]        r_st [0:5];
    wire  [5:0]           w_ev = {w_tbusy, w_ping_p, w_arp_p, w_bad_p, w_good_p, w_ractive};
    logic [LW-1:0]        r_link;
    logic [26:0]          r_hb;

    always_ff @(posedge i_clk_100) begin
        if (w_rst) begin
            for (int k = 0; k < 6; k++) r_st[k] <= '0;
            r_link <= '0; r_hb <= '0;
        end else begin
            for (int k = 0; k < 6; k++)
                if (w_ev[k])               r_st[k] <= SW'(STRETCH);
                else if (r_st[k] != '0)    r_st[k] <= r_st[k] - 1'b1;
            if (w_rnlp || w_ractive)       r_link <= LW'(LINK_HOLD);
            else if (r_link != '0)         r_link <= r_link - 1'b1;
            r_hb <= r_hb + 1'b1;
        end
    end

    always_ff @(posedge i_clk_100) begin
        o_led[0] <= r_hb[26];
        o_led[1] <= (r_link != '0);
        for (int k = 0; k < 6; k++) o_led[k + 2] <= (r_st[k] != '0);
    end

endmodule
`default_nettype wire
