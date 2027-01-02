//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ss_qk7_fast_models.sv
//  Description:
//      For simulation only: stand-ins, port for port, for what surrounds the console in
//      ss_qk7_top, so that it runs for many seconds of its time (Saturn Gate 10 step 7,
//      ss_qk7_bios_tb.sv). One clock: i_clk_50 is the console's.
//        qk7_ddr3_hp    one memory of 16 MB from 0200_0000h behind the three ports. RLAT
//                       clocks from a read's address to its first beat, then a beat a clock,
//                       up to eight reads on their way; a write's answer after WLAT. gpio
//                       stands for what JTAG writes. The ports don't wait for each other
//        ss_qk7_card    no loader and no saves (start with gpio[9]); the disc is the file
//                       +DISC, a byte every BYTE clocks after ACCESS, about the card's rate
//        the rest       the controllers, the picture's and the sound's last steps: nothing
//      The real ones are tested with the same top by top_sim, save_sim and card_sim.
//  Date:        2027-01-01
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module qk7_console_clk
#(
    parameter real        MULT        = 20.0,
    parameter int         DIV         = 1,
    parameter real        OUT_DIV     = 20.0,
    parameter real        SIM_HALF_NS = 10.0
)
(   input  wire           i_clk_50,
    output wire           o_clk,
    output wire           o_locked
);
    assign o_clk = i_clk_50;
    assign o_locked = 1'b1;
endmodule

module qk7_clk_rst
#(
    parameter real        APP_DIVIDE = 17.5
)  (
    input  wire           i_clk_50,
    output wire           o_clk_25,
    output wire           o_clk_200,
    output wire           o_clk_app,
    output wire           o_clk_125,
    output wire           o_locked,
    output wire           o_rst_n
);
    assign {o_clk_25, o_clk_200, o_clk_app, o_clk_125} = '0;
    assign {o_locked, o_rst_n} = '1;
endmodule

