//---------------------------------------------------------------------------------------
// Company:     It's All Digital To Me
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Author:      Kyle D. Gilsdorf
// File:        asic_top_axi_tb.sv
// Modules:     asic_top_axi_tb, async_sram
// Description: asic_top's external SRAM and UART1 (FEAT-046), at its pins. The boot ROM holds
//              sw/axi_test.S, whose header lists the steps and where the results go. The SRAM
//              model has only the pins a 16-bit asynchronous SRAM has, all active low, so a
//              byte store must reach it as one byte. This bench also reads UART1's text, sends
//              it a byte, and checks the SRAM's contents and pins.
//---------------------------------------------------------------------------------------
`default_nettype none
`timescale 1ns/1ps

// 256 K x 16 asynchronous SRAM. A write takes the data at the end of each clock WE# is low.
// Timing, in clocks, for a 10 ns part at 100 MHz: a read returns the inverted word in its
// first clock (its data is not there yet) and the stored word from its second; WE# must fall
// a clock after the address and CE# settle and rise a clock before they change, and LB#/UB#
// stay high outside the WE# pulse during a write. n_shape counts breaks of those rules.
module async_sram (
    input  wire         clk,                    // For sampling only
    input  wire [17:0]  a,
    inout  wire [15:0]  dq,
    input  wire         ce_n, oe_n, we_n, lb_n, ub_n
);
    logic [15:0] mem [2 ** 18];
    int          n_lower = 0, n_upper = 0, n_both = 0, n_none = 0, n_read = 0, n_fault = 0, n_shape = 0;
    initial for (int i = 0; i < 2 ** 18; i++) mem[i] = 16'hDEAD;

    wire         rd = !ce_n && !oe_n && we_n;
    logic        p_rd = 1'b0, p_ce = 1'b0, p_we = 1'b0;     // previous clock: read, selected, WE# low
    logic [17:0] p_a  = '0;
    wire         settled = p_rd && (p_a == a);              // the read began a clock ago or more
    wire  [15:0] q = settled ? mem[a] : ~mem[a];
    assign dq[ 7:0] = (rd && !lb_n) ? q[ 7:0] : 8'hzz;
    assign dq[15:8] = (rd && !ub_n) ? q[15:8] : 8'hzz;

    always @(posedge clk) begin
        if (!we_n && !p_we && !(p_ce && p_a == a && !ce_n)) n_shape++;  // no setup clock
        if (we_n && p_we && !(!ce_n && p_a == a))           n_shape++;  // no hold clock
        if (!ce_n && oe_n && we_n && !(lb_n && ub_n))       n_shape++;  // byte enable outside WE#
        p_rd <= rd;
        p_ce <= !ce_n;
        p_we <= !we_n;
        p_a  <= a;
    end

    always @(posedge clk) begin
        if (^{ce_n, oe_n, we_n, lb_n, ub_n} === 1'bx) n_fault++;
        if (ce_n && !(oe_n && we_n && lb_n && ub_n))  n_fault++;    // idle: every pin high
        if (!oe_n && !we_n)                           n_fault++;
        if (rd) n_read++;
        if (!ce_n && !we_n) begin
            if (!lb_n) mem[a][ 7:0] <= dq[ 7:0];
            if (!ub_n) mem[a][15:8] <= dq[15:8];
            case ({ub_n, lb_n})
                2'b00: n_both++;
                2'b10: n_lower++;
                2'b01: n_upper++;
                default: n_none++;
            endcase
        end
    end

    // A 32-bit word by its byte offset
    function automatic logic [31:0] word(input int offset);
        return {mem[offset / 2 + 1], mem[offset / 2]};
    endfunction
endmodule : async_sram

module asic_top_axi_tb;

    localparam int         BIT_CLKS = 100;      // 1,000,000 baud at CLK_FREQ = 100 MHz
    localparam logic [7:0] SENT     = 8'h35;

    bit          clk = 1'b0, rst_n = 1'b0;
    logic        rxd1 = 1'b1;
    wire         w_txd0, w_txd1, w_ddr_ok, w_heartbeat;
    wire  [31:0] w_dq, w_gpio;
    wire  [3:0]  w_dqs_p, w_dqs_n;
    wire  [15:0] w_sram;
    wire  [17:0] w_sram_a;
    wire         w_ce_n, w_oe_n, w_we_n, w_lb_n, w_ub_n;

    always #5 clk = ~clk;

    asic_top u_dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .o_ddr2_addr (), .o_ddr2_ba (), .o_ddr2_ras_n (), .o_ddr2_cas_n (), .o_ddr2_we_n (),
        .o_ddr2_ck_p (), .o_ddr2_ck_n (), .o_ddr2_cke (), .o_ddr2_cs_n (), .o_ddr2_dm (),
        .t_ddr2_dq ( w_dq ), .t_ddr2_dqs_p ( w_dqs_p ), .t_ddr2_dqs_n ( w_dqs_n ), .o_ddr2_odt (),
        .i_pcie_refclk ( 1'b0 ), .i_pcie_perst_n ( 1'b0 ), .i_pcie_rxp ( '0 ), .i_pcie_rxn ( '0 ),
        .o_pcie_txp (), .o_pcie_txn (),
        .o_sram_address ( w_sram_a ), .t_sram_io ( w_sram ), .o_sram_ce_n ( w_ce_n ), .o_sram_oe_n ( w_oe_n ),
        .o_sram_we_n ( w_we_n ), .o_sram_lb_n ( w_lb_n ), .o_sram_ub_n ( w_ub_n ),
        .o_uart0_txd ( w_txd0 ), .i_uart0_rxd ( 1'b1 ), .o_uart1_txd ( w_txd1 ), .i_uart1_rxd ( rxd1 ),
        .o_gpio ( w_gpio ), .o_gpio_oe (), .i_gpio ( '0 ),
        .o_ddr2_init_done ( w_ddr_ok ), .o_pcie_link_up (), .o_heartbeat ( w_heartbeat )
    );

    async_sram u_sram (
        .clk ( clk ), .a ( w_sram_a ), .dq ( w_sram ),
        .ce_n ( w_ce_n ), .oe_n ( w_oe_n ), .we_n ( w_we_n ), .lb_n ( w_lb_n ), .ub_n ( w_ub_n )
    );

    // UART1 receiver
    string      text = "";
    logic [7:0] last = 8'h00;
    int         framing = 0;
    initial forever begin
        automatic logic [7:0] c;
        @(negedge w_txd1);
        if (rst_n) begin
            repeat (BIT_CLKS / 2) @(posedge clk);
            for (int b = 0; b < 8; b++) begin
                repeat (BIT_CLKS) @(posedge clk);
                c[b] = w_txd1;
            end
            repeat (BIT_CLKS) @(posedge clk);
            if (w_txd1 !== 1'b1) framing++;
            text = {text, string'(c)};
            last = c;
        end
    end

    int pass_count = 0, fail_count = 0;
    task automatic check(input string lbl, input bit ok);
        if (ok) begin pass_count++; $display("[PASS] %s", lbl); end
        else    begin fail_count++; $display("[FAIL] %s", lbl); end
    endtask

    function automatic logic [31:0] result(input logic [31:0] offset);
        return u_dut.u_ddr2_controller.word(32'h2000 + offset);
    endfunction

    int stall = 0, clocks = 0, wrong = 0;
    initial forever @(posedge clk) clocks++;

    localparam logic [31:0] GPIO_DONE = 32'h0000_600D, GPIO_BAD = 32'h0000_0BAD;

    initial begin
        void'($value$plusargs("STALL=%d", stall));
        u_dut.u_ddr2_controller.stall_pct  = stall;
        u_dut.u_ddr2_controller.calib_done = 1'b1;
        repeat (20) @(posedge clk);
        check("SRAM pins high in reset", {w_ce_n, w_oe_n, w_we_n, w_lb_n, w_ub_n} === 5'b11111);
        rst_n = 1'b1;

        while (clocks < 2_000_000 && text.len() < 8 && w_gpio != GPIO_BAD) @(posedge clk);
        check("UART1 text", text == "UART1 OK");
        repeat (3 * BIT_CLKS) @(posedge clk);
        for (int b = 0; b < 10; b++) begin      // start, eight data bits, stop
            rxd1 = (b == 0) ? 1'b0 : (b == 9) ? 1'b1 : SENT[b - 1];
            repeat (BIT_CLKS) @(posedge clk);
        end
        while (clocks < 4_000_000 && w_gpio != GPIO_DONE && w_gpio != GPIO_BAD) @(posedge clk);
        repeat (12 * BIT_CLKS) @(posedge clk);

        $display("%0d clocks, GPIO 0x%08h; SRAM writes: %0d both bytes, %0d lower only, %0d upper only; %0d reads",
                 clocks, w_gpio, u_sram.n_both, u_sram.n_lower, u_sram.n_upper, u_sram.n_read);
        check("the program ran to its end",              w_gpio == GPIO_DONE);
        check("SRAM words",                              result('h00) == 0);
        check("byte stores leave the other bytes",       result('h04) == 0);
        check("halfword and unaligned stores",           result('h08) == 0);
        check("SRAM's last word",                        result('h0C) == 32'hFEED_C0DE && u_sram.word('h7FFFC) == 32'hFEED_C0DE);
        check("a read past the SRAM gives 0",            result('h10) == 0);
        check("a write past the SRAM changes nothing",   result('h14) == 32'h1357_9BDF && u_sram.word(0) == 32'h1357_9BDF);
        check("UART1 BAUD, word store",                  result('h18) == 32'h00AB_4240);
        check("UART1 BAUD, byte store",                  result('h1C) == 32'd1_000_000);
        check("UART1 received the byte",                 result('h20) == 32'(SENT));
        check("UART1 sent it back inverted",             text.len() == 9 && last == ~SENT && framing == 0);
        check("a read past UART1's registers gives 0",   result('h24) == 0);
        check("DDR2, GPIO, SRAM and UART1 in turn",      result('h28) == 0);
        for (int c = 0; c < 4; c++)
            check($sformatf("core %0d: its bytes of the shared SRAM words", c), result('h40 + 4 * c) == 0);
        for (int i = 0; i < 64; i++) for (int c = 0; c < 4; c++) begin
            automatic logic [31:0] w = u_sram.word('h2000 + 4 * i);
            if (w[8 * c +: 8] !== 8'(64 * c + 1 + i)) wrong++;
        end
        check("the shared SRAM words, in the SRAM",      wrong == 0);
        check("byte stores were one-byte SRAM writes",   u_sram.n_lower > 1000 && u_sram.n_upper > 1000 && u_sram.n_none == 0);
        check("SRAM pins never idle low or in conflict", u_sram.n_fault == 0);
        check("SRAM writes have a setup and a hold clock around WE#", u_sram.n_shape == 0);
        $display("[asic_top_axi_tb] STALL=%0d: %0d passed, %0d failed", stall, pass_count, fail_count);
        if (fail_count != 0) $fatal(1, "[asic_top_axi_tb] SIMULATION FAIL");
        $display("[asic_top_axi_tb] PASS");
        $finish;
    end

endmodule : asic_top_axi_tb
`default_nettype wire
