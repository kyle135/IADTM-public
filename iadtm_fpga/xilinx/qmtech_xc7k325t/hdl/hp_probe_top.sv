//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        hp_probe_top.sv
//  Module:      hp_probe_top
//  Description:
//      Latency image for the memory port (IMAGE=probe): qk7_ddr3_hp with the Saturn's
//      latency probe (zedboard_xc7z020/ss/hdl/ss_hp0_probe.sv, unchanged) on each of its
//      two ports, at 57.14 MHz, so the numbers stand beside the ZedBoard's (247 ns to a
//      read's first beat at 57.23 MHz). Each probe does 256 single writes, single reads
//      and two-beat reads, one at a time, and checks the data.
//        D7  1 Hz heartbeat (from the 25 MHz clock: on even if the controller is dead)
//        D2  the controller has calibrated
//        D3  on: both probes have finished a run without an error; blinking fast: an error
//        SW2 start again: resets the controller, so it calibrates again
//      Both probes run once by themselves, at once. make read IMAGE=probe
//      (tcl/hp_probe.tcl) runs each alone, then both together, over the port's GPIO bits:
//        o_gpio  2:0 which result, 3 start HP0's, 4 start HP1's, 5 show HP1's result
//        i_gpio  the result, as ss_hp0_probe gives it
//
//  Date:        2026-12-24
//---------------------------------------------------------------------------------------
`default_nettype none
module hp_probe_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer     DEBOUNCE_TICKS  = 250_000,    // 10 ms at 25 MHz
    parameter integer     HEARTBEAT_TICKS = 12_500_000, // D7 toggle period: 0.5 s at 25 MHz
    parameter integer     ERROR_TICKS     = 1_562_500,  // D3's error blink: 62.5 ms at 25 MHz
    parameter integer     N               = 256         // Transactions of each kind a run
)  (//------------------------------------------//---------------------------------------
    // Clock                                    // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk_50,             // 50 MHz oscillator (F22)
    //------------------------------------------//---------------------------------------
    // Buttons and LEDs                         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_sw2_n,              // SW2, 0 while pressed
    input  wire           i_sw3_n,              // SW3, not used
    output wire           o_led_d2_n,           // D2, lit by 0
    output wire           o_led_d3_n,           // D3, lit by 0
    output wire           o_led_d7_n,           // D7, lit by 0
    //------------------------------------------//---------------------------------------
    // DDR3                                     // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire  [15:0]   ddr3_dq,
    inout  wire  [1:0]    ddr3_dqs_p,
    inout  wire  [1:0]    ddr3_dqs_n,
    output wire  [13:0]   ddr3_addr,
    output wire  [2:0]    ddr3_ba,
    output wire           ddr3_ras_n,
    output wire           ddr3_cas_n,
    output wire           ddr3_we_n,
    output wire           ddr3_reset_n,
    output wire  [0:0]    ddr3_ck_p,
    output wire  [0:0]    ddr3_ck_n,
    output wire  [0:0]    ddr3_cke,
    output wire  [1:0]    ddr3_dm,
    output wire  [0:0]    ddr3_odt
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int HB = $clog2(HEARTBEAT_TICKS); // Heartbeat counter width
    localparam int EB = $clog2(ERROR_TICKS);     // Error-blink counter width

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [HB-1:0]        r_beat_count;         // Heartbeat divider
    logic                 r_beat;
    logic [EB-1:0]        r_blink_count;        // Error-blink divider
    logic                 r_blink;
    logic                 r_mig_rst_n;          // The controller's reset (asynchronous there)
    logic                 r_done;               // Both probes, on the port's clock
    logic                 r_failed;
    logic [63:0]          r_result;             // To JTAG
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_calib_sync;         // In the 25 MHz clock
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_done_sync;
    (* ASYNC_REG = "TRUE" *)
    logic [1:0]           r_failed_sync;

    // Wire / connectivity signals
    wire                  w_clk_25;
    wire                  w_clk_200;
    wire                  w_clk;                // The port's: 57.14 MHz
    wire                  w_rst_n;              // On w_clk_25
    wire                  w_sw2_n;              // SW2 debounced
    wire                  w_up;                 // The DDR3 is ready, on w_clk
    wire                  w_port_err;
    wire  [63:0]          w_gpio;
    wire  [63:0]          w_res0, w_res1;
    wire                  w_done0, w_done1, w_err0, w_err1;
    wire  [31:0]          w_hp0_araddr;
    wire  [5:0]           w_hp0_arid;
    wire  [3:0]           w_hp0_arlen;
    wire  [1:0]           w_hp0_arsize;
    wire  [1:0]           w_hp0_arburst;
    wire                  w_hp0_arvalid;
    wire                  w_hp0_arready;
    wire  [63:0]          w_hp0_rdata;
    wire  [5:0]           w_hp0_rid;
    wire  [1:0]           w_hp0_rresp;
    wire                  w_hp0_rlast;
    wire                  w_hp0_rvalid;
    wire                  w_hp0_rready;
    wire  [31:0]          w_hp0_awaddr;
    wire  [5:0]           w_hp0_awid;
    wire  [3:0]           w_hp0_awlen;
    wire  [1:0]           w_hp0_awsize;
    wire  [1:0]           w_hp0_awburst;
    wire                  w_hp0_awvalid;
    wire                  w_hp0_awready;
    wire  [63:0]          w_hp0_wdata;
    wire  [5:0]           w_hp0_wid;
    wire  [7:0]           w_hp0_wstrb;
    wire                  w_hp0_wlast;
    wire                  w_hp0_wvalid;
    wire                  w_hp0_wready;
    wire  [5:0]           w_hp0_bid;
    wire  [1:0]           w_hp0_bresp;
    wire                  w_hp0_bvalid;
    wire                  w_hp0_bready;
    wire  [31:0]          w_hp1_araddr;
    wire  [5:0]           w_hp1_arid;
    wire  [3:0]           w_hp1_arlen;
    wire  [1:0]           w_hp1_arsize;
    wire  [1:0]           w_hp1_arburst;
    wire                  w_hp1_arvalid;
    wire                  w_hp1_arready;
    wire  [63:0]          w_hp1_rdata;
    wire  [5:0]           w_hp1_rid;
    wire  [1:0]           w_hp1_rresp;
    wire                  w_hp1_rlast;
    wire                  w_hp1_rvalid;
    wire                  w_hp1_rready;
    wire  [31:0]          w_hp1_awaddr;
    wire  [5:0]           w_hp1_awid;
    wire  [3:0]           w_hp1_awlen;
    wire  [1:0]           w_hp1_awsize;
    wire  [1:0]           w_hp1_awburst;
    wire                  w_hp1_awvalid;
    wire                  w_hp1_awready;
    wire  [63:0]          w_hp1_wdata;
    wire  [5:0]           w_hp1_wid;
    wire  [7:0]           w_hp1_wstrb;
    wire                  w_hp1_wlast;
    wire                  w_hp1_wvalid;
    wire                  w_hp1_wready;
    wire  [5:0]           w_hp1_bid;
    wire  [1:0]           w_hp1_bresp;
    wire                  w_hp1_bvalid;
    wire                  w_hp1_bready;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_led_d2_n = ~r_calib_sync[1];
    assign o_led_d3_n = r_failed_sync[1] ? r_blink : ~r_done_sync[1];
    assign o_led_d7_n = ~r_beat;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge w_clk_25) begin : BLINKERS
        if (!w_rst_n) begin
            r_beat_count  <= '0;
            r_beat        <= 1'b0;
            r_blink_count <= '0;
            r_blink       <= 1'b0;
        end
        else begin
            if (r_beat_count == HB'(HEARTBEAT_TICKS - 1)) begin
                r_beat_count <= '0;
                r_beat       <= ~r_beat;
            end
            else
                r_beat_count <= r_beat_count + 1'b1;
            if (r_blink_count == EB'(ERROR_TICKS - 1)) begin
                r_blink_count <= '0;
                r_blink       <= ~r_blink;
            end
            else
                r_blink_count <= r_blink_count + 1'b1;
        end
    end : BLINKERS

    always_ff @(posedge w_clk_25) begin : CONTROL_25
        if (!w_rst_n) begin
            r_mig_rst_n   <= 1'b0;
            r_calib_sync  <= '0;
            r_done_sync   <= '0;
            r_failed_sync <= '0;
        end
        else begin
            r_mig_rst_n   <= w_sw2_n;
            r_calib_sync  <= {r_calib_sync[0],  w_up};
            r_done_sync   <= {r_done_sync[0],   r_done};
            r_failed_sync <= {r_failed_sync[0], r_failed};
        end
    end : CONTROL_25

    always_ff @(posedge w_clk) begin : RESULTS
        if (!w_up) begin
            r_done   <= 1'b0;
            r_failed <= 1'b0;
            r_result <= '0;
        end
        else begin
            r_done   <= r_done | (w_done0 & w_done1);
            r_failed <= r_failed | w_err0 | w_err1;
            r_result <= w_gpio[5] ? w_res1 : w_res0;
        end
    end : RESULTS

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    qk7_clk_rst #(.APP_DIVIDE(17.5)) u_clk_rst     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and reset                        // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk_50           ( i_clk_50          ), // [I][1] 50 MHz oscillator
        .o_clk_25           ( w_clk_25          ), // [O][1] 25 MHz
        .o_clk_200          ( w_clk_200         ), // [O][1] 200 MHz
        .o_clk_app          ( w_clk             ), // [O][1] 57.14 MHz
        .o_clk_125          (                   ), // [O][1] Unused
        .o_locked           (                   ), // [O][1] Unused: o_rst_n covers it
        .o_rst_n            ( w_rst_n           )); // [O][1] Synchronous reset

    debounce #(.DEBOUNCE_TICKS(DEBOUNCE_TICKS), .RST_VALUE(1'b1)) u_debounce_sw2
    (   .i_clk(w_clk_25), .i_rst_n(w_rst_n), .i_raw(i_sw2_n), .o_clean(w_sw2_n));

    ss_hp0_probe #(.BASE(32'h0200_0000), .N(N)) u_probe0
    (   .i_clk(w_clk), .i_rst_n(w_up), .i_start(w_gpio[3]), .i_sel(w_gpio[2:0]),
        .o_res(w_res0), .o_done(w_done0), .o_err(w_err0),
        .o_araddr(w_hp0_araddr), .o_arid(w_hp0_arid), .o_arlen(w_hp0_arlen),
        .o_arsize(w_hp0_arsize), .o_arburst(w_hp0_arburst), .o_arvalid(w_hp0_arvalid),
        .i_arready(w_hp0_arready), .i_rdata(w_hp0_rdata), .i_rid(w_hp0_rid),
        .i_rresp(w_hp0_rresp), .i_rlast(w_hp0_rlast), .i_rvalid(w_hp0_rvalid),
        .o_rready(w_hp0_rready), .o_awaddr(w_hp0_awaddr), .o_awid(w_hp0_awid),
        .o_awlen(w_hp0_awlen), .o_awsize(w_hp0_awsize), .o_awburst(w_hp0_awburst),
        .o_awvalid(w_hp0_awvalid), .i_awready(w_hp0_awready), .o_wdata(w_hp0_wdata),
        .o_wid(w_hp0_wid), .o_wstrb(w_hp0_wstrb), .o_wlast(w_hp0_wlast),
        .o_wvalid(w_hp0_wvalid), .i_wready(w_hp0_wready), .i_bid(w_hp0_bid),
        .i_bresp(w_hp0_bresp), .i_bvalid(w_hp0_bvalid), .o_bready(w_hp0_bready));

    ss_hp0_probe #(.BASE(32'h0280_0000), .N(N)) u_probe1
    (   .i_clk(w_clk), .i_rst_n(w_up), .i_start(w_gpio[4]), .i_sel(w_gpio[2:0]),
        .o_res(w_res1), .o_done(w_done1), .o_err(w_err1),
        .o_araddr(w_hp1_araddr), .o_arid(w_hp1_arid), .o_arlen(w_hp1_arlen),
        .o_arsize(w_hp1_arsize), .o_arburst(w_hp1_arburst), .o_arvalid(w_hp1_arvalid),
        .i_arready(w_hp1_arready), .i_rdata(w_hp1_rdata), .i_rid(w_hp1_rid),
        .i_rresp(w_hp1_rresp), .i_rlast(w_hp1_rlast), .i_rvalid(w_hp1_rvalid),
        .o_rready(w_hp1_rready), .o_awaddr(w_hp1_awaddr), .o_awid(w_hp1_awid),
        .o_awlen(w_hp1_awlen), .o_awsize(w_hp1_awsize), .o_awburst(w_hp1_awburst),
        .o_awvalid(w_hp1_awvalid), .i_awready(w_hp1_awready), .o_wdata(w_hp1_wdata),
        .o_wid(w_hp1_wid), .o_wstrb(w_hp1_wstrb), .o_wlast(w_hp1_wlast),
        .o_wvalid(w_hp1_wvalid), .i_wready(w_hp1_wready), .i_bid(w_hp1_bid),
        .i_bresp(w_hp1_bresp), .i_bvalid(w_hp1_bvalid), .o_bready(w_hp1_bready));

    qk7_ddr3_hp u_port
    (   .i_aclk(w_clk),
        .i_hp0_araddr(w_hp0_araddr), .i_hp0_arid(w_hp0_arid), .i_hp0_arlen(w_hp0_arlen),
        .i_hp0_arsize(w_hp0_arsize), .i_hp0_arburst(w_hp0_arburst), .i_hp0_arvalid(w_hp0_arvalid),
        .o_hp0_arready(w_hp0_arready), .o_hp0_rdata(w_hp0_rdata), .o_hp0_rid(w_hp0_rid),
        .o_hp0_rresp(w_hp0_rresp), .o_hp0_rlast(w_hp0_rlast), .o_hp0_rvalid(w_hp0_rvalid),
        .i_hp0_rready(w_hp0_rready), .i_hp0_awaddr(w_hp0_awaddr), .i_hp0_awid(w_hp0_awid),
        .i_hp0_awlen(w_hp0_awlen), .i_hp0_awsize(w_hp0_awsize), .i_hp0_awburst(w_hp0_awburst),
        .i_hp0_awvalid(w_hp0_awvalid), .o_hp0_awready(w_hp0_awready), .i_hp0_wdata(w_hp0_wdata),
        .i_hp0_wid(w_hp0_wid), .i_hp0_wstrb(w_hp0_wstrb), .i_hp0_wlast(w_hp0_wlast),
        .i_hp0_wvalid(w_hp0_wvalid), .o_hp0_wready(w_hp0_wready), .o_hp0_bid(w_hp0_bid),
        .o_hp0_bresp(w_hp0_bresp), .o_hp0_bvalid(w_hp0_bvalid), .i_hp0_bready(w_hp0_bready),
        .i_hp1_araddr(w_hp1_araddr), .i_hp1_arid(w_hp1_arid), .i_hp1_arlen(w_hp1_arlen),
        .i_hp1_arsize(w_hp1_arsize), .i_hp1_arburst(w_hp1_arburst), .i_hp1_arvalid(w_hp1_arvalid),
        .o_hp1_arready(w_hp1_arready), .o_hp1_rdata(w_hp1_rdata), .o_hp1_rid(w_hp1_rid),
        .o_hp1_rresp(w_hp1_rresp), .o_hp1_rlast(w_hp1_rlast), .o_hp1_rvalid(w_hp1_rvalid),
        .i_hp1_rready(w_hp1_rready), .i_hp1_awaddr(w_hp1_awaddr), .i_hp1_awid(w_hp1_awid),
        .i_hp1_awlen(w_hp1_awlen), .i_hp1_awsize(w_hp1_awsize), .i_hp1_awburst(w_hp1_awburst),
        .i_hp1_awvalid(w_hp1_awvalid), .o_hp1_awready(w_hp1_awready), .i_hp1_wdata(w_hp1_wdata),
        .i_hp1_wid(w_hp1_wid), .i_hp1_wstrb(w_hp1_wstrb), .i_hp1_wlast(w_hp1_wlast),
        .i_hp1_wvalid(w_hp1_wvalid), .o_hp1_wready(w_hp1_wready), .o_hp1_bid(w_hp1_bid),
        .o_hp1_bresp(w_hp1_bresp), .o_hp1_bvalid(w_hp1_bvalid), .i_hp1_bready(w_hp1_bready),
        // No third port
        .i_hp2_araddr(32'd0), .i_hp2_arid(6'd0), .i_hp2_arlen(4'd0),
        .i_hp2_arsize(2'b11), .i_hp2_arburst(2'b01), .i_hp2_arvalid(1'b0),
        .o_hp2_arready(), .o_hp2_rdata(), .o_hp2_rid(), .o_hp2_rresp(), .o_hp2_rlast(),
        .o_hp2_rvalid(), .i_hp2_rready(1'b1), .i_hp2_awaddr(32'd0), .i_hp2_awid(6'd0),
        .i_hp2_awlen(4'd0), .i_hp2_awsize(2'b11), .i_hp2_awburst(2'b01), .i_hp2_awvalid(1'b0),
        .o_hp2_awready(), .i_hp2_wdata(64'd0), .i_hp2_wid(6'd0), .i_hp2_wstrb(8'd0),
        .i_hp2_wlast(1'b0), .i_hp2_wvalid(1'b0), .o_hp2_wready(), .o_hp2_bid(),
        .o_hp2_bresp(), .o_hp2_bvalid(), .i_hp2_bready(1'b1),
        .o_fclk_resetn(w_up), .i_gpio(r_result), .o_gpio(w_gpio),
        .i_clk_200(w_clk_200), .i_mig_rst_n(r_mig_rst_n), .o_err(w_port_err),
        .ddr3_dq(ddr3_dq), .ddr3_dqs_p(ddr3_dqs_p), .ddr3_dqs_n(ddr3_dqs_n),
        .ddr3_addr(ddr3_addr), .ddr3_ba(ddr3_ba), .ddr3_ras_n(ddr3_ras_n),
        .ddr3_cas_n(ddr3_cas_n), .ddr3_we_n(ddr3_we_n), .ddr3_reset_n(ddr3_reset_n),
        .ddr3_ck_p(ddr3_ck_p), .ddr3_ck_n(ddr3_ck_n), .ddr3_cke(ddr3_cke),
        .ddr3_dm(ddr3_dm), .ddr3_odt(ddr3_odt));

    wire w_unused = &{1'b0, i_sw3_n, w_port_err, w_gpio[63:6]};

endmodule : hp_probe_top
`default_nettype wire