module ss_qk7_card
#(  parameter logic [31:0] SAVE_ADR  = 32'h0230_0000,
    parameter int          HALF_SLOW = 100,
    parameter int          HALF_FAST = 4,
    parameter int          QUIET     = 25
)
(   input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_run,
    input  wire           i_no_card,
    output wire           o_cs,
    output wire           o_sclk,
    output wire           o_mosi,
    input  wire           i_miso,
    output wire           o_we,
    output wire  [31:0]   o_wadr,
    output wire  [7:0]    o_wdat,
    output wire           o_ld_busy,
    output wire           o_ld_loaded,
    output wire           o_ld_none,
    output wire           o_ld_wrong,
    output wire           o_ld_err,
    output wire  [2:0]    o_ld_err_code,
    output wire  [13:0]   o_bk_adr,
    output wire           o_bk_we,
    output wire  [15:0]   o_bk_wdat,
    input  wire  [15:0]   i_bk_rdat,
    input  wire           i_bk_dirty,
    output wire           o_bk_clean,
    output wire  [7:0]    o_sv_nblk,
    output wire           o_sv_pend,
    output wire           o_sv_busy,
    output wire           o_sv_err,
    output wire  [7:0]    o_sv_count,
    output wire           o_disc_present,
    input  wire           i_disc_rst_n,
    input  wire           i_disc_req,
    input  wire           i_disc_hdr,
    input  wire  [19:0]   i_disc_lba,
    output wire           o_disc_valid,
    output wire  [7:0]    o_disc_data,
    output wire           o_disc_busy,
    output wire           o_disc_err
);
    localparam int ACCESS = 20_000, BYTE = 64;
    assign {o_cs, o_sclk, o_mosi} = 3'b100;
    assign {o_we, o_wadr, o_wdat, o_ld_busy, o_ld_loaded, o_ld_none, o_ld_wrong, o_ld_err, o_ld_err_code} = '0;
    assign {o_bk_adr, o_bk_we, o_bk_wdat, o_bk_clean, o_sv_nblk, o_sv_pend, o_sv_busy, o_sv_err, o_sv_count} = '0;
    int          fd = 0, n_left = 0, n_gap = 0, n_at = 0;
    logic [7:0]  buff [2352];
    logic        r_present = 1'b0, r_valid = 1'b0, r_busy = 1'b0;
    logic [7:0]  r_data = '0;
    string       name;
    initial if ($value$plusargs("DISC=%s", name)) begin
        fd = $fopen(name, "rb");
        if (fd == 0) $fatal(1, "ss_qk7_card: no %s", name);
    end
    always @(posedge i_clk) begin
        r_valid   <= 1'b0;
        r_present <= i_rst_n && i_disc_rst_n;       // A card without a disc on it has no header
        if (!i_disc_rst_n) begin r_busy <= 1'b0; n_left = 0; end
        else if (i_disc_req) begin
            r_busy <= 1'b1;
            n_left = i_disc_hdr ? 512 : 2352; n_gap = ACCESS; n_at = 0;
            foreach (buff[i]) buff[i] = '0;
            if (fd != 0) begin
                void'($fseek(fd, i_disc_hdr ? 0 : 512 + 2560 * int'(i_disc_lba), 0));
                void'($fread(buff, fd));
            end
        end
        else if (r_busy) begin
            if (n_gap != 0) n_gap--;
            else if (n_left == 0) r_busy <= 1'b0;
            else begin r_valid <= 1'b1; r_data <= buff[n_at]; n_at++; n_left--; n_gap = BYTE - 1; end
        end
    end
    assign {o_disc_present, o_disc_valid, o_disc_data, o_disc_busy, o_disc_err} = {r_present, r_valid, r_data, r_busy, 1'b0};
endmodule

module qk7_ddr3_hp
#(  parameter bit HP2 = 1'b0
)
(
    input  wire           i_aclk,
    input  wire  [31:0]   i_hp0_araddr,
    input  wire  [5:0]    i_hp0_arid,
    input  wire  [3:0]    i_hp0_arlen,
    input  wire  [1:0]    i_hp0_arsize,
    input  wire  [1:0]    i_hp0_arburst,
    input  wire           i_hp0_arvalid,
    output wire           o_hp0_arready,
    output wire  [63:0]   o_hp0_rdata,
    output wire  [5:0]    o_hp0_rid,
    output wire  [1:0]    o_hp0_rresp,
    output wire           o_hp0_rlast,
    output wire           o_hp0_rvalid,
    input  wire           i_hp0_rready,
    input  wire  [31:0]   i_hp0_awaddr,
    input  wire  [5:0]    i_hp0_awid,
    input  wire  [3:0]    i_hp0_awlen,
    input  wire  [1:0]    i_hp0_awsize,
    input  wire  [1:0]    i_hp0_awburst,
    input  wire           i_hp0_awvalid,
    output wire           o_hp0_awready,
    input  wire  [63:0]   i_hp0_wdata,
    input  wire  [5:0]    i_hp0_wid,
    input  wire  [7:0]    i_hp0_wstrb,
    input  wire           i_hp0_wlast,
    input  wire           i_hp0_wvalid,
    output wire           o_hp0_wready,
    output wire  [5:0]    o_hp0_bid,
    output wire  [1:0]    o_hp0_bresp,
    output wire           o_hp0_bvalid,
    input  wire           i_hp0_bready,
    input  wire  [31:0]   i_hp1_araddr,
    input  wire  [5:0]    i_hp1_arid,
    input  wire  [3:0]    i_hp1_arlen,
    input  wire  [1:0]    i_hp1_arsize,
    input  wire  [1:0]    i_hp1_arburst,
    input  wire           i_hp1_arvalid,
    output wire           o_hp1_arready,
    output wire  [63:0]   o_hp1_rdata,
    output wire  [5:0]    o_hp1_rid,
    output wire  [1:0]    o_hp1_rresp,
    output wire           o_hp1_rlast,
    output wire           o_hp1_rvalid,
    input  wire           i_hp1_rready,
    input  wire  [31:0]   i_hp1_awaddr,
    input  wire  [5:0]    i_hp1_awid,
    input  wire  [3:0]    i_hp1_awlen,
    input  wire  [1:0]    i_hp1_awsize,
    input  wire  [1:0]    i_hp1_awburst,
    input  wire           i_hp1_awvalid,
    output wire           o_hp1_awready,
    input  wire  [63:0]   i_hp1_wdata,
    input  wire  [5:0]    i_hp1_wid,
    input  wire  [7:0]    i_hp1_wstrb,
    input  wire           i_hp1_wlast,
    input  wire           i_hp1_wvalid,
    output wire           o_hp1_wready,
    output wire  [5:0]    o_hp1_bid,
    output wire  [1:0]    o_hp1_bresp,
    output wire           o_hp1_bvalid,
    input  wire           i_hp1_bready,
    input  wire  [31:0]   i_hp2_araddr,
    input  wire  [5:0]    i_hp2_arid,
    input  wire  [3:0]    i_hp2_arlen,
    input  wire  [1:0]    i_hp2_arsize,
    input  wire  [1:0]    i_hp2_arburst,
    input  wire           i_hp2_arvalid,
    output wire           o_hp2_arready,
    output wire  [63:0]   o_hp2_rdata,
    output wire  [5:0]    o_hp2_rid,
    output wire  [1:0]    o_hp2_rresp,
    output wire           o_hp2_rlast,
    output wire           o_hp2_rvalid,
    input  wire           i_hp2_rready,
    input  wire  [31:0]   i_hp2_awaddr,
    input  wire  [5:0]    i_hp2_awid,
    input  wire  [3:0]    i_hp2_awlen,
    input  wire  [1:0]    i_hp2_awsize,
    input  wire  [1:0]    i_hp2_awburst,
    input  wire           i_hp2_awvalid,
    output wire           o_hp2_awready,
    input  wire  [63:0]   i_hp2_wdata,
    input  wire  [5:0]    i_hp2_wid,
    input  wire  [7:0]    i_hp2_wstrb,
    input  wire           i_hp2_wlast,
    input  wire           i_hp2_wvalid,
    output wire           o_hp2_wready,
    output wire  [5:0]    o_hp2_bid,
    output wire  [1:0]    o_hp2_bresp,
    output wire           o_hp2_bvalid,
    input  wire           i_hp2_bready,
    output wire           o_fclk_resetn,
    input  wire  [63:0]   i_gpio,
    output wire  [63:0]   o_gpio,
    input  wire           i_clk_200,
    input  wire           i_mig_rst_n,
    output wire           o_err,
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
    logic [63:0] mem [1 << 21];
    logic [63:0] gpio = '0;
    int          n_bad = 0;                     // Outside it, or what the ports don't do
    assign o_gpio = gpio;
    assign {o_fclk_resetn, o_err} = 2'b10;
    initial foreach (mem[i]) mem[i] = '0;
    longint now = 0;
    always @(posedge i_aclk) now <= now + 1;

    fast_port u_p0 (.clk(i_aclk), .now(now), .araddr(i_hp0_araddr), .arid(i_hp0_arid), .arlen(i_hp0_arlen), .arvalid(i_hp0_arvalid), .arready(o_hp0_arready),
        .rdata(o_hp0_rdata), .rid(o_hp0_rid), .rlast(o_hp0_rlast), .rvalid(o_hp0_rvalid), .rready(i_hp0_rready),
        .awaddr(i_hp0_awaddr), .awid(i_hp0_awid), .awvalid(i_hp0_awvalid), .awready(o_hp0_awready), .wdata(i_hp0_wdata), .wstrb(i_hp0_wstrb), .wlast(i_hp0_wlast),
        .wvalid(i_hp0_wvalid), .wready(o_hp0_wready), .bid(o_hp0_bid), .bvalid(o_hp0_bvalid), .bready(i_hp0_bready));
    assign {o_hp0_rresp, o_hp0_bresp} = '0;

    fast_port u_p1 (.clk(i_aclk), .now(now), .araddr(i_hp1_araddr), .arid(i_hp1_arid), .arlen(i_hp1_arlen), .arvalid(i_hp1_arvalid), .arready(o_hp1_arready),
        .rdata(o_hp1_rdata), .rid(o_hp1_rid), .rlast(o_hp1_rlast), .rvalid(o_hp1_rvalid), .rready(i_hp1_rready),
        .awaddr(i_hp1_awaddr), .awid(i_hp1_awid), .awvalid(i_hp1_awvalid), .awready(o_hp1_awready), .wdata(i_hp1_wdata), .wstrb(i_hp1_wstrb), .wlast(i_hp1_wlast),
        .wvalid(i_hp1_wvalid), .wready(o_hp1_wready), .bid(o_hp1_bid), .bvalid(o_hp1_bvalid), .bready(i_hp1_bready));
    assign {o_hp1_rresp, o_hp1_bresp} = '0;

    fast_port u_p2 (.clk(i_aclk), .now(now), .araddr(i_hp2_araddr), .arid(i_hp2_arid), .arlen(i_hp2_arlen), .arvalid(i_hp2_arvalid), .arready(o_hp2_arready),
        .rdata(o_hp2_rdata), .rid(o_hp2_rid), .rlast(o_hp2_rlast), .rvalid(o_hp2_rvalid), .rready(i_hp2_rready),
        .awaddr(i_hp2_awaddr), .awid(i_hp2_awid), .awvalid(i_hp2_awvalid), .awready(o_hp2_awready), .wdata(i_hp2_wdata), .wstrb(i_hp2_wstrb), .wlast(i_hp2_wlast),
        .wvalid(i_hp2_wvalid), .wready(o_hp2_wready), .bid(o_hp2_bid), .bvalid(o_hp2_bvalid), .bready(i_hp2_bready));
    assign {o_hp2_rresp, o_hp2_bresp} = '0;
endmodule

// One port of the memory above it. A beat is read when it leaves; a write goes in with its beat
module fast_port (
    input  wire         clk, input  longint     now,
    input  wire  [31:0] araddr, input  wire [5:0] arid, input wire [3:0] arlen, input wire arvalid, output wire arready,
    output logic [63:0] rdata, output logic [5:0] rid, output logic rlast, output logic rvalid, input wire rready,
    input  wire  [31:0] awaddr, input  wire [5:0] awid, input wire awvalid, output wire awready,
    input  wire  [63:0] wdata, input  wire [7:0] wstrb, input wire wlast, input wire wvalid, output wire wready,
    output logic [5:0]  bid, output wire bvalid, input wire bready
);
    localparam int RLAT = 14, WLAT = 8;
    logic [31:0] q_a [8];
    logic [3:0]  q_l [8];
    logic [5:0]  q_id [8];
    longint      q_t [8];
    logic [2:0]  q_in = '0, q_out = '0;
    logic [3:0]  q_n = '0, beat = '0;
    logic [31:0] wa = '0;
    logic        w_open = 1'b0, b_due = 1'b0;
    longint      b_t = 0;
    initial {rdata, rid, rlast, rvalid, bid} = '0;
    assign arready = !q_n[3];
    assign awready = !w_open && !b_due;
    assign wready  = w_open;
    assign bvalid  = b_due && now >= b_t;
    wire   take    = q_n != 0 && now >= q_t[q_out] && (!rvalid || rready);
    wire   put     = arvalid && arready;
    always @(posedge clk) begin
        if (rvalid && rready) rvalid <= 1'b0;
        if (take) begin
            rvalid <= 1'b1; rid <= q_id[q_out]; rlast <= beat == q_l[q_out];
            rdata  <= qk7_ddr3_hp.mem[21'((q_a[q_out] - 32'h0200_0000) >> 3) + 21'(beat)];
            beat   <= beat == q_l[q_out] ? 4'd0 : beat + 4'd1;
            if (beat == q_l[q_out]) q_out <= q_out + 3'd1;
        end
        q_n <= q_n + 4'(put) - 4'(take && beat == q_l[q_out]);
        if (put) begin
            q_a[q_in] <= araddr; q_l[q_in] <= arlen; q_id[q_in] <= arid; q_t[q_in] <= now + RLAT - 1;
            q_in <= q_in + 3'd1;
            if (araddr < 32'h0200_0000 || araddr > 32'h02FF_FF80) qk7_ddr3_hp.n_bad++;
        end
        if (awvalid && awready) begin
            wa <= awaddr; bid <= awid; w_open <= 1'b1;
            if (awaddr < 32'h0200_0000 || awaddr > 32'h02FF_FF80) qk7_ddr3_hp.n_bad++;
        end
        if (wvalid && wready) begin
            for (int i = 0; i < 8; i++) if (wstrb[i]) qk7_ddr3_hp.mem[21'((wa - 32'h0200_0000) >> 3)][8 * i +: 8] <= wdata[8 * i +: 8];
            wa <= wa + 32'd8;
            if (wlast) begin w_open <= 1'b0; b_due <= 1'b1; b_t <= now + WLAT; end
        end
        if (bvalid && bready) b_due <= 1'b0;
    end
