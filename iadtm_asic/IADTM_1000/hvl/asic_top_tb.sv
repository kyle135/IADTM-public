//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        asic_top_tb.sv
// Module:      asic_top_tb (with models of ddr2_controller and pcie_endpoint)
// Description: Boots asic_top from its own boot ROM, built with SYNTHESIS as the ASIC flow
//              does, and reads UART0. The DDR2 model holds init_calib_complete and app_rdy
//              low until the banner is out, so the SoC must run without DDR2 (BUG-096); the
//              ROM's DDR probe must then print "DDR OK" (BUG-094).
//              The model answers the controller's app interface only: no DDR2 pins, no timing.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module ddr2_controller (
    input  wire         i_sys_clk, i_sys_rst_n,
    output wire [12:0]  o_ddr2_addr,
    output wire [ 2:0]  o_ddr2_ba,
    output wire         o_ddr2_ras_n, o_ddr2_cas_n, o_ddr2_we_n,
    output wire [ 1:0]  o_ddr2_ck_p, o_ddr2_ck_n, o_ddr2_cke, o_ddr2_cs_n,
    output wire [ 3:0]  o_ddr2_dm,
    inout  wire [31:0]  t_ddr2_dq,
    inout  wire [ 3:0]  t_ddr2_dqs_p, t_ddr2_dqs_n,
    output wire [ 1:0]  o_ddr2_odt,
    output wire         o_init_calib_complete,
    input  wire [ 2:0]  i_app_cmd,
    input  wire [26:0]  i_app_addr,
    input  wire         i_app_en,
    output wire         o_app_rdy,
    input  wire [255:0] i_app_wdf_data,
    input  wire [ 31:0] i_app_wdf_mask,
    input  wire         i_app_wdf_wren, i_app_wdf_end,
    output wire         o_app_wdf_rdy,
    output logic [255:0] o_app_rd_data,
    output logic        o_app_rd_data_valid, o_app_rd_data_end
);
    bit           calib_done = 1'b0;            // Set by the bench
    logic [255:0] mem [logic [26:0]];
    int           n_writes = 0, n_reads = 0, n_early = 0;
    logic [26:0]  wr_addr [$];

    assign {o_ddr2_addr, o_ddr2_ba, o_ddr2_ck_p, o_ddr2_ck_n, o_ddr2_cke, o_ddr2_dm, o_ddr2_odt} = '0;
    assign {o_ddr2_ras_n, o_ddr2_cas_n, o_ddr2_we_n, o_ddr2_cs_n} = '1;
    assign o_init_calib_complete = calib_done;
    assign o_app_rdy     = calib_done;
    assign o_app_wdf_rdy = calib_done;

    always @(posedge i_sys_clk) begin
        o_app_rd_data_valid <= 1'b0;
        o_app_rd_data_end   <= 1'b0;
        if (i_sys_rst_n) begin
            if (i_app_en && !calib_done) n_early++;
            if (i_app_en && o_app_rdy) begin
                if (i_app_cmd == 3'b000) wr_addr.push_back(i_app_addr);
                else begin
                    n_reads++;
                    o_app_rd_data       <= mem.exists(i_app_addr) ? mem[i_app_addr] : {8{32'hBAD0_BAD0}};
                    o_app_rd_data_valid <= 1'b1;
                    o_app_rd_data_end   <= 1'b1;
                end
            end
            if (i_app_wdf_wren && o_app_wdf_rdy && wr_addr.size() != 0) begin
                automatic logic [26:0]  a = wr_addr.pop_front();
                automatic logic [255:0] v = mem.exists(a) ? mem[a] : {8{32'hBAD0_BAD0}};
                for (int b = 0; b < 32; b++) if (!i_app_wdf_mask[b]) v[8*b +: 8] = i_app_wdf_data[8*b +: 8];
                mem[a] = v;
                n_writes++;
            end
        end
    end
endmodule : ddr2_controller

// No link and no traffic
module pcie_endpoint (
    input  wire         i_sys_clk, i_pcie_refclk, i_pcie_perst_n,
    input  wire [ 3:0]  i_pcie_rxp, i_pcie_rxn,
    output wire [ 3:0]  o_pcie_txp, o_pcie_txn,
    output wire         o_user_clk, o_user_reset, o_user_lnk_up,
    output wire [63:0]  o_m_axis_rx_tdata,
    output wire [ 7:0]  o_m_axis_rx_tkeep,
    output wire         o_m_axis_rx_tvalid,
    input  wire         i_m_axis_rx_tready,
    output wire         o_m_axis_rx_tlast,
    input  wire [63:0]  i_s_axis_tx_tdata,
    input  wire [ 7:0]  i_s_axis_tx_tkeep,
    input  wire         i_s_axis_tx_tvalid,
    output wire         o_s_axis_tx_tready,
    input  wire         i_s_axis_tx_tlast
);
    assign {o_pcie_txp, o_pcie_txn, o_user_clk, o_user_lnk_up} = '0;
    assign {o_m_axis_rx_tdata, o_m_axis_rx_tkeep, o_m_axis_rx_tvalid, o_m_axis_rx_tlast} = '0;
    assign o_user_reset       = 1'b1;
    assign o_s_axis_tx_tready = 1'b1;
endmodule : pcie_endpoint

module asic_top_tb;

    localparam int BIT_CLKS = 434;              // periph_top's reset divisor, 0x1B1, plus 1

    bit          clk = 1'b0, rst_n = 1'b0;
    wire         w_txd0, w_txd1, w_ddr_ok, w_heartbeat;
    wire  [31:0] w_dq;
    wire  [3:0]  w_dqs_p, w_dqs_n;
    wire  [15:0] w_sram;

    always #5 clk = ~clk;

    asic_top u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .o_ddr2_addr (), .o_ddr2_ba (), .o_ddr2_ras_n (), .o_ddr2_cas_n (), .o_ddr2_we_n (),
        .o_ddr2_ck_p (), .o_ddr2_ck_n (), .o_ddr2_cke (), .o_ddr2_cs_n (), .o_ddr2_dm (),
        .t_ddr2_dq ( w_dq ), .t_ddr2_dqs_p ( w_dqs_p ), .t_ddr2_dqs_n ( w_dqs_n ), .o_ddr2_odt (),
        .i_pcie_refclk ( 1'b0 ), .i_pcie_perst_n ( 1'b0 ), .i_pcie_rxp ( '0 ), .i_pcie_rxn ( '0 ),
        .o_pcie_txp (), .o_pcie_txn (),
        .o_sram_address (), .t_sram_io ( w_sram ), .o_sram_oe (), .o_sram_we (), .o_sram_ce (),
        .o_uart0_txd ( w_txd0 ), .i_uart0_rxd ( 1'b1 ), .o_uart1_txd ( w_txd1 ), .i_uart1_rxd ( 1'b1 ),
        .o_gpio (), .o_gpio_oe (), .i_gpio ( '0 ),
        .o_ddr2_init_done ( w_ddr_ok ), .o_pcie_link_up (), .o_heartbeat ( w_heartbeat )
    );

    // UART0 receiver
    string text = "";
    int    framing = 0;
    initial forever begin
        automatic logic [7:0] c;
        @(negedge w_txd0);
        if (rst_n) begin
            repeat (BIT_CLKS / 2) @(posedge clk);
            for (int b = 0; b < 8; b++) begin
                repeat (BIT_CLKS) @(posedge clk);
                c[b] = w_txd0;
            end
            repeat (BIT_CLKS) @(posedge clk);
            if (w_txd0 !== 1'b1) framing++;
            text = {text, string'(c)};
        end
    end

    int pass_count = 0, fail_count = 0;
    task automatic check(input string lbl, input bit ok);
        if (ok) begin pass_count++; $display("[PASS] %s", lbl); end
        else    begin fail_count++; $display("[FAIL] %s", lbl); end
    endtask

    localparam string BANNER = "IADTM v0.10\r\n";
    localparam string PROBE  = "DDR OK\r\n";

    initial begin
        repeat (20) @(posedge clk);
        check("UART0 idle in reset", w_txd0 === 1'b1);
        rst_n = 1'b1;
        for (int i = 0; i < 200_000 && text.len() < BANNER.len(); i++) @(posedge clk);
        $display("UART0: \"%s\"", text);
        check("banner printed before DDR2 is ready", text == BANNER && !w_ddr_ok);

        // The probe is waiting for DDR2: nothing more may be printed
        repeat (20 * BIT_CLKS) @(posedge clk);
        check("the DDR probe waits", text == BANNER && u_dut.u_ddr2_controller.n_early != 0);

        u_dut.u_ddr2_controller.calib_done = 1'b1;
        for (int i = 0; i < 200_000 && text.len() < BANNER.len() + PROBE.len(); i++) @(posedge clk);
        repeat (20 * BIT_CLKS) @(posedge clk);
        $display("UART0: \"%s\"", text);
        check("DDR probe passes", text == {BANNER, PROBE});
        check("UART0 framing", framing == 0);
        check("DDR2 was read", u_dut.u_ddr2_controller.n_reads != 0);

        // Reset asserts without waiting for a clock, and the chip boots again
        #2 rst_n = 1'b0;
        #1 check("reset asserts at once", u_dut.w_cpu_rst_n === 1'b0);
        repeat (20) @(posedge clk);
        text = "";
        rst_n = 1'b1;
        for (int i = 0; i < 400_000 && text.len() < BANNER.len() + PROBE.len(); i++) @(posedge clk);
        check("boots again after reset", text == {BANNER, PROBE});

        $display("[asic_top_tb] %0d passed, %0d failed", pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[asic_top_tb] SIMULATION FAIL");
        $display("[asic_top_tb] PASS");
        $finish;
    end

endmodule : asic_top_tb
`default_nettype wire
