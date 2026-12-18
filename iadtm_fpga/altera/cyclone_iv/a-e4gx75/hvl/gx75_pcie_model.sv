//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        gx75_pcie_model.sv
//  Modules:     gx75_pcie, gx75_gxb_reconfig, gx75_avmm_host (simulation only)
//
//  Description:
//      Stand-ins for the A-E4GX's generated PCIe IP, for its bench in Verilator
//      (VER-068):
//
//      gx75_pcie: the Platform Designer system that `make pcie-ip` generates from
//        ip/pcie_avmm/gx75_pcie.tcl (the Cyclone IV GX hard IP, completer-only, and an
//        Avalon-MM bridge per BAR). Same ports. The host's memory requests appear as
//        they would leave the bridges: a 64-bit Avalon-MM master per BAR (bar0_m 16
//        address bits, bar2_m 28; byte addresses, no bursts), driven by a
//        gx75_avmm_host each (u_bar0, u_bar2). The bench calls write_q(), read_q()
//        and read_burst() here: requests go out in the order the host sent them, as
//        the hard IP has one RX master, one a clock, each to its BAR's bridge as soon as
//        that bridge can take it (a request on the bus and one waiting), so a request to
//        one BAR can pass a request still held at the other. Reads may be pipelined up
//        to the bridges' MAX_PENDING_RESPONSES (4 and 8). core_clk runs
//        at 125 MHz once refclk toggles. core_reset_n releases LINK_CYCLES core
//        clocks after PERST# is high and the transceiver reconfiguration block has
//        finished its power-up offset cancellation (busy high, then low), as the hard
//        IP waits for it (later busy periods, the analog writes, do not reset it);
//        link_reset() takes it low again (a link down). test_out[4:0] reads 0x0F
//        (L0) while the link is up. The PIPE, transceiver and simulation-clock ports
//        are idle.
//
//      gx75_gxb_reconfig: the ALTGX_RECONFIG clearbox (ip/pcie_avmm/gx75_gxb_reconfig.v,
//        which needs Altera's cycloneiv_lcell_comb and alt_cal_c3gxb). Offset
//        cancellation keeps busy high for OC_CYCLES reconfig clocks after
//        offset_cancellation_reset falls. write_all stores tx_vodctrl and tx_preemp
//        (all four channels) after WR_CYCLES of busy; read returns the stored values on
//        tx_vodctrl_out/tx_preemp_out with a one-cycle data_valid after RD_CYCLES. The
//        _out ports also take the values a write_all stores, as gx75_gxb_analog's
//        status describes them ("the values last written, or last read back").
//        The stored values start at the generated settings (VOD 4, pre-emphasis 1)
//        and return to them on restore_generated(), as a link down does on the board
//        (HW-030). A request while busy is reported (the block ignores it).
//        reconfig_mode_sel must be 3'b000 (PMA analog controls).
//
//      gx75_avmm_host: one BAR bridge's Avalon-MM master, fed by gx75_pcie. THROTTLE
//        (0-100) inserts idle cycles between commands. readdatavalid with no read
//        outstanding is reported.
//
//      Failures print "[FAIL] ..." and count in each instance's `errors`.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module gx75_avmm_host
#(  parameter int    AW          = 16,          // Byte-address bits
    parameter int    MAX_PENDING = 4,           // Reads in flight
    parameter string NAME        = "bar")