endmodule

module zedboard_usb_pad
#(
    parameter int         MS_CYCLES   = 48_000,
    parameter int         CONNECT_MS  = 100,
    parameter int         RESET_MS    = 20,
    parameter int         RECOVER_MS  = 20,
    parameter int         POLL_MAX_MS = 8,
    parameter int         CLK_IN_MHZ  = 100
)  (
    input  wire           i_clk_100,
    input  wire           i_clk,
    inout  wire           io_usb1_dp,
    inout  wire           io_usb1_dn,
    inout  wire           io_usb2_dp,
    inout  wire           io_usb2_dn,
    output wire  [11:0]   o_pad1,
    output wire  [11:0]   o_pad2,
    output wire  [1:0]    o_present,
    output wire  [11:0]   o_p1,
    output wire  [11:0]   o_p2,
    output wire           o_two,
    output wire  [31:0]   o_sticks
);
    assign {o_pad1, o_pad2, o_present, o_p1, o_p2, o_two, o_sticks} = '0;
endmodule

module qk7_line_scaler
#(
    parameter int         H_TOTAL  = 800,
    parameter int         V_TOTAL  = 526,
    parameter int         V_OFFSET = 36,
    parameter int         SLACK    = 2
)
(
    input  wire           i_clk,
    input  wire           i_rst_n,
    input  wire           i_ce,
    input  wire           i_de,
    input  wire           i_hsync,
    input  wire           i_vsync,
    input  wire  [23:0]   i_rgb,
    input  wire           i_pclk,
    input  wire           i_prst_n,
    output logic [23:0]   o_rgb,
    output wire           o_hsync,
    output wire           o_vsync,
    output wire           o_de,
    output logic          o_resync
);
    assign {o_hsync, o_vsync, o_de} = 3'b110;
    initial {o_rgb, o_resync} = '0;
