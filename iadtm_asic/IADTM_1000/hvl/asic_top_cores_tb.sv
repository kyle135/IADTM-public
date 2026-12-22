//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        asic_top_cores_tb.sv
// Module:      asic_top_cores_tb
// Description: The four cores of asic_top at work together. The boot ROM holds
//              sw/cores_test.S, whose header lists what the cores do and where the results go;
//              this bench reads them from the DDR2 model. +STALL=n makes the DDR2 model refuse
//              n % of the clocks and delay its read data.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

module asic_top_cores_tb;

    localparam int BIT_CLKS = 434;              // periph_top's reset divisor, 0x1B1, plus 1

    bit          clk = 1'b0, rst_n = 1'b0;
    wire         w_txd0, w_txd1, w_ddr_ok, w_heartbeat;
    wire  [31:0] w_dq, w_gpio;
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
        .o_gpio ( w_gpio ), .o_gpio_oe (), .i_gpio ( '0 ),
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

    localparam logic [31:0] GPIO_DONE = 32'h0000_600D;
    localparam int          LOOPS = 64, ROUNDS = 24, TICKS = 8;

    // The most cores with a data request waiting at once
    int  most_waiting = 0;
    wire [3:0] w_dreq = {u_dut.u_cpu.u_mips32_1x4.w_dc_HTRANS[3][1], u_dut.u_cpu.u_mips32_1x4.w_dc_HTRANS[2][1],
                         u_dut.u_cpu.u_mips32_1x4.w_dc_HTRANS[1][1], u_dut.u_cpu.u_mips32_1x4.w_dc_HTRANS[0][1]};
    always @(posedge clk) if (rst_n && $countones(w_dreq) > most_waiting) most_waiting = $countones(w_dreq);

    function automatic logic [31:0] word(input logic [31:0] address);
        return u_dut.u_ddr2_controller.word(address);
    endfunction

    int stall = 0, clocks = 0;
    initial begin
        void'($value$plusargs("STALL=%d", stall));
        u_dut.u_ddr2_controller.stall_pct  = stall;
        u_dut.u_ddr2_controller.calib_done = 1'b1;
        repeat (20) @(posedge clk);
        rst_n = 1'b1;
        while (clocks < 3_000_000 && w_gpio != GPIO_DONE && w_gpio != 32'hBAD) begin
            @(posedge clk);
            clocks++;
        end
        $display("%0d clocks, GPIO 0x%08h, UART0 \"%s\", timer interrupts on core 2: %0d", clocks, w_gpio, text,
                 word(32'h2050));
        check("the program ran to its end", w_gpio == GPIO_DONE);
        for (int c = 0; c < 4; c++) begin
            automatic logic [31:0] r = 32'h2000 + 32'(c * 32);
            automatic string       n = $sformatf("core %0d: ", c);
            automatic int          prints = 0;
            check({n, "CPUNum"},                          word(r)          == 32'(c));
            check({n, "own 4 KB, no mismatch"},           word(r + 'h04)   == 0);
            check({n, "own byte of the shared word"},     word(r + 'h08)   == 0);
            check({n, "an IPI from each other core"},     word(r + 'h0C)   == (32'hF ^ (32'h1 << c)));
            check({n, "timer interrupts, core 2 only"},   word(r + 'h10)   == ((c == 2) ? 32'(TICKS) : 32'd0));
            check({n, "finished"},                        word(r + 'h14)   == 32'hD0D0 + 32'(c));
            for (int i = 0; i + 2 < text.len(); i++)
                if (text.substr(i, i + 2) == $sformatf("<%0d>", c)) prints++;
            check({n, "one unbroken UART0 message"},      prints == 1);
        end
        check("LL/SC counter",                     word(32'h3000) == 32'(4 * LOOPS));
        check("last bytes of the shared word",     word(32'h3010) == 32'hA3A2_A1A0);
        check("core 3 held and restarted",         word(32'h3044) == 32'(ROUNDS));
        check("nothing else on UART0",             text.len() == 12 && framing == 0);
        check("all four waited for the bus at once", most_waiting == 4);
        $display("[asic_top_cores_tb] STALL=%0d: %0d passed, %0d failed", stall, pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[asic_top_cores_tb] SIMULATION FAIL");
        $display("[asic_top_cores_tb] PASS");
        $finish;
    end

endmodule : asic_top_cores_tb
`default_nettype wire
