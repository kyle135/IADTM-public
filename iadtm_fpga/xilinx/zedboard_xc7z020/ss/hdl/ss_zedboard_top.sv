//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_zedboard_top.sv
//  Module:      ss_zedboard_top
//  Description:
//      The Saturn on the ZedBoard (Saturn Gate 3 step 4): the 57.23 MHz fabric clock
//      (an MMCM from the 100 MHz GCLK, decision D7), the PS7 for its DDR (S_AXI_HP0) and
//      the core (hdl/ss_zed_core.sv). `make program` runs ps7_init, writes the BIOS into
//      the DDR, loads the bitstream and runs ps7_post_config; the PS then releases the
//      fabric (FCLK_RESET0_N) and both SH-2s start from the BIOS.
//
//      The picture is on the VGA port, 4 bits a colour (Gate 5). No sound or pad yet
//      (Gates 7 and 10). What can be seen besides:
//        LD0  the DDR has answered with an error or not at all (sticky)
//        LD1  the PS has released the fabric and the MMCM has locked
//        LD2  the master SH-2 has left the reset vector (PC outside the first 1 KB)
//        LD3  the slave SH-2 has run (its PC has changed)
//        LD4  352-dot mode (CKCHG)
//        LD7  blinks (the clock runs)
//      BTNC is the console's reset button.
//      `make read` (xsdb) reads more through the PS GPIO's EMIO pins: EMIO 1:0 from the
//      PS pick what EMIO 63:0 show:
//        0  {slave PC, master PC}         1  {i_ce_sys count, status}
//        2  {clocks since reset, status}  3  {frames, the last frame's CRC-32}
//      status = {24'd0, LD7..LD0}.
//  Date:        2026-12-16
//---------------------------------------------------------------------------------------
`default_nettype none
module ss_zedboard_top
(   input  wire          i_clk_100,             // 100 MHz GCLK
    input  wire          i_btnc,                // BTNC: the console's reset button
    output logic [7:0]   o_led,                 // LD7-LD0
    output logic [3:0]   o_vga_r,               // VGA
    output logic [3:0]   o_vga_g,
    output logic [3:0]   o_vga_b,
    output logic         o_vga_hs,
    output logic         o_vga_vs
);
    // Clock: 57.23 MHz from the 100 MHz GCLK (VCO 1137.5 MHz / 19.875)
    wire                 w_clk;
    wire                 w_locked;
`ifdef XILINX_VIVADO
    wire                 w_fb, w_clk_unbuf;
    MMCME2_BASE #(
        .CLKIN1_PERIOD    ( 10.0   ),
        .CLKFBOUT_MULT_F  ( 11.375 ),
        .DIVCLK_DIVIDE    ( 1      ),
        .CLKOUT0_DIVIDE_F ( 19.875 )
    ) u_mmcm (
        .CLKIN1   ( i_clk_100   ), .CLKFBIN  ( w_fb ), .CLKFBOUT ( w_fb ),
        .CLKOUT0  ( w_clk_unbuf ), .LOCKED   ( w_locked ),
        .RST      ( 1'b0 ), .PWRDWN ( 1'b0 ),
        .CLKOUT0B (), .CLKOUT1 (), .CLKOUT1B (), .CLKOUT2 (), .CLKOUT2B (), .CLKOUT3 (),
        .CLKOUT3B (), .CLKOUT4 (), .CLKOUT5 (), .CLKOUT6 (), .CLKFBOUTB ());
    BUFG u_bufg ( .I ( w_clk_unbuf ), .O ( w_clk ) );