endmodule

module qk7_dvi_out
(
    input  wire           i_clk,
    input  wire           i_clk_5x,
    input  wire           i_rst_n,
    input  wire  [23:0]   i_rgb,
    input  wire           i_hsync,
    input  wire           i_vsync,
    input  wire           i_de,
    output wire           o_tmds_clk_p,
    output wire           o_tmds_clk_n,
    output wire  [2:0]    o_tmds_d_p,
    output wire  [2:0]    o_tmds_d_n
);
    assign {o_tmds_clk_p, o_tmds_clk_n, o_tmds_d_p, o_tmds_d_n} = '0;
endmodule

module adau1761_out
#(
    parameter int        WAIT_CLKS = 262144,
    parameter int        SCL_DIV   = 128,
    parameter logic [6:0] I2C_ADDR = 7'h3B,
    parameter int        FRAME_CLKS = 512,
    parameter bit        PLL_ENA   = 1'b0,
    parameter int        PLL_X     = 1,
    parameter int        PLL_R     = 4,
    parameter int        PLL_N     = 100,
    parameter int        PLL_M     = 487,
    parameter int        HP_VOL    = 0,
    parameter bit        AVERAGE   = 1'b1
) (
    input  wire              i_clk,
    input  wire              i_rst_n,
    input  wire signed [15:0] i_left,
    input  wire signed [15:0] i_right,
    output logic             o_bclk,
    output logic             o_lrclk,
    output logic             o_sdata,
    output wire              o_scl_oen,
    input  wire              i_scl,
    output wire              o_sda_oen,
    input  wire              i_sda,
    output logic             o_ready,
    output logic             o_error
);
    assign {o_scl_oen, o_sda_oen} = '1;
    initial {o_bclk, o_lrclk, o_sdata, o_ready, o_error} = '0;
endmodule
`default_nettype wire
