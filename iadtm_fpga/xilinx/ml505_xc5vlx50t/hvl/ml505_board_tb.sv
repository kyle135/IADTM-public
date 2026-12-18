//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ml505_board_tb.sv
//  Module:      ml505_board_tb
//
//  Description:
//      Board bench for the ML505 fpga_top (VER-068), built from the same RTL as the
//      bitstream, with stand-ins for what is not in the repository or not RTL:
//        hvl/virtex5_prims_model.sv     DCM_ADV, PLL_BASE, ODDR, IDDR, IODELAY, ...
//        hvl/bscan_virtex5_model.sv     the three JTAG user registers
//        hvl/pcie_blk_plus_model.sv     Endpoint Block Plus v1.13, and the root port
//      and models of the board: zbt_pipelined_sram_model (ZBT SRAM, wired in the
//      board's pin order), ../../hvl/ddr2_sodimm_model (MT4HTF3264HY), an i2c_slave
//      for the CH7301C, pull-ups on the I2C buses. The boot ROM holds
//      hvl/ml505_bench_rom.hex (the Makefile copies it to sw/boot_rom.hex in the run
//      directory): a CPU loop on the SRAM, the mailbox and DDR2 that runs throughout.
//
//      Checks, in order:
//        B1 clocks and reset: both DCMs and the PLL lock; the SRAM probe finds the
//           part's write and read latency (2 and 1 SRAM cycles, as the model is
//           pipelined) and the BIST passes; then the CPU owns the SRAM.
//        B2 CH7301C: the five register writes of the power-up sequence reach the
//           part, init done without a bus error; HSYNC repeats every 800 pixels.
//        B3 DDR2: the model sees a JEDEC initialization; the calibration run after
//           it captures the four written beats at READ_SLOT 4 with the reset tap 5,
//           which is where the board read them at 150 MHz (2026-11-26).
//        B4 PCIe enumeration: IDs, class, subsystem and BAR sizes from the
//           configuration space; BARs assigned (BAR2/3 above 4 GB, so 4-DW headers).
//        B5 BAR0: the CPU's signature in mailbox word 0; mailbox and mailbox 2 words
//           written and read back, single and multi-DW.
//        B6 BAR1 (ZBT SRAM) and BAR2 (DDR2): a window of each filled, then random
//           writes (1-32 DWs, sparse first/last byte enables) and reads (1-32 DWs,
//           any byte enables, zero-length) checked against a shadow copy; some
//           written words checked in the memory models directly, which checks the
//           BAR-to-physical mapping, the SRAM address-pin order and the DDR2
//           row/bank/column split. Repeated with THROTTLE (idle receive beats and
//           trn_tdst_rdy_n back-pressure).
//        B7 requests the TLP engine must refuse: reads over 32 DWs and of length 0
//           (1024) and a locked read get UR completions; a vendor-defined message and
//           a stray completion are dropped.
//        B8 link down and up (the endpoint's TRN reset): enumerate again, BAR
//           accesses still work.
//        B9 the JTAG USER1 register (BSCAN model, chain 1): the PCIe status word
//           has the link up, bus master, bus/device numbers, signature 0xE5, and
//           write, read, UR and drop counts equal to the TLPs sent since B8.
//        B10 the CPU kept running all along: its counter in SRAM and its copy in
//           mailbox word 1 only ever step by one (checked every clock: a CPU access
//           that the PCIe traffic disturbs breaks the sequence), the program's own
//           DDR2 read-back never failed, and its DDR2 word at 0x100 follows the
//           counter; no model saw a protocol or timing error.
//      +OPS=n sets the random operations per memory in B6 (default 120); +SEED=n.
//
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ml505_board_tb;
    //-----------------------------------------------------------------------------------
    // Clocks, reset, board nets
    //-----------------------------------------------------------------------------------
    logic clk100 = 1'b0, pcie_ref = 1'b0, rst_n = 1'b0, i2c_clk = 1'b0;
    always #5.0 clk100 = ~clk100;
    initial begin #1.7; forever #5.0 pcie_ref = ~pcie_ref; end   // the slot's own 100 MHz
    always #2.5 i2c_clk = ~i2c_clk;                               // i2c_slave's sampling clock

    wire [7:0]  led;
    wire [4:0]  led_pos;
    wire [3:0]  lcd_db;
    wire        lcd_rs, lcd_rw, lcd_e, uart1_tx, uart2_tx;
    wire        iic_scl, iic_sda, dvi_scl, dvi_sda;
    wire [30:7] sram_a;
    wire        sram_cen, sram_oen, sram_wen, sram_adv, sram_clk;
    wire [3:0]  sram_ben;
    wire [31:0] sram_dq;
    wire [6:0]  sysace_mpa;
    wire        sysace_clk, sysace_cen, sysace_oen, sysace_wen;
    wire [15:0] sysace_mpd;
    wire        dvi_reset_n, dvi_clk_p, dvi_clk_n, dvi_hsync, dvi_vsync, dvi_de;
    wire [11:0] dvi_data;
    wire [12:0] ddr2_a;
    wire [1:0]  ddr2_ba, ddr2_clk, ddr2_clk_n;
    wire        ddr2_ras_n, ddr2_cas_n, ddr2_we_n, ddr2_cs_n, ddr2_cke, ddr2_odt;
    wire [7:0]  ddr2_dm, ddr2_dqs, ddr2_dqs_n;
    wire [63:0] ddr2_dq;
    wire        pcie_txp, pcie_txn;
    wire        dvi_slv_sda_oen, dvi_rx_valid;
    wire [7:0]  dvi_rx_data;

    pullup pu_iic_scl (iic_scl);
    pullup pu_iic_sda (iic_sda);
    pullup pu_dvi_scl (dvi_scl);
    pullup pu_dvi_sda (dvi_sda);
    assign dvi_sda = dvi_slv_sda_oen ? 1'bz : 1'b0;

    fpga_top dut
    (   .i_clk_100 ( clk100 ), .i_rst_n ( rst_n ), .i_btn ( 5'b0 ), .i_sw ( 8'h00 ),
        .o_led ( led ), .o_led_pos ( led_pos ),
        .o_lcd_db ( lcd_db ), .o_lcd_rs ( lcd_rs ), .o_lcd_rw ( lcd_rw ), .o_lcd_e ( lcd_e ),
        .i_ps2_clk ( 1'b1 ), .i_ps2_data ( 1'b1 ),
        .o_uart1_tx ( uart1_tx ), .i_uart1_rx ( 1'b1 ), .o_uart2_tx ( uart2_tx ), .i_uart2_rx ( 1'b1 ),
        .t_iic_scl ( iic_scl ), .t_iic_sda ( iic_sda ),
        .o_sram_a ( sram_a ), .o_sram_cen ( sram_cen ), .o_sram_oen ( sram_oen ),
        .o_sram_wen ( sram_wen ), .o_sram_ben ( sram_ben ), .o_sram_adv_ldn ( sram_adv ),
        .t_sram_dq ( sram_dq ), .o_sram_zbt_clk_out ( sram_clk ), .i_sram_zbt_clk_fb ( sram_clk ),
        .o_sysace_mpa ( sysace_mpa ), .o_sysace_clk ( sysace_clk ), .i_sysace_mpirq ( 1'b0 ),
        .o_sysace_cen ( sysace_cen ), .o_sysace_oen ( sysace_oen ), .o_sysace_wen ( sysace_wen ),
        .t_sysace_mpd ( sysace_mpd ),
        .o_dvi_reset_n ( dvi_reset_n ), .o_dvi_clk_p ( dvi_clk_p ), .o_dvi_clk_n ( dvi_clk_n ),
        .o_dvi_data ( dvi_data ), .o_dvi_hsync ( dvi_hsync ), .o_dvi_vsync ( dvi_vsync ),
        .o_dvi_de ( dvi_de ), .i_dvi_gpio1 ( 1'b0 ), .t_dvi_scl ( dvi_scl ), .t_dvi_sda ( dvi_sda ),
        .o_ddr2_a ( ddr2_a ), .o_ddr2_ba ( ddr2_ba ), .o_ddr2_ras_n ( ddr2_ras_n ),
        .o_ddr2_cas_n ( ddr2_cas_n ), .o_ddr2_we_n ( ddr2_we_n ), .o_ddr2_cs_n ( ddr2_cs_n ),
        .o_ddr2_cke ( ddr2_cke ), .o_ddr2_odt ( ddr2_odt ), .o_ddr2_clk ( ddr2_clk ),
        .o_ddr2_clk_n ( ddr2_clk_n ), .o_ddr2_dm ( ddr2_dm ), .t_ddr2_dq ( ddr2_dq ),
        .t_ddr2_dqs ( ddr2_dqs ), .t_ddr2_dqs_n ( ddr2_dqs_n ),
        .i_pcie_clk_p ( pcie_ref ), .i_pcie_clk_n ( ~pcie_ref ), .i_pcie_rxp ( 1'b0 ),
        .i_pcie_rxn ( 1'b1 ), .o_pcie_txp ( pcie_txp ), .o_pcie_txn ( pcie_txn ));

    // ZBT SRAM. o_sram_a[29 - k] carries word-address bit k (board line A(k+1)); the
    // 1 MB part has A1-A18. DQ and BW# go straight across (fpga_top's byte lanes
    // already match the part's).
    wire [17:0] sram_word;
    for (genvar k = 0; k < 18; k++) begin : G_SRAM_A
        assign sram_word[k] = sram_a[29 - k];
    end
    zbt_pipelined_sram_model #(.AW(18)) u_sram
    (   .clk ( sram_clk ), .ce_n ( sram_cen ), .we_n ( sram_wen ), .adv_ld_n ( sram_adv ),
        .oe_n ( sram_oen ), .bw_n ( sram_ben ), .a ( sram_word ), .dq ( sram_dq ));

    ddr2_sodimm_model #(.NAME("ddr2"), .RANKS(1), .A_BITS(13), .BA_BITS(2), .BANKS(4),
                        .ROW_BITS(13), .COL_BITS(10), .T_AC(4.6)) u_ddr2
    (   .ck ( ddr2_clk[0] ), .cke ( ddr2_cke ), .cs_n ( ddr2_cs_n ), .odt ( ddr2_odt ),
        .ras_n ( ddr2_ras_n ), .cas_n ( ddr2_cas_n ), .we_n ( ddr2_we_n ), .ba ( ddr2_ba ),
        .a ( ddr2_a ), .dm ( ddr2_dm ), .dq ( ddr2_dq ), .dqs ( ddr2_dqs ), .dqs_n ( ddr2_dqs_n ));

    // CH7301C: its I2C address, acknowledging, with the bytes it receives logged
    i2c_slave u_ch7301c
    (   .i_clk ( i2c_clk ), .i_rst_n ( dvi_reset_n ), .i_dev_addr ( 7'h76 ), .i_gen_call_en ( 1'b0 ),
        .i_scl ( dvi_scl ), .i_sda ( dvi_sda ), .o_scl_oen ( ), .o_sda_oen ( dvi_slv_sda_oen ),
        .o_rx_valid ( dvi_rx_valid ), .o_rx_data ( dvi_rx_data ), .o_tx_pop ( ), .i_tx_data ( 8'h00 ),
        .i_stall ( 1'b0 ), .o_addr_match ( ), .o_gen_call ( ));

    //-----------------------------------------------------------------------------------
    // Bookkeeping
    //-----------------------------------------------------------------------------------
    int errors = 0;
    bit b2_done = 1'b0;
    int ops    = 120;
    int seed   = 1;
    task automatic check(input bit cond, input string what);
        if (!cond) begin errors++; $display("[FAIL] %s (t=%0t)", what, $time); end
    endtask
    task automatic note(input string what);
        $display("[ml505_board_tb] %s (t=%0t)", what, $time);
    endtask

    logic [7:0] dvi_bytes [$];
    always @(posedge i2c_clk) if (dvi_rx_valid) dvi_bytes.push_back(dvi_rx_data);

    // The CPU program's counter (SRAM word 0x3C000, physical 0x000F_0000) only ever
    // steps by one once the program has cleared it: anything else is a write that
    // reached the wrong address or carried the wrong data.
    logic [31:0] ctr_prev;
    bit          ctr_live = 1'b0;
    int          ctr_bad  = 0;
    always @(posedge dut.w_clk) begin
        if (ctr_live && u_sram.mem[18'h3C000] != ctr_prev && u_sram.mem[18'h3C000] != ctr_prev + 1) begin
            if (ctr_bad < 4)
                $display("[FAIL] B10 CPU counter in SRAM went from %h to %h (t=%0t)", ctr_prev,
                         u_sram.mem[18'h3C000], $time);
            ctr_bad++;
        end
        if (!ctr_live && u_sram.mem[18'h3C000] == 32'd0) ctr_live = 1'b1;
        ctr_prev = u_sram.mem[18'h3C000];
    end
    // ... and the copy it writes to mailbox word 1 (APB) steps the same way
    logic [31:0] mb1_prev = '0;
    int          mb1_bad  = 0;
    always @(posedge dut.w_clk) begin
        if (dut.w_mailbox[63:32] != mb1_prev && dut.w_mailbox[63:32] != mb1_prev + 1 && mb1_prev != 0) begin
            if (mb1_bad < 4)
                $display("[FAIL] B10 mailbox word 1 went from %h to %h (t=%0t)", mb1_prev,
                         dut.w_mailbox[63:32], $time);
            mb1_bad++;
        end
        mb1_prev = dut.w_mailbox[63:32];
    end

    // +TRACE: every PCIe access on the system bus, as ml505_ahb_arb2 serves it
    bit trace = 1'b0;
    initial trace = $test$plusargs("TRACE");
    // +BUS_FROM=<ns> +BUS_TO=<ns>: the data bus, cycle by cycle, in that window
    longint bus_from = -1, bus_to = -1;
    initial begin
        void'($value$plusargs("BUS_FROM=%d", bus_from));
        void'($value$plusargs("BUS_TO=%d", bus_to));
    end
    always @(posedge dut.w_clk)
        if (bus_from >= 0 && $time >= bus_from && $time <= bus_to)
            $display("[bus] %0t arb %0d held %b | cpu sel %b tr %b a %h w %b rdy %b rd %h | bus sel %b tr %b a %h w %b rdy %b rd %h | sram %0d own_i %b",
                     $time, dut.u_data_arb.r_state, dut.u_data_arb.r_held,
                     dut.w_core_d_HSEL, dut.w_core_d_HTRANS, dut.w_core_d_HADDR, dut.w_core_d_HWRITE,
                     dut.w_core_d_HREADY, dut.w_core_d_HRDATA,
                     dut.w_cpu_d_HSEL, dut.w_cpu_d_HTRANS, dut.w_cpu_d_HADDR, dut.w_cpu_d_HWRITE,
                     dut.w_cpu_d_HREADY, dut.w_cpu_d_HRDATA, dut.u_sram_arb.r_state, dut.u_sram_arb.r_owner_is_i);

    always @(posedge dut.w_clk)
        if (trace && dut.w_pcie_req && dut.w_pcie_done)
            $display("[trace] %0t pcie %s %h size %0d data %h", $time, dut.w_pcie_wr ? "wr" : "rd",
                     dut.w_pcie_adr, dut.w_pcie_size, dut.w_pcie_wr ? dut.w_pcie_wdata : dut.w_pcie_rdata);

    // Watchdog
    initial begin
        #40ms;
        $display("[TIMEOUT] ml505_board_tb: still running at %0t", $time);
        $finish;
    end

    //-----------------------------------------------------------------------------------
    // PCIe host side (the root port is in the endpoint model)
    //-----------------------------------------------------------------------------------
    localparam logic [63:0] BAR0_BASE = 64'h0000_0000_E000_0000;
    localparam logic [63:0] BAR1_BASE = 64'h0000_0000_E010_0000;
    localparam logic [63:0] BAR2_BASE = 64'h0000_0004_0000_0000;
    localparam logic [7:0]  BUS       = 8'd3;
    localparam logic [4:0]  DEV       = 5'd0;
    int n_wr = 0, n_rd = 0, n_ur = 0, n_drop = 0;      // TLPs the engine should count

    task automatic enumerate();
        logic [31:0] v;
        check(dut.u_pcie.u_ep.cfg_rd(0) == 32'h0007_10EE, $sformatf("B4 vendor/device %h", dut.u_pcie.u_ep.cfg_rd(0)));
        v = dut.u_pcie.u_ep.cfg_rd(2);
        check(v[31:8] == 24'h05_80_00, $sformatf("B4 class code %h", v[31:8]));
        check(dut.u_pcie.u_ep.cfg_rd(11) == 32'h0505_10EE, "B4 subsystem 10EE:0505");
        for (int n = 0; n < 6; n++) dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 4 + n, 32'hFFFF_FFFF);
        v = dut.u_pcie.u_ep.cfg_rd(4); check(v == 32'hFFFF_0000, $sformatf("B4 BAR0 sizes as %h (64 KB, 32-bit)", v));
        v = dut.u_pcie.u_ep.cfg_rd(5); check(v == 32'hFFF0_0000, $sformatf("B4 BAR1 sizes as %h (1 MB, 32-bit)", v));
        v = dut.u_pcie.u_ep.cfg_rd(6); check(v == 32'hF000_000C, $sformatf("B4 BAR2 sizes as %h (256 MB, 64-bit, prefetchable)", v));
        v = dut.u_pcie.u_ep.cfg_rd(7); check(v == 32'hFFFF_FFFF, $sformatf("B4 BAR3 (upper half) %h", v));
        check(dut.u_pcie.u_ep.cfg_rd(8) == 32'd0 && dut.u_pcie.u_ep.cfg_rd(9) == 32'd0, "B4 BAR4/5 unused");
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 4, BAR0_BASE[31:0]);
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 5, BAR1_BASE[31:0]);
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 6, BAR2_BASE[31:0]);
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 7, BAR2_BASE[63:32]);
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 8, 32'd0);
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 9, 32'd0);
        dut.u_pcie.u_ep.cfg_wr(BUS, DEV, 1, 32'h0000_0006);     // memory space, bus master
    endtask

    // One write; data are little-endian words
    task automatic wr(input logic [63:0] addr, input logic [31:0] d [$], input logic [3:0] fbe,
                      input logic [3:0] lbe);
        dut.u_pcie.u_ep.mem_wr(addr, d, fbe, lbe);
        n_wr++;
    endtask
    task automatic rd(input logic [63:0] addr, input int ndw, input logic [3:0] fbe,
                      input logic [3:0] lbe, output logic [31:0] d [$]);
        bit ok;
        dut.u_pcie.u_ep.mem_rd(addr, ndw, fbe, lbe, d, ok);
        n_rd++;
        if (!ok) errors++;
    endtask
    task automatic wr1(input logic [63:0] addr, input logic [31:0] v);
        logic [31:0] d [$];
        d.push_back(v);
        wr(addr, d, 4'hF, 4'h0);
    endtask
    task automatic rd1(input logic [63:0] addr, output logic [31:0] v);
        logic [31:0] d [$];
        rd(addr, 1, 4'hF, 4'h0, d);
        v = (d.size() > 0) ? d[0] : 32'hXXXX_XXXX;
    endtask
    // Wait until every queued TLP has been delivered and served: the model, the TLP
    // engine and the clock crossing idle for 128 trn_clk cycles in a row (2 us, longer
    // than a DDR2 write takes to reach the DRAM after its bus transfer ends).
    task automatic drain();
        int quiet = 0;
        while (quiet < 128) begin
            @(posedge dut.u_pcie.u_ep.trn_clk);
            if (dut.u_pcie.u_ep.rx_idle() && dut.u_pcie.u_tlp.r_state == 0 && !dut.u_pcie.r_t_busy &&
                !dut.w_pcie_req)
                quiet++;
            else
                quiet = 0;
        end
    endtask

    //-----------------------------------------------------------------------------------
    // Memory windows with shadow copies
    //-----------------------------------------------------------------------------------
    // Byte shadows, offset within the BAR
    logic [7:0] sh1 [int];                      // BAR1 (SRAM)
    logic [7:0] sh2 [int];                      // BAR2 (DDR2)
    localparam int W1_LO = 32'h0004_0000, W1_HI = 32'h0004_1000;  // 4 KB of SRAM
    localparam int W2_LO = 32'h0123_4000, W2_HI = 32'h0123_5000;  // 4 KB of DDR2

    function automatic logic [3:0] dw_be(input int i, input int n, input logic [3:0] f, input logic [3:0] l);
        if (n == 1) return f;
        if (i == 0) return f;
        if (i == n - 1) return l;
        return 4'hF;
    endfunction

    task automatic shadow_write(input int bar, input int off, input logic [31:0] d [$],
                                input logic [3:0] fbe, input logic [3:0] lbe);
        for (int i = 0; i < d.size(); i++) begin
            logic [3:0] be = dw_be(i, d.size(), fbe, lbe);
            for (int b = 0; b < 4; b++)
                if (be[b]) begin
                    if (bar == 1) sh1[off + 4*i + b] = d[i][8*b +: 8];
                    else          sh2[off + 4*i + b] = d[i][8*b +: 8];
                end
        end
    endtask

    task automatic shadow_check(input int bar, input int off, input logic [31:0] d [$],
                                input logic [3:0] fbe, input logic [3:0] lbe, input string tag);
        int bad = 0;
        for (int i = 0; i < d.size(); i++) begin
            logic [3:0] be = dw_be(i, d.size(), fbe, lbe);
            for (int b = 0; b < 4; b++) begin
                logic [7:0] e;
                if (!be[b]) continue;
                e = (bar == 1) ? sh1[off + 4*i + b] : sh2[off + 4*i + b];
                if (d[i][8*b +: 8] !== e) begin
                    if (bad < 4)
                        $display("[FAIL] %s BAR%0d +%h byte %0d: read %h, want %h", tag, bar,
                                 off + 4*i, b, d[i][8*b +: 8], e);
                    bad++;
                end
            end
        end
        if (bad) errors++;
    endtask

    function automatic logic [63:0] bar_addr(input int bar, input int off);
        return ((bar == 1) ? BAR1_BASE : BAR2_BASE) + 64'(off);
    endfunction

    // The word a backdoor read of the memory model returns for a BAR offset
    function automatic logic [31:0] backdoor(input int bar, input int off);
        if (bar == 1) return u_sram.mem[off[19:2]];
        // DDR2 byte address = BAR2 offset: [2:0] byte, [12:3] column, [14:13] bank, [27:15] row
        begin
            logic [63:0] beat = u_ddr2.peek(0, int'(off[14:13]), int'(off[27:15]), int'(off[12:3]));
            return off[2] ? beat[63:32] : beat[31:0];
        end
    endfunction

    // Byte enables a requester may send (PCIe base spec 2.2.5): any pattern in a 1-DW
    // request, any non-zero pair for a QW-aligned 2-DW one, otherwise contiguous: the
    // first DW's enabled bytes run up to its end and the last DW's start at its start.
    task automatic legal_be(input int ndw, input int off, output logic [3:0] fbe, output logic [3:0] lbe);
        logic [3:0] f_cont [4] = '{4'hF, 4'hE, 4'hC, 4'h8};
        logic [3:0] l_cont [4] = '{4'hF, 4'h7, 4'h3, 4'h1};
        if (ndw == 1) begin
            fbe = 4'($urandom_range(1, 15)); lbe = 4'h0;
        end
        else if (ndw == 2 && off % 8 == 0) begin
            fbe = 4'($urandom_range(1, 15)); lbe = 4'($urandom_range(1, 15));
        end
        else begin
            fbe = f_cont[$urandom_range(3)]; lbe = l_cont[$urandom_range(3)];
        end
    endtask

    task automatic fill(input int bar, input int lo, input int hi);
        for (int off = lo; off < hi; off += 128) begin
            logic [31:0] d [$];
            for (int i = 0; i < 32; i++) d.push_back($urandom);
            wr(bar_addr(bar, off), d, 4'hF, 4'hF);
            shadow_write(bar, off, d, 4'hF, 4'hF);
        end
    endtask

    task automatic random_ops(input int bar, input int lo, input int hi, input int n, input string tag);
        int bad_bd = 0;
        for (int k = 0; k < n; k++) begin
            int          ndw = (($urandom_range(3) == 0) ? 32 : $urandom_range(1, 12));
            int          off = lo + 4 * $urandom_range(0, (hi - lo) / 4 - ndw);
            logic [3:0]  fbe, lbe;
            logic [31:0] d [$];
            legal_be(ndw, off, fbe, lbe);
            if ($urandom_range(1)) begin
                for (int i = 0; i < ndw; i++) d.push_back($urandom);
                wr(bar_addr(bar, off), d, fbe, lbe);
                shadow_write(bar, off, d, fbe, lbe);
            end
            else begin
                if ($urandom_range(9) == 0) begin fbe = 4'h0; ndw = 1; lbe = 4'h0; end  // zero-length read
                rd(bar_addr(bar, off), ndw, fbe, lbe, d);
                if (fbe != 4'h0) shadow_check(bar, off, d, fbe, lbe, tag);
            end
        end
        // Backdoor: every fully written word of the window, as the memory holds it
        drain();
        for (int off = lo; off < hi; off += 4) begin
            logic [31:0] e;
            for (int b = 0; b < 4; b++) e[8*b +: 8] = (bar == 1) ? sh1[off + b] : sh2[off + b];
            if (backdoor(bar, off) !== e) begin
                if (bad_bd < 4) $display("[FAIL] %s backdoor BAR%0d +%h: memory holds %h, want %h",
                                         tag, bar, off, backdoor(bar, off), e);
                bad_bd++;
            end
        end
        if (bad_bd) errors++;
    endtask

    //-----------------------------------------------------------------------------------
    // JTAG (USER1) through the BSCAN model
    //-----------------------------------------------------------------------------------
    localparam int DBG_W = 1760;
    task automatic jtag_read(input int chain, output logic [DBG_W-1:0] v);
        bscan_sim_pkg::chain = chain;
        bscan_sim_pkg::tdi   = 1'b0;
        bscan_sim_pkg::sel   = 1'b1;
        bscan_sim_pkg::capture = 1'b1;
        #20 bscan_sim_pkg::drck = 1'b1;
        #20 bscan_sim_pkg::drck = 1'b0;
        bscan_sim_pkg::capture = 1'b0;
        bscan_sim_pkg::shift   = 1'b1;
        for (int i = 0; i < DBG_W; i++) begin
            #10 v[i] = bscan_sim_pkg::tdo;
            #10 bscan_sim_pkg::drck = 1'b1;
            #20 bscan_sim_pkg::drck = 1'b0;
        end
        bscan_sim_pkg::shift = 1'b0;
        bscan_sim_pkg::sel   = 1'b0;
    endtask

    //-----------------------------------------------------------------------------------
    // Sequence
    //-----------------------------------------------------------------------------------
    initial begin
        logic [31:0]      v, c0, c1;
        logic [31:0]      d [$];
        logic [DBG_W-1:0] dbg;
        logic [127:0]     ps;
        int               tag;
        logic [2:0]       st;
        logic [31:0]      h0, h1, h2;

        void'($value$plusargs("OPS=%d", ops));
        void'($value$plusargs("SEED=%d", seed));
        void'($urandom(seed));
        $display("[ml505_board_tb] OPS=%0d SEED=%0d", ops, seed);

        #1us rst_n = 1'b1;

        // B1 clocks, probe, BIST
        wait (dut.w_sys_dcm_locked && dut.w_dcm_locked && dut.w_ddr2_pll_locked);
        note("B1 DCMs and PLL locked");
        wait (dut.w_probe_done);
        for (int i = 0; i < 4; i++)
            check(dut.w_probe_samples[32*(1 + i) +: 32] == (32'hC0DE_0000 | (i + 2)),
                  $sformatf("B1 SRAM probe sample %0d = %h (write latency 2, read latency 1)",
                            1 + i, dut.w_probe_samples[32*(1 + i) +: 32]));
        wait (dut.w_sram_bist_done);
        check(dut.w_pattern_pass && dut.w_walk_pass && !dut.w_pattern_fail && !dut.w_walk_fail,
              "B1 SRAM BIST passes");
        @(posedge dut.w_clk);
        @(posedge dut.w_clk);
        check(dut.r_cpu_run && led[6], "B1 the CPU owns the SRAM after the BIST");
        note("B1 SRAM probe and BIST done; CPU running");

        // B3 DDR2 initialization and the calibration run
        wait (dut.u_ddr2_ctrl.r_init_done);
        note("B3 DDR2 initialized");
        wait (dut.u_ddr2_ctrl.r_done);
        begin
            logic [767:0] cap;
            logic [63:0]  e [4];
            logic [63:0]  got;
            int           s;
            cap  = dut.u_ddr2_ctrl.r_cap;
            e[0] = dut.u_ddr2_ctrl.c_beat0; e[1] = dut.u_ddr2_ctrl.c_beat1;
            e[2] = dut.u_ddr2_ctrl.c_beat2; e[3] = dut.u_ddr2_ctrl.c_beat3;
            // slot s: capture cycle s / 2, Q1 (rising) for even s, Q2 for odd
            for (int b = 0; b < 4; b++) begin
                s   = 4 + b;
                got = cap[128 * (s / 2) + 64 * (s % 2) +: 64];
                check(got == e[b], $sformatf("B3 calibration beat %0d at slot %0d: %h, want %h", b, s, got, e[b]));
            end
        end


        // B2 CH7301C, alongside the rest (its I2C sequence takes about 2.7 ms)
        fork begin
            wait (dut.w_dvi_init_done || dut.w_dvi_init_bus_err);
            check(dut.w_dvi_init_done && !dut.w_dvi_init_bus_err, "B2 CH7301C init done, no bus error");
            begin
                logic [7:0] want [10] = '{8'h49, 8'hC0, 8'h21, 8'h09, 8'h33, 8'h08, 8'h34, 8'h16, 8'h36, 8'h60};
                check(dvi_bytes.size() == 10, $sformatf("B2 CH7301C received %0d bytes, want 10", dvi_bytes.size()));
                for (int i = 0; i < 10 && i < dvi_bytes.size(); i++)
                    check(dvi_bytes[i] == want[i], $sformatf("B2 CH7301C byte %0d = %h, want %h", i, dvi_bytes[i], want[i]));
            end
            begin
                realtime t0;
                @(negedge dvi_hsync); t0 = $realtime;
                @(negedge dvi_hsync);
                check($realtime - t0 > 31_990.0 && $realtime - t0 < 32_010.0,
                      $sformatf("B2 HSYNC period %0.1f ns (800 pixels at 25 MHz)", $realtime - t0));
            end
            note("B2 CH7301C configured");
            b2_done = 1'b1;
        end join_none

        // B4 enumeration
        wait (!dut.u_pcie.u_ep.trn_lnk_up_n);
        enumerate();
        note("B4 enumerated");

        // B5 BAR0: the CPU's signature, then the mailboxes
        begin
            int t;
            t = 0;
            do begin rd1(BAR0_BASE + 64'h0C0, v); t++; end while (v != 32'h600D_B005 && t < 200);
            check(v == 32'h600D_B005, $sformatf("B5 BAR0 mailbox word 0 = %h, want the CPU's 600DB005", v));
        end
        for (int w = 4; w < 16; w++) wr1(BAR0_BASE + 64'h0C0 + 64'(4*w), 32'hA000_0000 | w);
        d = {};
        for (int w = 0; w < 16; w++) d.push_back(32'hB000_0000 | (w << 8) | 32'(seed));
        wr(BAR0_BASE + 64'h180, d, 4'hF, 4'hF);                 // mailbox 2, one 16-DW write
        for (int w = 4; w < 16; w++) begin
            rd1(BAR0_BASE + 64'h0C0 + 64'(4*w), v);
            check(v == (32'hA000_0000 | w), $sformatf("B5 mailbox word %0d = %h", w, v));
        end
        rd(BAR0_BASE + 64'h180, 16, 4'hF, 4'hF, d);
        for (int w = 0; w < 16 && w < d.size(); w++)
            check(d[w] == (32'hB000_0000 | (w << 8) | 32'(seed)), $sformatf("B5 mailbox 2 word %0d = %h", w, d[w]));
        check(dut.w_mailbox2[32*5 +: 32] == (32'hB000_0500 | 32'(seed)), "B5 mailbox 2 word 5 in the RTL");
        note("B5 BAR0 done");

        // B6 memories
        fill(1, W1_LO, W1_HI);
        fill(2, W2_LO, W2_HI);
        random_ops(1, W1_LO, W1_HI, ops, "B6 SRAM");
        random_ops(2, W2_LO, W2_HI, ops, "B6 DDR2");
        note("B6 memories done");
        dut.u_pcie.u_ep.THROTTLE = 40;
        random_ops(1, W1_LO, W1_HI, ops / 2, "B6 SRAM throttled");
        random_ops(2, W2_LO, W2_HI, ops / 2, "B6 DDR2 throttled");
        dut.u_pcie.u_ep.THROTTLE = 0;
        note("B6 throttled runs done");

        // B8 link down and up; counts restart with the TRN reset
        drain();
        dut.u_pcie.u_ep.link_reset(200);
        n_wr = 0; n_rd = 0; n_ur = 0; n_drop = 0;
        v = dut.u_pcie.u_ep.cfg_rd(1);
        check(v[1] == 1'b0, "B8 the link reset cleared memory space enable");
        enumerate();
        wr1(BAR1_BASE + 64'(W1_LO), 32'h1234_5678);
        rd1(BAR1_BASE + 64'(W1_LO), v);
        check(v == 32'h1234_5678, $sformatf("B8 BAR1 after the link reset: %h", v));
        rd1(BAR0_BASE + 64'h0C0, v);
        check(v == 32'h600D_B005, "B8 BAR0 after the link reset");
        note("B8 link reset done");

        // B7 requests to refuse
        begin
            logic [31:0] q [$];
            // a read of 33 DWs, one of 1024 (length 0)
            dut.u_pcie.u_ep.mem_rd_req(BAR1_BASE + 64'h100, 33, 4'hF, 4'hF, tag);
            dut.u_pcie.u_ep.cpl_wait(tag, st, d, h0, h1, h2);
            check(st == 3'b001 && h0[30] == 1'b0, $sformatf("B7 33-DW read: status %0d, fmt %b (UR, no data)", st, h0[30:29]));
            check(h1[31:16] == {BUS, DEV, 3'd0} && h2[15:8] == 8'(tag), "B7 UR completer ID and tag");
            n_ur++;
            q = {32'h0000_0000, 32'h0000_00FF | (32'(tag + 1) << 8), BAR1_BASE[31:0]};
            dut.u_pcie.u_ep.r_tag = (tag + 2) % 32;
            dut.u_pcie.u_ep.send_tlp(q, 7'b0000010);
            dut.u_pcie.u_ep.cpl_wait(tag + 1, st, d, h0, h1, h2);
            check(st == 3'b001, $sformatf("B7 1024-DW read: status %0d (UR)", st));
            n_ur++;
            // locked read (MRdLk)
            q = {32'h0100_0001, 32'h0000_000F | (32'(tag + 2) << 8), BAR1_BASE[31:0]};
            dut.u_pcie.u_ep.r_tag = (tag + 3) % 32;
            dut.u_pcie.u_ep.send_tlp(q, 7'b0000010);
            dut.u_pcie.u_ep.cpl_wait(tag + 2, st, d, h0, h1, h2);
            check(st == 3'b001, $sformatf("B7 locked read: status %0d (UR)", st));
            n_ur++;
            // vendor-defined message (type 1, routed locally), and a stray completion
            q = {32'h3400_0000, 32'h0000_007F, 32'h0000_0000, 32'h0000_0000};
            dut.u_pcie.u_ep.send_tlp(q, 7'b0000000);
            n_drop++;
            q = {32'h4A00_0001, 32'h0000_0004, {BUS, DEV, 3'd0, 8'h55, 8'h00}, 32'hCAFE_F00D};
            dut.u_pcie.u_ep.send_tlp(q, 7'b0000000);
            n_drop++;
            drain();
            rd1(BAR1_BASE + 64'(W1_LO), v);
            check(v == 32'h1234_5678, "B7 the engine still serves reads afterwards");
        end
        note("B7 refused requests done");

        // B9 the JTAG status register
        drain();
        jtag_read(1, dbg);
        ps = dbg[1663:1536];
        check(ps[0] && ps[1], $sformatf("B9 JTAG: link up %b, TRN out of reset %b", ps[0], ps[1]));
        check(ps[7], "B9 JTAG: bus master enabled");
        check(ps[15:8] == BUS && ps[20:16] == DEV && ps[23:21] == 3'd0, $sformatf("B9 JTAG: bus %0d device %0d", ps[15:8], ps[20:16]));
        check(ps[39:24] == 16'h0006, $sformatf("B9 JTAG: command register %h", ps[39:24]));
        check(ps[55:40] == 16'h1011, $sformatf("B9 JTAG: link status %h", ps[55:40]));
        check(ps[127:120] == 8'hE5, "B9 JTAG: signature 0xE5");
        check(int'(ps[71:56]) == n_wr, $sformatf("B9 JTAG: %0d writes counted, %0d sent", ps[71:56], n_wr));
        check(int'(ps[87:72]) == n_rd, $sformatf("B9 JTAG: %0d reads counted, %0d sent", ps[87:72], n_rd));
        check(int'(ps[103:88]) == n_ur, $sformatf("B9 JTAG: %0d UR completions counted, want %0d", ps[103:88], n_ur));
        check(int'(ps[119:104]) == n_drop, $sformatf("B9 JTAG: %0d dropped TLPs counted, want %0d", ps[119:104], n_drop));
        check(dbg[1743:1736] == 8'hC2, $sformatf("B9 JTAG: diagnostics signature %h", dbg[1743:1736]));
        check(dbg[511:496] == 16'h5A3C, "B9 JTAG: debug register signature 0x5A3C");
        note("B9 JTAG status checked");

        // B10 the CPU
        rd1(BAR0_BASE + 64'h0C4, c0);
        repeat (20) rd1(BAR0_BASE + 64'h0C0, v);
        rd1(BAR0_BASE + 64'h0C4, c1);
        check(c1 != c0, $sformatf("B10 the CPU's counter advances (%0d, then %0d)", c0, c1));
        check(ctr_live && ctr_bad == 0, $sformatf("B10 the counter word only stepped by one (%0d bad steps)", ctr_bad));
        check(mb1_bad == 0, $sformatf("B10 mailbox word 1 only stepped by one (%0d bad steps)", mb1_bad));
        rd1(BAR0_BASE + 64'h0C8, v);
        check(v == 32'd0, $sformatf("B10 no CPU read-back error (mailbox word 2 = %h)", v));
        rd1(BAR0_BASE + 64'h0C0, v);
        check(v == 32'h600D_B005, "B10 the CPU's signature is intact");
        rd1(BAR2_BASE + 64'h100, v);
        check(v - c1 < 32'd100, $sformatf("B10 DDR2 0x100 = %0d, near the counter %0d", v, c1));
        check(dut.u_pcie.u_ep.errors == 0, $sformatf("B10 PCIe model: %0d errors", dut.u_pcie.u_ep.errors));
        check(u_ddr2.errors == 0, $sformatf("B10 DDR2 model: %0d errors", u_ddr2.errors));
        check(u_sram.errors == 0, $sformatf("B10 ZBT model: %0d errors", u_sram.errors));
        note($sformatf("B10 counter %0d; DDR2 model %0d ACT %0d RD %0d WR %0d REF; ZBT %0d RD %0d WR; %0d TLPs in, %0d out",
                       c1, u_ddr2.n_act, u_ddr2.n_rd, u_ddr2.n_wr, u_ddr2.n_ref, u_sram.n_rd, u_sram.n_wr,
                       dut.u_pcie.u_ep.rx_tlps, dut.u_pcie.u_ep.tx_tlps));

        wait (b2_done);
        if (errors == 0) $display("[ml505_board_tb] SIMULATION PASS");
        else             $display("[ml505_board_tb] SIMULATION FAIL: %0d errors", errors);
        $finish;
    end
endmodule : ml505_board_tb
`default_nettype wire
