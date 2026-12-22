//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        asic_top_tb.sv
// Module:      asic_top_tb (asic_top_models.sv holds the two black boxes)
// Description: Boots asic_top from its own boot ROM, built with SYNTHESIS as the ASIC flow
//              does, and reads UART0. The DDR2 model holds init_calib_complete and app_rdy
//              low until the banner is out, so the SoC must run without DDR2 (BUG-096); the
//              ROM's DDR probe must then print "DDR OK" (BUG-094), and core 0 must
//              start cores 1-3, count four and put them back in reset.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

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
        .o_sram_address (), .t_sram_io ( w_sram ), .o_sram_ce_n (), .o_sram_oe_n (), .o_sram_we_n (),
        .o_sram_lb_n (), .o_sram_ub_n (),
        .o_uart0_txd ( w_txd0 ), .i_uart0_rxd ( 1'b1 ), .o_uart1_txd ( w_txd1 ), .i_uart1_rxd ( 1'b1 ),
        .o_gpio (), .o_gpio_oe (), .i_gpio ( '0 ),
        .o_ddr2_init_done ( w_ddr_ok ), .o_pcie_link_up (), .o_heartbeat ( w_heartbeat )
    );

    wire [3:0] core_run = u_dut.u_cpu.u_mips32_1x4.w_core_run;
    bit        held = 1'b1;                     // Cores 1-3 never ran before DDR2 was ready
    always @(posedge clk) if (rst_n && !w_ddr_ok && core_run != 4'b0001) held = 1'b0;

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

    localparam string BANNER = "IADTM v0.20\r\n";
    localparam string PROBE  = "DDR OK\r\nCORES 4\r\n";

    initial begin
        repeat (20) @(posedge clk);
        check("UART0 idle in reset", w_txd0 === 1'b1);
        rst_n = 1'b1;
        for (int i = 0; i < 200_000 && text.len() < BANNER.len(); i++) @(posedge clk);
        $display("UART0: \"%s\"", text);
        check("banner printed before DDR2 is ready", text == BANNER && !w_ddr_ok);

        // The probe is waiting for DDR2: nothing more may be printed
        repeat (20 * BIT_CLKS) @(posedge clk);
        check("cores 1-3 held in reset", held && core_run == 4'b0001);
        check("the DDR probe waits", text == BANNER && u_dut.u_ddr2_controller.n_early != 0);

        u_dut.u_ddr2_controller.calib_done = 1'b1;
        for (int i = 0; i < 200_000 && text.len() < BANNER.len() + PROBE.len(); i++) @(posedge clk);
        repeat (20 * BIT_CLKS) @(posedge clk);
        $display("UART0: \"%s\"", text);
        check("DDR probe passes and four cores answer", text == {BANNER, PROBE});
        check("cores 1-3 back in reset", core_run == 4'b0001);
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