`else
    assign w_clk    = i_clk_100;
    assign w_locked = 1'b1;
`endif

    // AXI
    logic [31:0] araddr, awaddr;
    logic [5:0]  arid, rid, awid, wid, bid;
    logic [3:0]  arlen, awlen;
    logic [1:0]  arsize, arburst, rresp, awsize, awburst, bresp;
    logic        arvalid, arready, rlast, rvalid, rready, awvalid, awready;
    logic [63:0] rdata, wdata;
    logic [7:0]  wstrb;
    logic        wlast, wvalid, wready, bvalid, bready;
    logic        w_fclk_resetn;
    logic [63:0] r_res, w_gpio;

    zedboard_ps7_hp0 u_ps7 (
        .i_aclk(w_clk),
        .i_araddr(araddr), .i_arid(arid), .i_arlen(arlen), .i_arsize(arsize),
        .i_arburst(arburst), .i_arvalid(arvalid), .o_arready(arready),
        .o_rdata(rdata), .o_rid(rid), .o_rresp(rresp), .o_rlast(rlast),
        .o_rvalid(rvalid), .i_rready(rready),
        .i_awaddr(awaddr), .i_awid(awid), .i_awlen(awlen), .i_awsize(awsize),
        .i_awburst(awburst), .i_awvalid(awvalid), .o_awready(awready),
        .i_wdata(wdata), .i_wid(wid), .i_wstrb(wstrb), .i_wlast(wlast),
        .i_wvalid(wvalid), .o_wready(wready),
        .o_bid(bid), .o_bresp(bresp), .o_bvalid(bvalid), .i_bready(bready),
        .o_fclk_resetn(w_fclk_resetn), .i_gpio(r_res), .o_gpio(w_gpio));

    // Reset: the MMCM locked and the PS's FCLK_RESET0_N, both synchronised. The
    // button and the EMIO select are synchronised too.
    /* verilator lint_off PROCASSINIT */
    logic [2:0]  r_rs = '0;
    logic [2:0]  r_btn = '0;
    logic [1:0]  r_g_s [2];
    logic [25:0] r_blink = '0;
    /* verilator lint_on PROCASSINIT */
    always_ff @(posedge w_clk) begin
        r_rs     <= {r_rs[1:0], w_locked && w_fclk_resetn};
        r_btn    <= {r_btn[1:0], i_btnc};
        r_g_s[0] <= w_gpio[1:0];
        r_g_s[1] <= r_g_s[0];
        r_blink  <= r_blink + 26'd1;
    end

    logic        w_ddr_err, w_clk352;
    logic [31:0] w_m_pc, w_s_pc, w_ce_count, w_crc, w_frames;
    logic [1:0]  w_owner;
    ss_zed_core u_core (
        .i_clk(w_clk), .i_rst_n(r_rs[2]), .i_pad1(16'h0), .i_reset_btn(r_btn[2]),
        .o_ddr_err(w_ddr_err), .o_clk352(w_clk352), .o_m_pc(w_m_pc), .o_s_pc(w_s_pc),
        .o_bus_owner(w_owner), .o_ce_count(w_ce_count),
        .o_crc(w_crc), .o_frames(w_frames), .o_vga_r(o_vga_r), .o_vga_g(o_vga_g),
        .o_vga_b(o_vga_b), .o_vga_hs(o_vga_hs), .o_vga_vs(o_vga_vs),
        .o_araddr(araddr), .o_arid(arid), .o_arlen(arlen), .o_arsize(arsize),
        .o_arburst(arburst), .o_arvalid(arvalid), .i_arready(arready), .i_rdata(rdata),
        .i_rid(rid), .i_rresp(rresp), .i_rlast(rlast), .i_rvalid(rvalid),
        .o_rready(rready), .o_awaddr(awaddr), .o_awid(awid), .o_awlen(awlen),
        .o_awsize(awsize), .o_awburst(awburst), .o_awvalid(awvalid),
        .i_awready(awready), .o_wdata(wdata), .o_wid(wid), .o_wstrb(wstrb),
        .o_wlast(wlast), .o_wvalid(wvalid), .i_wready(wready), .i_bid(bid),
        .i_bresp(bresp), .i_bvalid(bvalid), .o_bready(bready));

    // Progress: the master past the reset vector; the slave's PC has changed
    logic        r_m_ran, r_s_ran;
    logic [31:0] r_s_pc0, r_clocks;
    always_ff @(posedge w_clk) begin
        if (!r_rs[2]) begin
            r_m_ran <= 1'b0; r_s_ran <= 1'b0; r_s_pc0 <= w_s_pc; r_clocks <= '0;
        end else begin
            r_clocks <= r_clocks + 32'd1;
            if (w_m_pc[31:10] != 22'd0) r_m_ran <= 1'b1;
            if (w_s_pc != r_s_pc0)      r_s_ran <= 1'b1;
        end
    end

    logic [7:0] w_status;
    assign w_status = {r_blink[25], 2'd0, w_clk352, r_s_ran, r_m_ran, r_rs[2], w_ddr_err};

    always_ff @(posedge w_clk) begin
        o_led <= w_status;
        case (r_g_s[1])
            2'd0:    r_res <= {w_s_pc, w_m_pc};
            2'd1:    r_res <= {w_ce_count, 24'd0, w_status};
            2'd2:    r_res <= {r_clocks, 24'd0, w_status};
            default: r_res <= {w_frames, w_crc};
        endcase
    end

    wire unused = &{1'b0, w_gpio[63:2], w_owner};
endmodule
`default_nettype wire
