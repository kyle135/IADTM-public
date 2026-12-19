//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        pcie_only_top.sv
//  Module:      pcie_only_top
//  Description:
//      The ML505's PCI Express endpoint with nothing else on the board (HW-031): no CPU,
//      DDR2, SRAM or video. ../hdl/ml505_pcie.sv and its TLP engine are the ones fpga_top
//      uses, unchanged; behind them sits one 4 KB block RAM, which every BAR reaches
//      (each shows it repeated). If this image enumerates, the rest of fpga_top is what
//      stops the link; if it fails the same way, the rest is ruled out.
//
//      The vendor core's build copy also carries pcie_probe, on JTAG USER2 and USER3.
//      USER1 is the register fpga_top has, with the endpoint's status at the same bits,
//      so ../host/ml505_debug.py reads it; its first mailbox word is "PCIE".
//
//      LEDs: 0 blinks (25 MHz clock runs), 1 clock locked, 2 link up, 3 endpoint out of
//      reset, 4 the host has given the card a bus number, 5 memory space enabled,
//      6 a read or write has arrived, 7 the memory answered it.
//
//  Date:        2026-12-19
//---------------------------------------------------------------------------------------
`default_nettype none
module pcie_only_top
(   //------------------------------------------//---------------------------------------
    // Clock, reset and LEDs                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_100,            // 100 MHz oscillator
    input  wire           i_rst_n,              // Reset push-button, active low
    output wire  [7:0]    o_led,                // LEDs
    //------------------------------------------//---------------------------------------
    // PCI Express x1                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_pcie_clk_p,         // The slot's 100 MHz reference clock
    input  wire           i_pcie_clk_n,
    input  wire           i_pcie_rxp,           // Lane 0
    input  wire           i_pcie_rxn,
    output wire           o_pcie_txp,
    output wire           o_pcie_txn
);
    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [1:0]    r_rst_n_sync = 2'b00;        // Reset synchronizer (power-up 0)
    logic [24:0]   r_heartbeat = '0;            // LED 0
    logic [7:0]    r_mem0 [0:1023];             // 4 KB, one array per byte lane
    logic [7:0]    r_mem1 [0:1023];
    logic [7:0]    r_mem2 [0:1023];
    logic [7:0]    r_mem3 [0:1023];
    logic [31:0]   r_rdata;                     // Memory read data
    logic          r_busy;                      // Access under way
    logic          r_done;                      // Access complete (pulse)
    logic          r_seen_req;                  // LED 6
    logic          r_seen_done;                 // LED 7

    // Combinational signals
    logic [3:0]    c_we;                        // Byte lane write enables

    // Wire / connectivity signals
    wire           w_clk0, w_clkfb, w_clkdv;    // DCM
    wire           w_clk;                       // 25 MHz system clock
    wire           w_locked;
    wire           w_rst_n;
    wire           w_req, w_wr;                 // The endpoint's accesses
    wire  [31:0]   w_adr, w_wdata;
    wire  [2:0]    w_size;
    wire  [127:0]  w_status;
    wire  [95:0]   w_clk_status;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign w_rst_n = r_rst_n_sync[1];
    assign o_led   = {r_seen_done, r_seen_req, w_status[25], (w_status[15:8] != 8'd0),
                      w_status[1], w_status[0], w_locked, r_heartbeat[24]};

    always_comb begin : BYTE_LANES
        c_we = 4'b0000;
        if (w_req & w_wr & ~r_busy & ~r_done) begin
            case (w_size)
                3'd0:    c_we = 4'b0001 << w_adr[1:0];
                3'd1:    c_we = w_adr[1] ? 4'b1100 : 4'b0011;
                default: c_we = 4'b1111;
            endcase
        end
    end : BYTE_LANES

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk) begin : RESET_SYNC
        r_rst_n_sync <= {r_rst_n_sync[0], i_rst_n & w_locked};
        r_heartbeat  <= r_heartbeat + 1'b1;
    end : RESET_SYNC

    always_ff @(posedge w_clk) begin : MEMORY
        if (c_we[0]) r_mem0[w_adr[11:2]] <= w_wdata[7:0];
        if (c_we[1]) r_mem1[w_adr[11:2]] <= w_wdata[15:8];
        if (c_we[2]) r_mem2[w_adr[11:2]] <= w_wdata[23:16];
        if (c_we[3]) r_mem3[w_adr[11:2]] <= w_wdata[31:24];
        r_rdata <= {r_mem3[w_adr[11:2]], r_mem2[w_adr[11:2]], r_mem1[w_adr[11:2]], r_mem0[w_adr[11:2]]};
    end : MEMORY

    // One access at a time: the memory is read in the first cycle of w_req, r_done
    // follows, and ml505_pcie drops w_req the cycle after it.
    always_ff @(posedge w_clk) begin : ACCESS
        if (!w_rst_n) begin
            r_busy      <= 1'b0;
            r_done      <= 1'b0;
            r_seen_req  <= 1'b0;
            r_seen_done <= 1'b0;
        end
        else begin
            r_done <= w_req & ~r_busy & ~r_done;
            r_busy <= w_req;
            if (w_req)  r_seen_req  <= 1'b1;
            if (r_done) r_seen_done <= 1'b1;
        end
    end : ACCESS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // 25 MHz from the 100 MHz oscillator, as in fpga_top.
    DCM_ADV #(.CLKDV_DIVIDE(4.0), .CLKIN_PERIOD(10.0)) u_sys_dcm
    (   .CLKIN ( i_clk_100 ), .CLKFB ( w_clkfb ), .RST ( ~i_rst_n ),
        .CLK0 ( w_clk0 ), .CLKDV ( w_clkdv ), .LOCKED ( w_locked ),
        .CLK90 ( ), .CLK180 ( ), .CLK270 ( ), .CLK2X ( ), .CLK2X180 ( ), .CLKFX ( ), .CLKFX180 ( ),
        .DO ( ), .DRDY ( ), .PSDONE ( ),
        .DADDR ( 7'b0 ), .DCLK ( 1'b0 ), .DEN ( 1'b0 ), .DI ( 16'b0 ), .DWE ( 1'b0 ),
        .PSCLK ( 1'b0 ), .PSEN ( 1'b0 ), .PSINCDEC ( 1'b0 ));
    BUFG u_clkfb_bufg (.I(w_clk0),  .O(w_clkfb));
    BUFG u_clk_bufg   (.I(w_clkdv), .O(w_clk));

    ml505_pcie u_pcie
    (   .i_refclk_p   ( i_pcie_clk_p ), .i_refclk_n ( i_pcie_clk_n ),
        .i_rxp        ( i_pcie_rxp   ), .i_rxn      ( i_pcie_rxn   ),
        .o_txp        ( o_pcie_txp   ), .o_txn      ( o_pcie_txn   ),
        .i_clk        ( w_clk        ), .i_rst_n    ( w_rst_n      ), .i_pcie_rst_n ( w_rst_n ),
        .o_req        ( w_req        ), .o_adr      ( w_adr        ), .o_wr         ( w_wr    ),
        .o_size       ( w_size       ), .o_wdata    ( w_wdata      ),
        .i_done       ( r_done       ), .i_rdata    ( r_rdata      ),
        .o_status     ( w_status     ), .o_clk_status ( w_clk_status ));

    // Bits 1663:1536 and 1759:1664 as in fpga_top; "PCIE" at bit 512 (mailbox word 0).
    ml505_jtag_debug #(.W(1760), .CHAIN(1)) u_debug
    (   .i_clk ( w_clk ), .i_rst_n ( w_rst_n ),
        .i_status ( {w_clk_status, w_status, 992'd0, 32'h50434945, 512'd0} ),
        .o_cmd ( ), .o_cfg ( ), .o_op ( ), .o_op_data ( ));
endmodule : pcie_only_top
`default_nettype wire