(   input  wire          clk,
    input  wire          rst_n,
    input  wire          waitrequest,
    input  wire [63:0]   readdata,
    input  wire          readdatavalid,
    output logic [AW-1:0] address = '0,
    output logic         read = 1'b0,
    output logic         write = 1'b0,
    output logic [63:0]  writedata = '0,
    output logic [7:0]   byteenable = '0);
    int          errors   = 0;
    int          THROTTLE = 0;
    int          n_reads  = 0, n_writes = 0;
    // Command queue
    bit          q_wr [$];
    logic [AW-1:0] q_addr [$];
    logic [63:0] q_data [$];
    logic [7:0]  q_be [$];
    int          q_id [$];
    int          pend [$];                      // Ids of reads in flight, in order
    logic [63:0] rdata [int];                   // Returned read data, by id

    function automatic void fail(input string msg);
        errors++;
        $display("[FAIL] %s: %s (t=%0t)", NAME, msg, $time);
    endfunction

    // gx75_pcie's RX master hands requests over one at a time; this queue holds at
    // most one besides the one on the bus, like the Avalon-MM bridge's pipeline.
    function automatic bit can_take();
        return q_wr.size() == 0;
    endfunction
    function automatic void push(input bit wr, input logic [AW-1:0] a, input logic [63:0] d,
                                 input logic [7:0] be, input int id);
        q_wr.push_back(wr); q_addr.push_back(a); q_data.push_back(d); q_be.push_back(be);
        q_id.push_back(id);
    endfunction
    function automatic bit idle();
        return q_wr.size() == 0 && pend.size() == 0 && !read && !write;
    endfunction

    bit t_wr;
    int t_id;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            read <= 1'b0; write <= 1'b0;
            pend.delete();
        end
        else begin
            if (readdatavalid) begin
                if (pend.size() == 0) fail("readdatavalid with no read outstanding");
                else rdata[pend.pop_front()] = readdata;
            end
            // The command on the bus is taken when waitrequest is low
            if ((read || write) && !waitrequest) begin
                read <= 1'b0; write <= 1'b0;
            end
            if (!((read || write) && waitrequest) && q_wr.size() != 0 &&
                $urandom_range(99) >= THROTTLE &&
                (q_wr[0] || pend.size() + ((read && !waitrequest) ? 1 : 0) < MAX_PENDING)) begin
                t_wr = q_wr.pop_front();
                t_id = q_id.pop_front();
                address    <= q_addr.pop_front();
                writedata  <= q_data.pop_front();
                byteenable <= q_be.pop_front();
                write      <= t_wr;
                read       <= !t_wr;
                if (t_wr) n_writes++;
                else begin n_reads++; pend.push_back(t_id); end
            end
        end
    end
endmodule : gx75_avmm_host

module gx75_pcie
#(  parameter int LINK_CYCLES = 256)            // core clocks from ready to link up
(   input  wire        bar0_m_waitrequest,
    input  wire [63:0] bar0_m_readdata,
    input  wire        bar0_m_readdatavalid,
    output wire        bar0_m_burstcount,
    output wire [63:0] bar0_m_writedata,
    output wire [15:0] bar0_m_address,
    output wire        bar0_m_write,
    output wire        bar0_m_read,
    output wire [7:0]  bar0_m_byteenable,
    output wire        bar0_m_debugaccess,
    input  wire        bar2_m_waitrequest,
    input  wire [63:0] bar2_m_readdata,
    input  wire        bar2_m_readdatavalid,
    output wire        bar2_m_burstcount,
    output wire [63:0] bar2_m_writedata,
    output wire [27:0] bar2_m_address,
    output wire        bar2_m_write,
    output wire        bar2_m_read,
    output wire [7:0]  bar2_m_byteenable,
    output wire        bar2_m_debugaccess,
    output logic       core_clk_clk = 1'b0,
    output logic       core_reset_reset_n = 1'b0,
    input  wire        pcie_cal_blk_clk_clk,
    output wire        pcie_clocks_sim_clk250_export,
    output wire        pcie_clocks_sim_clk500_export,
    output wire        pcie_clocks_sim_clk125_export,
    input  wire        pcie_fixedclk_clk,
    input  wire        pcie_pcie_rstn_export,
    input  wire        pcie_pipe_ext_pipe_mode,
    input  wire        pcie_pipe_ext_phystatus_ext,
    output wire        pcie_pipe_ext_rate_ext,
    output wire [1:0]  pcie_pipe_ext_powerdown_ext,
    output wire        pcie_pipe_ext_txdetectrx_ext,
    input  wire        pcie_pipe_ext_rxelecidle0_ext, pcie_pipe_ext_rxelecidle1_ext,
    input  wire        pcie_pipe_ext_rxelecidle2_ext, pcie_pipe_ext_rxelecidle3_ext,
    input  wire [7:0]  pcie_pipe_ext_rxdata0_ext, pcie_pipe_ext_rxdata1_ext,
    input  wire [7:0]  pcie_pipe_ext_rxdata2_ext, pcie_pipe_ext_rxdata3_ext,
    input  wire [2:0]  pcie_pipe_ext_rxstatus0_ext, pcie_pipe_ext_rxstatus1_ext,
    input  wire [2:0]  pcie_pipe_ext_rxstatus2_ext, pcie_pipe_ext_rxstatus3_ext,
    input  wire        pcie_pipe_ext_rxvalid0_ext, pcie_pipe_ext_rxvalid1_ext,
    input  wire        pcie_pipe_ext_rxvalid2_ext, pcie_pipe_ext_rxvalid3_ext,
    input  wire        pcie_pipe_ext_rxdatak0_ext, pcie_pipe_ext_rxdatak1_ext,
    input  wire        pcie_pipe_ext_rxdatak2_ext, pcie_pipe_ext_rxdatak3_ext,
    output wire [7:0]  pcie_pipe_ext_txdata0_ext, pcie_pipe_ext_txdata1_ext,
    output wire [7:0]  pcie_pipe_ext_txdata2_ext, pcie_pipe_ext_txdata3_ext,
    output wire        pcie_pipe_ext_txdatak0_ext, pcie_pipe_ext_txdatak1_ext,
    output wire        pcie_pipe_ext_txdatak2_ext, pcie_pipe_ext_txdatak3_ext,
    output wire        pcie_pipe_ext_rxpolarity0_ext, pcie_pipe_ext_rxpolarity1_ext,
    output wire        pcie_pipe_ext_rxpolarity2_ext, pcie_pipe_ext_rxpolarity3_ext,
    output wire        pcie_pipe_ext_txcompl0_ext, pcie_pipe_ext_txcompl1_ext,
    output wire        pcie_pipe_ext_txcompl2_ext, pcie_pipe_ext_txcompl3_ext,
    output wire        pcie_pipe_ext_txelecidle0_ext, pcie_pipe_ext_txelecidle1_ext,
    output wire        pcie_pipe_ext_txelecidle2_ext, pcie_pipe_ext_txelecidle3_ext,
    input  wire        pcie_powerdown_pll_powerdown,
    input  wire        pcie_powerdown_gxb_powerdown,
    input  wire        pcie_reconfig_busy_busy_altgxb_reconfig,
    output wire [4:0]  pcie_reconfig_fromgxb_0_data,
    input  wire        pcie_reconfig_gxbclk_clk,
    input  wire [3:0]  pcie_reconfig_togxb_data,
    input  wire        pcie_refclk_export,
    input  wire        pcie_rx_in_rx_datain_0, pcie_rx_in_rx_datain_1,
    input  wire        pcie_rx_in_rx_datain_2, pcie_rx_in_rx_datain_3,
    input  wire [39:0] pcie_test_in_test_in,
    output wire [8:0]  pcie_test_out_test_out,
    output wire        pcie_tx_out_tx_dataout_0, pcie_tx_out_tx_dataout_1,
    output wire        pcie_tx_out_tx_dataout_2, pcie_tx_out_tx_dataout_3
);
    logic r_ref_seen = 1'b0, r_oc_seen = 1'b0, r_oc_done = 1'b0, r_down = 1'b0;
    logic [2:0] r_busy_s = '0;
    int   r_cnt = 0;
    always @(posedge pcie_refclk_export) r_ref_seen <= 1'b1;
    initial begin
        wait (r_ref_seen);
        forever #4.0 core_clk_clk = ~core_clk_clk;
    end
    always @(posedge core_clk_clk) begin
        r_busy_s <= {r_busy_s[1:0], pcie_reconfig_busy_busy_altgxb_reconfig};
        if (r_busy_s[2]) r_oc_seen <= 1'b1;
        if (r_oc_seen && !r_busy_s[2]) r_oc_done <= 1'b1;   // later busy periods do not reset it
        if (!pcie_pcie_rstn_export || r_down || !r_oc_done) begin
            r_cnt <= 0;
            core_reset_reset_n <= 1'b0;
        end
        else if (r_cnt < LINK_CYCLES) r_cnt <= r_cnt + 1;
        else core_reset_reset_n <= 1'b1;
    end
    //-----------------------------------------------------------------------------------
    // The RX master: requests leave in the order the host sent them (one TLP stream),
    // one a clock, each to its BAR's bridge once that bridge can take it.
    //-----------------------------------------------------------------------------------
    int          g_bar [$];                     // 0 or 2
    bit          g_wr  [$];
    logic [27:0] g_addr [$];
    logic [63:0] g_data [$];
    logic [7:0]  g_be [$];
    int          g_id [$];
    int          next_id = 0;

    function automatic int send(input int bar, input bit wr, input logic [27:0] a,
                                input logic [63:0] d, input logic [7:0] be);
        int id = next_id++;
        g_bar.push_back(bar); g_wr.push_back(wr); g_addr.push_back(a); g_data.push_back(d);
        g_be.push_back(be); g_id.push_back(id);
        return id;
    endfunction
    always @(posedge core_clk_clk)
        if (core_reset_reset_n && g_bar.size() != 0) begin
            if (g_bar[0] == 0 && u_bar0.can_take()) begin
                void'(g_bar.pop_front());
                u_bar0.push(g_wr.pop_front(), 16'(g_addr.pop_front()), g_data.pop_front(),
                            g_be.pop_front(), g_id.pop_front());
            end
            else if (g_bar[0] == 2 && u_bar2.can_take()) begin
                void'(g_bar.pop_front());
                u_bar2.push(g_wr.pop_front(), g_addr.pop_front(), g_data.pop_front(),
                            g_be.pop_front(), g_id.pop_front());
            end
        end

    task automatic write_q(input int bar, input logic [27:0] a, input logic [63:0] d,
                           input logic [7:0] be);
        void'(send(bar, 1'b1, a, d, be));
    endtask
    task automatic wait_read(input int bar, input int id, output logic [63:0] d);
        if (bar == 0) begin
            while (!u_bar0.rdata.exists(id)) @(posedge core_clk_clk);
            d = u_bar0.rdata[id]; u_bar0.rdata.delete(id);
        end
        else begin
            while (!u_bar2.rdata.exists(id)) @(posedge core_clk_clk);
            d = u_bar2.rdata[id]; u_bar2.rdata.delete(id);
        end
    endtask
    task automatic read_q(input int bar, input logic [27:0] a, output logic [63:0] d);
        wait_read(bar, send(bar, 1'b0, a, '0, 8'hFF), d);
    endtask
    task automatic read_burst(input int bar, input logic [27:0] a, input int n,
                              output logic [63:0] d [$]);
        int          ids [$];
        logic [63:0] v;
        d = {};
        for (int i = 0; i < n; i++) ids.push_back(send(bar, 1'b0, a + 28'(8 * i), '0, 8'hFF));
        foreach (ids[i]) begin wait_read(bar, ids[i], v); d.push_back(v); end
    endtask
    function automatic bit idle();
        return g_bar.size() == 0 && u_bar0.idle() && u_bar2.idle();
    endfunction

    task automatic link_reset(input int cycles);
        @(posedge core_clk_clk) r_down <= 1'b1;
        repeat (cycles) @(posedge core_clk_clk);
        r_down <= 1'b0;
        wait (core_reset_reset_n);
    endtask

    gx75_avmm_host #(.AW(16), .MAX_PENDING(4), .NAME("pcie bar0")) u_bar0
    (   .clk ( core_clk_clk ), .rst_n ( core_reset_reset_n ),
        .waitrequest ( bar0_m_waitrequest ), .readdata ( bar0_m_readdata ),
        .readdatavalid ( bar0_m_readdatavalid ), .address ( bar0_m_address ),
        .read ( bar0_m_read ), .write ( bar0_m_write ), .writedata ( bar0_m_writedata ),
        .byteenable ( bar0_m_byteenable ));
    gx75_avmm_host #(.AW(28), .MAX_PENDING(8), .NAME("pcie bar2")) u_bar2
    (   .clk ( core_clk_clk ), .rst_n ( core_reset_reset_n ),
        .waitrequest ( bar2_m_waitrequest ), .readdata ( bar2_m_readdata ),
        .readdatavalid ( bar2_m_readdatavalid ), .address ( bar2_m_address ),
        .read ( bar2_m_read ), .write ( bar2_m_write ), .writedata ( bar2_m_writedata ),
        .byteenable ( bar2_m_byteenable ));

    assign bar0_m_burstcount = 1'b1;
    assign bar2_m_burstcount = 1'b1;
    assign bar0_m_debugaccess = 1'b0;
    assign bar2_m_debugaccess = 1'b0;
    assign pcie_test_out_test_out = {4'b0000, core_reset_reset_n ? 5'h0F : 5'h00};
    assign pcie_clocks_sim_clk250_export = 1'b0;
    assign pcie_clocks_sim_clk500_export = 1'b0;
    assign pcie_clocks_sim_clk125_export = 1'b0;
    assign pcie_pipe_ext_rate_ext = 1'b0;
    assign pcie_pipe_ext_powerdown_ext = 2'b00;
    assign pcie_pipe_ext_txdetectrx_ext = 1'b0;
    assign {pcie_pipe_ext_txdata0_ext, pcie_pipe_ext_txdata1_ext, pcie_pipe_ext_txdata2_ext,
            pcie_pipe_ext_txdata3_ext} = 32'd0;
    assign {pcie_pipe_ext_txdatak0_ext, pcie_pipe_ext_txdatak1_ext, pcie_pipe_ext_txdatak2_ext,
            pcie_pipe_ext_txdatak3_ext, pcie_pipe_ext_rxpolarity0_ext, pcie_pipe_ext_rxpolarity1_ext,
            pcie_pipe_ext_rxpolarity2_ext, pcie_pipe_ext_rxpolarity3_ext, pcie_pipe_ext_txcompl0_ext,
            pcie_pipe_ext_txcompl1_ext, pcie_pipe_ext_txcompl2_ext, pcie_pipe_ext_txcompl3_ext,
            pcie_pipe_ext_txelecidle0_ext, pcie_pipe_ext_txelecidle1_ext,
            pcie_pipe_ext_txelecidle2_ext, pcie_pipe_ext_txelecidle3_ext} = 16'd0;
    assign pcie_reconfig_fromgxb_0_data = 5'd0;
    assign {pcie_tx_out_tx_dataout_0, pcie_tx_out_tx_dataout_1, pcie_tx_out_tx_dataout_2,
            pcie_tx_out_tx_dataout_3} = 4'd0;
    wire unused = &{1'b0, pcie_cal_blk_clk_clk, pcie_fixedclk_clk, pcie_pipe_ext_pipe_mode,
                    pcie_pipe_ext_phystatus_ext, pcie_powerdown_pll_powerdown,
                    pcie_powerdown_gxb_powerdown, pcie_reconfig_gxbclk_clk, pcie_reconfig_togxb_data,
                    pcie_test_in_test_in, pcie_rx_in_rx_datain_0};
endmodule : gx75_pcie

module gx75_gxb_reconfig
#(  parameter int OC_CYCLES = 400,              // Offset cancellation, reconfig clocks
    parameter int WR_CYCLES = 40,               // write_all, reconfig clocks
    parameter int RD_CYCLES = 24)               // read, reconfig clocks
(   output logic        busy = 1'b0,
    output logic        data_valid = 1'b0,
    output wire         error,
    input  wire         offset_cancellation_reset,
    input  wire         read,
    input  wire         reconfig_clk,
    input  wire [4:0]   reconfig_fromgxb,
    input  wire [2:0]   reconfig_mode_sel,
    output wire [3:0]   reconfig_togxb,
    input  wire [19:0]  tx_preemp,
    output logic [19:0] tx_preemp_out = '0,
    input  wire [11:0]  tx_vodctrl,
    output logic [11:0] tx_vodctrl_out = '0,
    input  wire         write_all);
    localparam logic [11:0] GEN_VOD    = {4{3'd4}};   // generated: VOD 4
    localparam logic [19:0] GEN_PREEMP = {4{5'd1}};   // generated: pre-emphasis 1
    int          errors = 0;
    int          n_writes = 0, n_reads = 0;
    logic [11:0] vod    = GEN_VOD;              // The channels' settings
    logic [19:0] preemp = GEN_PREEMP;
    int          r_cnt = 0;
    int          r_op  = 0;                     // 0 none, 1 offset cancellation, 2 write, 3 read
    logic        r_oc_prev = 1'b1;
    logic [11:0] r_vod_in;
    logic [19:0] r_pre_in;

    function automatic void fail(input string msg);
        errors++;
        $display("[FAIL] gx75_gxb_reconfig: %s (t=%0t)", msg, $time);
    endfunction
    function automatic void restore_generated();
        vod = GEN_VOD; preemp = GEN_PREEMP;
    endfunction

    always @(posedge reconfig_clk) begin
        r_oc_prev  <= offset_cancellation_reset;
        data_valid <= 1'b0;
        if (offset_cancellation_reset) begin
            busy <= 1'b1; r_op <= 1; r_cnt <= OC_CYCLES;
        end
        else if (r_op != 0) begin
            if (write_all || read) fail("request while busy");
            if (r_cnt > 0) r_cnt <= r_cnt - 1;
            else begin
                if (r_op == 2) begin
                    vod = r_vod_in; preemp = r_pre_in; n_writes++;
                    tx_vodctrl_out <= r_vod_in; tx_preemp_out <= r_pre_in;
                end
                if (r_op == 3) begin
                    tx_vodctrl_out <= vod; tx_preemp_out <= preemp; data_valid <= 1'b1; n_reads++;
                end
                busy <= 1'b0; r_op <= 0;
            end
        end
        else if (write_all) begin
            if (reconfig_mode_sel != 3'b000) fail("reconfig_mode_sel is not PMA analog");
            r_vod_in <= tx_vodctrl; r_pre_in <= tx_preemp;
            busy <= 1'b1; r_op <= 2; r_cnt <= WR_CYCLES;
        end
        else if (read) begin
            busy <= 1'b1; r_op <= 3; r_cnt <= RD_CYCLES;
        end
    end
    assign error          = 1'b0;
    assign reconfig_togxb = 4'b0000;
    wire unused = &{1'b0, reconfig_fromgxb};
endmodule : gx75_gxb_reconfig

`default_nettype wire
