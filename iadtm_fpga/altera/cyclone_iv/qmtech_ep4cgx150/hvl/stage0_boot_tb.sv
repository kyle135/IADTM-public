//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        stage0_boot_tb.sv
//  Module:      stage0_boot_tb
//
//  Description:
//      Boots fpga_top from reset with a software image in both boot ROM copies. For the
//      simulator, hvl/sys_pll_model.sv replaces the ALTPLL and hvl/sdram_model.sv is on
//      the SDRAM #1 pins. Modes:
//
//        +MODE=bfm                  No core on the buses: bus-functional models drive
//                                   fpga_top's CPU-side i_ and d_ nets with
//                                   instruction_memory's and data_memory's timing, as a
//                                   parking arbiter presents it (HSEL = HTRANS[1]), and
//                                   check fpga_top's boot ROM decode on both ports:
//                                   on i_, random line refills from the ROM and single
//                                   SDRAM fetches (address phase held until HREADY, as
//                                   BUG-026 needs); on d_, random ROM reads of every
//                                   size interleaved with SDRAM writes and reads,
//                                   including reads just above the 16 KB ROM window.
//                                   ROM reads must return the image word; SDRAM reads
//                                   must return the bytes last written, including when
//                                   instruction and data requests contend concurrently.
//                                   `make stage0_boot_check` runs this mode.
//        +MODE=stage0 +CORES=1      sw/src/main.c, the image the board build puts in
//                                   the ROM. Passes when core 0 runs main up to its
//                                   first UART accesses: a write of 9600 to BAUD
//                                   (0x1000_0084), then a read of STATUS (0x1000_008C).
//        +MODE=stage0 +CORES=2      the same image on core 1 alone, released by the
//                                   bench (CORE_RUN forced to 0011, START_PC[1] left 0).
//                                   Passes when core 1 reads START_PC, reaches park and
//                                   stays there.
//        +MODE=dport_test +CORES=1  sw/src/bootrom_dport_test.c on core 0. Passes when
//                                   it stores an error count of 0 and then DONE_MAGIC
//                                   at 0x01FE_0000 / 0x01FE_0004.
//        +MODE=dcache +CORES=f      sw/src/dctest.c (FEAT-015 D-cache test) on all
//                                   four cores: core 0 runs the single-core tests,
//                                   then releases cores 1-3 through START_PC/CORE_RUN
//                                   for message passing and LL/SC counters through
//                                   cached memory. Passes when it stores an error
//                                   count of 0 and then DONE_MAGIC, as dport_test does.
//                                   Run with the D-caches off and on (parameter
//                                   DCACHE_ENABLE): `make dcache_board_check`. With
//                                   them on, warm cached loads must be faster than
//                                   cold and uncached ones (timing words after
//                                   DONE_MAGIC). Cores 1-3 may fetch anywhere in the
//                                   ROM and use the data port; core 0's SDRAM reads
//                                   are not checked in the shared window
//                                   0x0030_0000-0x0031_FFFF, which other cores write.
//        +MODE=fetchcpi +CORES=1    sw/src/fetchcpi.c (FEAT-039/042) on core 0: the
//                                   fetch-CPI kernels, generated as code in SDRAM and
//                                   run from kseg0 and kseg1. Passes when it stores 0
//                                   and DONE_MAGIC; the call overhead and each kernel's
//                                   cold and warm cycles (the words after DONE_MAGIC)
//                                   are printed for comparison with the board. Core 0
//                                   may refill instructions from SDRAM, and each word
//                                   must match the bytes it last wrote there.
//                                   `make fetchcpi_board_check`.
//        +MODE=perfcnt +CORES=f     sw/src/perfcnt.c (FEAT-026, CP0 performance
//                                   counters; FEAT-044, PRId/Config/Config1) on core 0,
//                                   with core 1 released for the other-core-store event
//                                   and cores 1-3 to report their PRId, Config, Config1
//                                   and EBase. As dcache for cores 1-3 and
//                                   the shared window, and as fetchcpi for core 0's
//                                   instruction refills from SDRAM; core 0 may take
//                                   interrupts (ExcCode 0, the counter-overflow test)
//                                   and no other exception. Passes when it stores 0 and
//                                   DONE_MAGIC. `make perfcnt_board_check`.
//        +MODE=uart +CORES=1        sw/src/main.c end to end over the UART pins. A
//                                   CP2102 model on O_UART_TXD / I_UART_RXD at 9600
//                                   8N1 decodes every byte the core sends (start bit,
//                                   8 data bits, stop bit). Passes when the received
//                                   text is exactly main.c's banner, followed, after
//                                   the model types UART_ECHO_IN back to back, by
//                                   exactly UART_ECHO_OUT. `make uart_echo_check`.
//
//      +CORES is a hex mask of the cores connected to the buses. The others are held
//      off both arbiters (their HTRANS forced to IDLE) and not checked. A single-core
//      run uses the normal instruction arbiter; +CORES=f exercises all four cores
//      contending for the shared instruction bus.
//
//      Checks, for the connected cores:
//        - each core's first instruction fetch is the reset vector 0x1FC0_0000, and
//          every instruction word it captures is the image word for that address;
//        - no core takes an exception;
//        - cores 1-3 never fetch at or above 0x1FC0_0100 (crt0 parks them at +PARK,
//          below that), make no data-port transfer but a read of their own START_PC
//          (mips32_1x4_irq_ctrl), and end executing park;
//        - every core, connected or not, makes no instruction request while CORE_RUN
//          holds it in reset (fpga_top sets CORE_RUN_RESET = 0001);
//        - core 0 executes +MAIN; every data-port read it completes returns the image
//          word (boot ROM window) or the bytes last written there (SDRAM #1); every
//          access is to the boot ROM, SDRAM #1 or the APB window, or crt0's read of its
//          own START_PC (mips32_1x4_irq_ctrl, 0 since reset: main still runs);
//        - sdram_model reports no protocol or timing violation.
//
//      The bench holds KEY0 (I_RST_N) down for KEY0_HOLD_NS from power-up, longer than
//      the PLL model takes to lock, and checks that the PLL stays unlocked while it is
//      held and is locked at the end of the run. The APB data the bridge forwards is
//      reported, not checked (BUG-023).
//
//  Date:        2026-10-31
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module stage0_boot_tb
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter string HEX_FILE = "boot_rom.hex", // image for fpga_top's boot ROMs and the bench model
    parameter bit DCACHE_ENABLE = 1'b1      // fpga_top's D-caches, on as on the board (make dcache_board_check also builds 0)
);
    localparam int          ROM_WORDS   = 4096;
    localparam logic [31:0] ROM_BASE    = 32'h1FC0_0000;
    localparam logic [31:0] PARK_LIMIT  = 32'h1FC0_0100;
    localparam logic [31:0] START_PC_BASE = 32'h1FFE_0080; // mips32_1x4_irq_ctrl START_PC[0] (physical)
    localparam logic [31:0] UART_BAUD   = 32'h1000_0084;
    localparam logic [31:0] UART_STATUS = 32'h1000_008C;
    localparam logic [31:0] RESULT_ERR  = 32'h01FE_0000;
    localparam logic [31:0] RESULT_DONE = 32'h01FE_0004;
    localparam logic [31:0] DONE_MAGIC  = 32'h600D_F00D;
    localparam int          FETCHCPI_KERNEL [6] = '{1, 2, 3, 6, 4, 5}; // fetchcpi.c kernels[1..6]
    localparam logic [31:0] SHARED_LO   = 32'h0030_0000;  // dctest.c SHARED_PHYS and CTRL_PHYS
    localparam logic [31:0] SHARED_HI   = 32'h0032_0000;
    localparam int          PARKED_US   = 50;   // run time when core 0 is not connected
    localparam int          KEY0_HOLD_NS = 2000; // KEY0 held from power-up (PLL model locks in 1 us)
    localparam int          UART_BAUD_RATE = 9600;
    localparam real         UART_BIT_NS = 1.0e9 / UART_BAUD_RATE;
    // main.c's banner as it reaches the wire (uart_puts sends "\r\n" for each "\n")
    localparam string       UART_BANNER = {"\r\nIADTM MIPS32 stage1 ready\r\n",
                                           "UART @ 0x10000080 (TXDATA=0x00 STATUS=0x0C RXDATA=0x10)\r\n",
                                           "Type to echo:\r\n"};
    localparam string       UART_ECHO_IN  = "mips32_1x4\r";
    localparam string       UART_ECHO_OUT = "mips32_1x4\r\n";  // main.c echoes CR as CR LF

    //-----------------------------------------------------------------------------------
    // fpga_top and its board models
    //-----------------------------------------------------------------------------------
    logic I_CLK   = 1'b0;
    logic I_RST_N = 1'b0;                   // KEY0 pressed
    logic uart_rxd = 1'b1;                  // CP2102 TXD -> FPGA RXD, idle high

    wire [3:0]  O_LEDS;
    wire        O_SD_CLK, O_SD_CKE, O_SD_CS_N, O_SD_RAS_N, O_SD_CAS_N, O_SD_WE_N;
    wire        O_SD_LDQM, O_SD_UDQM;
    wire [1:0]  O_SD_BS;
    wire [12:0] O_SD_A;
    wire [15:0] T_SD_DQ;
    wire        O_VGA_HSYNC, O_VGA_VSYNC;
    wire [3:0]  O_VGA_R, O_VGA_G, O_VGA_B;
    wire        O_UART_TXD, O_UART_GND;
    wire        O_FLASH_CS_N, O_FLASH_CLK;
    wire [3:0]  T_FLASH_IO;
    wire        O_SD_CARD_CLK;
    wire        T_SD_CARD_CMD;
    wire [3:0]  T_SD_CARD_DAT;
    wire        O_SD2_CLK, O_SD2_CS_N, O_SD2_RAS_N, O_SD2_CAS_N, O_SD2_WE_N;
    wire        O_SD2_LDQM, O_SD2_UDQM;
    wire [1:0]  O_SD2_BS;
    wire [12:0] O_SD2_A;
    wire [15:0] T_SD2_DQ;
    wire        O_BEEP;

    pullup (T_SD_CARD_CMD);
    for (genvar g = 0; g < 4; g++) begin : G_PULLUPS
        pullup (T_FLASH_IO[g]);
        pullup (T_SD_CARD_DAT[g]);
    end

    always #10 I_CLK = ~I_CLK;              // 50 MHz board oscillator

    fpga_top #(.BOOT_ROM_HEX(HEX_FILE), .DCACHE_ENABLE(DCACHE_ENABLE)) u_dut (
        .I_CLK(I_CLK), .I_RST_N(I_RST_N), .O_LEDS(O_LEDS), .I_CKEY(4'hF),
        .O_SD_CLK(O_SD_CLK), .O_SD_CKE(O_SD_CKE), .O_SD_CS_N(O_SD_CS_N),
        .O_SD_RAS_N(O_SD_RAS_N), .O_SD_CAS_N(O_SD_CAS_N), .O_SD_WE_N(O_SD_WE_N),
        .O_SD_LDQM(O_SD_LDQM), .O_SD_UDQM(O_SD_UDQM), .O_SD_BS(O_SD_BS), .O_SD_A(O_SD_A),
        .T_SD_DQ(T_SD_DQ),
        .O_VGA_HSYNC(O_VGA_HSYNC), .O_VGA_VSYNC(O_VGA_VSYNC),
        .O_VGA_R(O_VGA_R), .O_VGA_G(O_VGA_G), .O_VGA_B(O_VGA_B),
        .O_UART_TXD(O_UART_TXD), .I_UART_RXD(uart_rxd), .O_UART_GND(O_UART_GND),
        .O_FLASH_CS_N(O_FLASH_CS_N), .O_FLASH_CLK(O_FLASH_CLK), .T_FLASH_IO(T_FLASH_IO),
        .O_SD_CARD_CLK(O_SD_CARD_CLK), .T_SD_CARD_CMD(T_SD_CARD_CMD), .T_SD_CARD_DAT(T_SD_CARD_DAT),
        .O_SD2_CLK(O_SD2_CLK), .O_SD2_CS_N(O_SD2_CS_N), .O_SD2_RAS_N(O_SD2_RAS_N),
        .O_SD2_CAS_N(O_SD2_CAS_N), .O_SD2_WE_N(O_SD2_WE_N), .O_SD2_LDQM(O_SD2_LDQM),
        .O_SD2_UDQM(O_SD2_UDQM), .O_SD2_BS(O_SD2_BS), .O_SD2_A(O_SD2_A), .T_SD2_DQ(T_SD2_DQ),
        .O_BEEP(O_BEEP), .I_IR(1'b1));

    // SDRAM #1: 256 Mbit x16 (13 row, 9 column, 4 banks) at the controller's pins.
    wire [15:0] m_dq;
    wire        m_oe;
    int         n_viol, n_act, n_read, n_write, n_ref, n_wbeat;
    sdram_model #(.COL_BITS(9), .NAME("sdram1")) u_sdram1 (
        .clk(O_SD_CLK), .cke(O_SD_CKE), .cs_n(O_SD_CS_N), .ras_n(O_SD_RAS_N),
        .cas_n(O_SD_CAS_N), .we_n(O_SD_WE_N), .ldqm(O_SD_LDQM), .udqm(O_SD_UDQM),
        .ba(O_SD_BS), .a(O_SD_A), .dq_in(T_SD_DQ), .ctl_oe(u_dut.u_sdram_controller.r_dq_oe),
        .dq_out(m_dq), .dq_oe(m_oe), .n_viol(n_viol), .n_act(n_act), .n_read(n_read),
        .n_write(n_write), .n_ref(n_ref), .n_wbeat(n_wbeat));
    assign T_SD_DQ = m_oe ? m_dq : 16'hzzzz;

    // SDRAM #2: the Tang module, 512 Mbit x16 (13 row, 10 column with the die select, 4
    // banks), at apb_sdram's controller pins. The module ties CKE high from power-up.
    logic       sd2_cke = 1'b0;
    initial #1 sd2_cke = 1'b1;
    wire [15:0] m2_dq;
    wire        m2_oe;
    int         n_viol2, n_act2, n_read2, n_write2, n_ref2, n_wbeat2;
    sdram_model #(.COL_BITS(10), .NAME("sdram2")) u_sdram2 (
        .clk(O_SD2_CLK), .cke(sd2_cke), .cs_n(O_SD2_CS_N), .ras_n(O_SD2_RAS_N),
        .cas_n(O_SD2_CAS_N), .we_n(O_SD2_WE_N), .ldqm(O_SD2_LDQM), .udqm(O_SD2_UDQM),
        .ba(O_SD2_BS), .a(O_SD2_A), .dq_in(T_SD2_DQ),
        .ctl_oe(u_dut.u_apb_peripherals.u_apb_sdram.g_ctrl.u_sdram_ctrl.r_dq_oe),
        .dq_out(m2_dq), .dq_oe(m2_oe), .n_viol(n_viol2), .n_act(n_act2), .n_read(n_read2),
        .n_write(n_write2), .n_ref(n_ref2), .n_wbeat(n_wbeat2));
    assign T_SD2_DQ = m2_oe ? m2_dq : 16'hzzzz;

    //-----------------------------------------------------------------------------------
    // Run options and the image model
    //-----------------------------------------------------------------------------------
    wire clk = u_dut.w_clk_25mhz;           // CPU clock

    string       mode = "stage0";
    logic [3:0]  cores = 4'b0001;
    logic [31:0] main_addr, park_addr;
    int          timeout_us = 6000;
    logic [31:0] img [0:ROM_WORDS-1];
    logic [7:0]  sdram_shadow [logic [31:0]];  // SDRAM #1 bytes written, by physical address

    int n_fail = 0;
    function automatic void fail(input string msg);
        n_fail++;
        if (n_fail <= 20) $display("[FAIL] %0d ns: %s", $time, msg);
    endfunction

    initial begin
        void'($value$plusargs("MODE=%s", mode));
        void'($value$plusargs("CORES=%h", cores));
        if (!$value$plusargs("TIMEOUT_US=%d", timeout_us) && mode == "uart")
            timeout_us = 250_000;           // ~115 characters at 9600 baud take ~120 ms
        else if (!$value$plusargs("TIMEOUT_US=%d", timeout_us) && (mode == "dcache" || mode == "perfcnt"))
            timeout_us = 200_000;
        if (!$value$plusargs("MAIN=%h", main_addr)) $fatal(1, "+MAIN=<hex address of main> is required");
        if (!$value$plusargs("PARK=%h", park_addr)) $fatal(1, "+PARK=<hex address of park> is required");
        if ((park_addr & 32'h1FFF_FFFF) >= PARK_LIMIT)
            $fatal(1, "park (%08h) is not below the bench's parked-range limit %08h", park_addr, PARK_LIMIT);
        if (mode == "bfm") cores = 4'b0000;
        else if (cores == 4'b0000) $fatal(1, "+CORES selects no core");
        for (int i = 0; i < ROM_WORDS; i++) img[i] = 32'h0;
        $readmemh(HEX_FILE, img);
    end

    // Hold the cores outside +CORES off both arbiters.
    initial begin
        #1;
        if (!cores[1]) begin force u_dut.u_cpu.w_ic_HTRANS[1] = 2'b00; force u_dut.u_cpu.w_cpu_d_HTRANS[1] = 2'b00; end
        if (!cores[2]) begin force u_dut.u_cpu.w_ic_HTRANS[2] = 2'b00; force u_dut.u_cpu.w_cpu_d_HTRANS[2] = 2'b00; end
        if (!cores[3]) begin force u_dut.u_cpu.w_ic_HTRANS[3] = 2'b00; force u_dut.u_cpu.w_cpu_d_HTRANS[3] = 2'b00; end
        if (!cores[0]) begin force u_dut.u_cpu.w_ic_HTRANS[0] = 2'b00; force u_dut.u_cpu.w_cpu_d_HTRANS[0] = 2'b00; end
        // Core 0 releases nobody but in dctest; with core 0 off the buses the bench
        // releases the connected cores itself (START_PC stays 0, so crt0 parks them).
        if (!cores[0] && mode != "bfm") force u_dut.u_cpu.w_core_run = cores | 4'b0001;
    end

    // A core held in reset by CORE_RUN makes no instruction request (checked before the
    // forces above, on the core's own outputs).
    for (genvar k = 1; k < 4; k++) begin : G_HELD
        always @(posedge clk)
            if (u_dut.w_rst_n_25mhz && !u_dut.u_cpu.w_core_run[k] && u_dut.u_cpu.w_cpu_i_HTRANS[k][1])
                fail($sformatf("core %0d: instruction request while CORE_RUN holds it in reset", k));
    end

    //-----------------------------------------------------------------------------------
    // Instruction fetches (16-byte lines) and execution, per connected core
    //-----------------------------------------------------------------------------------
    logic [3:0]  first_fetch_seen = '0;
    logic        main_reached     = 1'b0;
    logic [31:0] last_ex_pc [4];
    int          n_beats [4] = '{0, 0, 0, 0};

    for (genvar k = 0; k < 4; k++) begin : G_CORE
        wire [31:0] haddr  = u_dut.u_cpu.w_cpu_i_HADDR[k];
        wire        htrans = u_dut.u_cpu.w_cpu_i_HTRANS[k][1];
        wire        hready = u_dut.u_cpu.w_cpu_i_HREADY[k];
        wire        d_req  = u_dut.u_cpu.w_cpu_d_HTRANS[k][1];
        wire [31:0] ex_pc  = u_dut.u_cpu.CPU_CORES[k].u_cpu.ex_pc;
        wire        exc    = u_dut.u_cpu.CPU_CORES[k].u_cpu.exception_taken;
        wire [4:0]  exc_cd = u_dut.u_cpu.CPU_CORES[k].u_cpu.exc_code;
        wire [31:0] exc_va = u_dut.u_cpu.CPU_CORES[k].u_cpu.exc_bad_vaddr;
        wire [31:0] exc_to = u_dut.u_cpu.CPU_CORES[k].u_cpu.exception_vector;
        // instruction_memory line refill: a beat is captured in S_DATA with HREADY high
        wire        beat   = (u_dut.u_cpu.CPU_CORES[k].u_cpu.u_instruction_memory.state_r == 2'b10) && hready;
        wire [31:0] beat_a = u_dut.u_cpu.CPU_CORES[k].u_cpu.u_instruction_memory.refill_addr_c;
        wire [31:0] beat_d = u_dut.u_cpu.w_cpu_i_HRDATA[k];
        always @(posedge clk) if (u_dut.w_rst_n_25mhz && cores[k]) begin
            // A bubble's ex_pc means nothing (one word before the fetch PC), so keep the last instruction's
            if (u_dut.u_cpu.CPU_CORES[k].u_cpu.ex_valid) last_ex_pc[k] <= ex_pc;
            if (htrans && hready) begin
                if (!first_fetch_seen[k]) begin
                    first_fetch_seen[k] <= 1'b1;
                    if (haddr !== ROM_BASE)
                        fail($sformatf("core %0d: first fetch %08h, not the reset vector %08h", k, haddr, ROM_BASE));
                end
                if (k != 0 && (haddr < ROM_BASE || haddr >= ((mode == "dcache" || mode == "perfcnt") ? ROM_BASE + 4 * ROM_WORDS : PARK_LIMIT)))
                    fail($sformatf("core %0d: fetched %08h, outside the parked range", k, haddr));
            end
            if (beat) begin
                n_beats[k]++;
                if ((mode == "fetchcpi" || mode == "perfcnt") && k == 0 && beat_a < 32'h0200_0000) begin
                    // A line refill also fetches words fetchcpi never wrote; check the written bytes
                    logic bad;
                    bad = 1'b0;
                    for (int b = 0; b < 4; b++)
                        if (sdram_shadow.exists({beat_a[31:2], 2'(b)}) &&
                            beat_d[8*b +: 8] !== sdram_shadow[{beat_a[31:2], 2'(b)}]) bad = 1'b1;
                    if (bad) fail($sformatf("core 0: instruction refill %08h returned %08h, not the code written there", beat_a, beat_d));
                end else if (beat_a[31:14] != ROM_BASE[31:14])
                    fail($sformatf("core %0d: instruction refill from %08h, outside the boot ROM", k, beat_a));
                else if (beat_d !== img[beat_a[13:2]])
                    fail($sformatf("core %0d: instruction refill %08h returned %08h, image has %08h",
                                   k, beat_a, beat_d, img[beat_a[13:2]]));
            end
            // perfcnt's overflow test: core 0 takes an interrupt and returns with ERET (both
            // redirect with ExcCode 0); nothing else may
            if (exc && !(mode == "perfcnt" && k == 0 && exc_cd == 5'd0))
                fail($sformatf("core %0d: exception at EX PC %08h: ExcCode %0d, BadVAddr %08h, vector %08h",
                               k, ex_pc, exc_cd, exc_va, exc_to));
            if (k == 0 && ex_pc == main_addr)
                main_reached <= 1'b1;
            // The only data access a secondary core makes is the read of its START_PC
            if (k != 0 && d_req && mode != "dcache" && mode != "perfcnt" && (u_dut.u_cpu.w_cpu_d_HWRITE[k] ||
                                    u_dut.u_cpu.w_cpu_d_HADDR[k] != START_PC_BASE + 32'(4 * k)))
                fail($sformatf("core %0d: data-port transfer at %08h (write %0b), not a read of its START_PC",
                               k, u_dut.u_cpu.w_cpu_d_HADDR[k], u_dut.u_cpu.w_cpu_d_HWRITE[k]));
        end
    end

    //-----------------------------------------------------------------------------------
    // SDRAM sequencer (fpga_top SDRAM_ARB): CPU clock cycles per transaction, from the
    // cycle a port wins the idle sequencer to its done pulse, by port and direction
    // (reported in +MODE=fetchcpi for FEAT-042).
    //-----------------------------------------------------------------------------------
    int          sq_start = -1, sq_cyc = 0, sq_kind = 0;    // kind: 0 i_ read, 1 d_ read, 2 d_ write
    int          sq_n [3] = '{0, 0, 0}, sq_sum [3] = '{0, 0, 0};
    int          sq_min [3] = '{1 << 30, 1 << 30, 1 << 30}, sq_max [3] = '{0, 0, 0};
    always @(posedge clk) if (u_dut.w_rst_n_25mhz) begin
        sq_cyc <= sq_cyc + 1;
        if (u_dut.r_sdram_state == 3'd0 && (u_dut.w_i_win || u_dut.w_d_win)) begin
            sq_start <= sq_cyc;
            sq_kind  <= u_dut.w_i_win ? 0 : (u_dut.w_cpu_d_HWRITE ? 2 : 1);
        end
        if ((u_dut.r_sdram_done_i || u_dut.r_sdram_done_d) && sq_start >= 0) begin
            int d;
            d = sq_cyc - sq_start;
            sq_n[sq_kind]++; sq_sum[sq_kind] += d;
            if (d < sq_min[sq_kind]) sq_min[sq_kind] = d;
            if (d > sq_max[sq_kind]) sq_max[sq_kind] = d;
        end
    end

    // +SQTRACE[=from_ns]: print the sequencer's transactions, line-read beats and responses
    longint sq_trace_from = -1;
    initial if ($test$plusargs("SQTRACE")) if (!$value$plusargs("SQTRACE=%d", sq_trace_from)) sq_trace_from = 0;
    always @(posedge clk) if (sq_trace_from >= 0 && $time >= sq_trace_from && u_dut.w_rst_n_25mhz) begin
        if ($test$plusargs("SQCYC"))
            $display("[sqc] %0t st %0d iHSEL %b iHTRANS %b iHADDR %08h iHREADY %b done_i %b rdata %08h | core0 im st %0d hready %b haddr %08h htrans %b",
                     $time, u_dut.r_sdram_state, u_dut.w_cpu_i_HSEL, u_dut.w_cpu_i_HTRANS, u_dut.w_cpu_i_HADDR,
                     u_dut.w_i_HREADY, u_dut.r_sdram_done_i, u_dut.w_i_HRDATA_mux,
                     u_dut.u_cpu.CPU_CORES[0].u_cpu.u_instruction_memory.state_r, u_dut.u_cpu.w_cpu_i_HREADY[0],
                     u_dut.u_cpu.w_cpu_i_HADDR[0], u_dut.u_cpu.w_cpu_i_HTRANS[0]);
        if (u_dut.r_sdram_state == 3'd0 && (u_dut.w_i_win || u_dut.w_d_win))
            $display("[sq] %0t win %s %08h %s sz%0d | lb tag %05h v %b fill %b", $time, u_dut.w_i_win ? "i" : "d",
                     u_dut.w_i_win ? u_dut.w_cpu_i_HADDR : u_dut.w_cpu_d_HADDR,
                     (u_dut.w_i_win ? u_dut.w_cpu_i_HWRITE : u_dut.w_cpu_d_HWRITE) ? "W" : "R",
                     u_dut.w_i_win ? u_dut.w_cpu_i_HSIZE : u_dut.w_cpu_d_HSIZE,
                     u_dut.r_lb_tag, u_dut.r_lb_valid, u_dut.r_lb_filling);
        if (u_dut.r_sdram_cmd_valid)
            $display("[sq] %0t cmd %s addr %07h len %0d wdata %04h xact_wdata %08h", $time,
                     u_dut.r_sdram_cmd_write ? "W" : "R", u_dut.r_sdram_cmd_addr, u_dut.r_sdram_cmd_len,
                     u_dut.r_sdram_cmd_wdata, u_dut.r_sdram_xact_wdata);
        if (u_dut.w_sdram1_rd_valid)
            $display("[sq] %0t beat %0d %04h", $time, u_dut.w_sdram1_rd_beat, u_dut.w_sdram1_rd_data);
        if (u_dut.r_sdram_done_i || u_dut.r_sdram_done_d)
            $display("[sq] %0t done %s i %08h d %08h", $time, u_dut.r_sdram_done_i ? "i" : "d",
                     u_dut.r_sdram_i_rdata, u_dut.r_sdram_d_rdata);
    end

    //-----------------------------------------------------------------------------------
    // Core 0 data port: record each accepted address phase and check its data phase
    //-----------------------------------------------------------------------------------
    wire [31:0] d_haddr  = u_dut.u_cpu.w_cpu_d_HADDR[0];
    wire        d_htrans = u_dut.u_cpu.w_cpu_d_HTRANS[0][1];
    wire        d_hwrite = u_dut.u_cpu.w_cpu_d_HWRITE[0];
    wire [2:0]  d_hsize  = u_dut.u_cpu.w_cpu_d_HSIZE[0];
    wire [31:0] d_hwdata = u_dut.u_cpu.w_cpu_d_HWDATA[0];
    wire [31:0] d_hrdata = u_dut.u_cpu.w_cpu_d_HRDATA[0];
    wire        d_hready = u_dut.u_cpu.w_cpu_d_HREADY[0];
    wire        d_done   = (u_dut.u_cpu.CPU_CORES[0].u_cpu.u_data_memory.state_r == 2'b10) && d_hready;

    logic [31:0] xa;                        // accepted transfer: address, write, size
    logic        xw;
    logic [2:0]  xs;
    int n_rom_rd = 0, n_sdram_rd = 0, n_sdram_wr = 0, n_apb = 0, n_status_rd = 0;
    logic baud_written = 1'b0, status_read = 1'b0, apb_order_ok = 1'b1;
    logic [31:0] result_err = 32'hFFFF_FFFF;
    logic        done_written = 1'b0;
    logic [31:0] result_word [2:31];        // words after DONE_MAGIC: dctest.c timings, fetchcpi.c cycles

    function automatic logic [3:0] lanes(input logic [31:0] a, input logic [2:0] s);
        case (s)
            3'b000:  return 4'b0001 << a[1:0];
            3'b001:  return a[1] ? 4'b1100 : 4'b0011;
            default: return 4'b1111;
        endcase
    endfunction

    always @(posedge clk) if (u_dut.w_rst_n_25mhz && cores[0]) begin
        if (d_done) begin
            logic [31:0] wa;
            logic [3:0]  ln;
            wa = {xa[31:2], 2'b00};
            ln = lanes(xa, xs);
            if (xa[31:14] == ROM_BASE[31:14]) begin
                if (xw) fail($sformatf("write to the boot ROM at %08h", xa));
                else begin
                    n_rom_rd++;
                    if (d_hrdata !== img[xa[13:2]])
                        fail($sformatf("boot ROM read %08h returned %08h, image has %08h", xa, d_hrdata, img[xa[13:2]]));
                end
            end else if (xa < 32'h0600_0000) begin     // SDRAM #1 and SDRAM #2, contiguous
                for (int b = 0; b < 4; b++) if (ln[b]) begin
                    if (xw)
                        sdram_shadow[wa + b] = d_hwdata[8*b +: 8];
                    else if (sdram_shadow.exists(wa + b) && d_hrdata[8*b +: 8] !== sdram_shadow[wa + b] &&
                             !((mode == "dcache" || mode == "perfcnt") && wa >= SHARED_LO && wa < SHARED_HI))
                        fail($sformatf("SDRAM read %08h byte %0d returned %02h, last written %02h",
                                       xa, b, d_hrdata[8*b +: 8], sdram_shadow[wa + b]));
                end
                if (xw) n_sdram_wr++; else n_sdram_rd++;
                if (xw && xa == RESULT_ERR)  result_err <= d_hwdata;
                if (xw && xa == RESULT_DONE && d_hwdata == DONE_MAGIC) done_written <= 1'b1;
                if (xw && xa >= RESULT_ERR + 8 && xa < RESULT_ERR + 128) result_word[(xa - RESULT_ERR) >> 2] <= d_hwdata;
            end else if (xa[31:16] == 16'h1000) begin
                n_apb++;
                if (!baud_written) begin
                    if (xw && xa == UART_BAUD && d_hwdata[15:0] == 16'd9600) baud_written <= 1'b1;
                    else apb_order_ok <= 1'b0;
                end else if (!status_read) begin
                    if (!xw && xa == UART_STATUS) status_read <= 1'b1;
                    else apb_order_ok <= 1'b0;
                end
                if (!xw && xa == UART_STATUS) n_status_rd++;
            end else if (xa[31:8] == START_PC_BASE[31:8]) begin
                // crt0 reads START_PC[0] (HW-017); only dctest and perfcnt release cores
                if (mode != "dcache" && mode != "perfcnt" && !(xa == START_PC_BASE && !xw))
                    fail($sformatf("access to mips32_1x4_irq_ctrl at %08h outside +MODE=dcache", xa));
            end else
                fail($sformatf("data access to %08h, outside the boot ROM, SDRAM #1, SDRAM #2, APB and mips32_1x4_irq_ctrl", xa));
        end
        if (d_htrans && d_hready) begin
            xa <= d_haddr;
            xw <= d_hwrite;
            xs <= d_hsize;
        end
    end

    //-----------------------------------------------------------------------------------
    // Bus-functional mode: drive fpga_top's CPU-side nets (all cores held off)
    //-----------------------------------------------------------------------------------
    logic        bd_hsel = 1'b0, bd_hwrite = 1'b0;
    logic [1:0]  bd_htrans = 2'b00;
    logic [2:0]  bd_hsize = 3'b010;
    logic [31:0] bd_haddr = '0, bd_hwdata = '0;
    logic        bi_hsel = 1'b0;
    logic [1:0]  bi_htrans = 2'b00;
    logic [31:0] bi_haddr = '0;
    int          img_words = 0;             // image length: last non-zero word + 1
    int n_bfm_lines = 0, n_bfm_i_sdram = 0, n_bfm_rom = 0, n_bfm_sdram_rd = 0, n_bfm_sdram_wr = 0;
    int n_bfm_above = 0, n_bfm_stale = 0;
    logic [31:0] bd_sdram_rdata;            // r_sdram_d_rdata when the read completed

    initial begin
        #1;
        if (mode == "bfm") begin
            force u_dut.w_cpu_d_HSEL   = bd_hsel;
            force u_dut.w_cpu_d_HTRANS = bd_htrans;
            force u_dut.w_cpu_d_HADDR  = bd_haddr;
            force u_dut.w_cpu_d_HWRITE = bd_hwrite;
            force u_dut.w_cpu_d_HSIZE  = bd_hsize;
            force u_dut.w_cpu_d_HWDATA = bd_hwdata;
            force u_dut.w_cpu_i_HSEL   = bi_hsel;
            force u_dut.w_cpu_i_HTRANS = bi_htrans;
            force u_dut.w_cpu_i_HADDR  = bi_haddr;
            force u_dut.w_cpu_i_HWRITE = 1'b0;
            force u_dut.w_cpu_i_HSIZE  = 3'b010;
        end
    end

    // Outputs change at the negative edge; HREADY and HRDATA are read 1 ns later, in the
    // same cycle, and that cycle's rising edge completes the phase if HREADY is high.
    task automatic wait_d_hready();
        #1; while (!u_dut.w_d_HREADY) begin @(negedge clk); #1; end
    endtask

    // One AHB-Lite transfer: hold the address phase through HREADY, then drive write
    // data in the following data phase while the slave completes the response.
    task automatic d_xfer(input logic [31:0] a, input logic w, input logic [2:0] sz,
                          input logic [31:0] wd, output logic [31:0] rd);
        @(negedge clk);
        bd_hsel = 1'b1; bd_htrans = 2'b10; bd_haddr = a; bd_hwrite = w; bd_hsize = sz;
        bd_hwdata = '0;
        wait_d_hready();
        @(posedge clk);
        @(negedge clk);
        bd_hsel = 1'b0; bd_htrans = 2'b00; bd_haddr = '0; bd_hwrite = 1'b0; bd_hsize = 3'b010;
        bd_hwdata = w ? wd : '0;
        wait_d_hready();
        rd = u_dut.w_d_HRDATA;
        bd_sdram_rdata = u_dut.r_sdram_d_rdata;
        @(posedge clk);
        @(negedge clk);
        bd_hwdata = '0;
    endtask

    // One four-beat instruction line refill with each address phase held until HREADY.
    task automatic i_line(input logic [31:0] base);
        for (int b = 0; b < 4; b++) begin
            @(negedge clk);
            bi_hsel = 1'b1; bi_htrans = (b == 0) ? 2'b10 : 2'b11; bi_haddr = base + 32'(4 * b);
            #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
            @(posedge clk);
            @(negedge clk);
            bi_hsel = 1'b0; bi_htrans = 2'b00;
            #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
            if (u_dut.w_i_HRDATA_mux !== img[bi_haddr[13:2]])
                fail($sformatf("bfm i_: refill %08h returned %08h, image has %08h",
                               bi_haddr, u_dut.w_i_HRDATA_mux, img[bi_haddr[13:2]]));
        end
        @(negedge clk);
        bi_haddr = '0;
        n_bfm_lines++;
    endtask

    // One instruction fetch from SDRAM with the address phase held until HREADY.
    task automatic i_sdram(input logic [31:0] a);
        @(negedge clk);
        bi_hsel = 1'b1; bi_htrans = 2'b10; bi_haddr = a;
        #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
        @(posedge clk);
        @(negedge clk);
        bi_hsel = 1'b0; bi_htrans = 2'b00;
        #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
        if (u_dut.w_i_HRDATA_mux !== u_dut.r_sdram_i_rdata)
            fail($sformatf("bfm i_: SDRAM fetch %08h returned %08h, not the SDRAM read register %08h",
                           a, u_dut.w_i_HRDATA_mux, u_dut.r_sdram_i_rdata));
        @(negedge clk);
        bi_haddr = '0;
        n_bfm_i_sdram++;
    endtask

    task automatic run_bfm();
        logic [7:0] shadow [logic [31:0]];
        logic [31:0] apb_rdata;
        for (int i = 0; i < ROM_WORDS; i++) if (img[i] != 0) img_words = i + 1;
        if (img_words < 16) $fatal(1, "image %s has %0d words", HEX_FILE, img_words);
        fork
            for (int n = 0; n < 300; n++)
                if ($urandom_range(4) == 0) i_sdram(RESULT_ERR + 32'($urandom_range(63) * 4));
                else                        i_line(ROM_BASE + 32'($urandom_range(img_words / 4 - 1) * 16));
            for (int n = 0; n < 600; n++) begin
                logic [31:0] a, wd, rd;
                logic [2:0]  sz;
                logic [3:0]  ln;
                int          kind;
                kind = $urandom_range(9);
                sz   = 3'($urandom_range(2));
                if (kind < 4)       a = ROM_BASE + 32'($urandom_range(img_words - 1) * 4);
                else if (kind == 9) a = ROM_BASE + 32'h4000 + 32'($urandom_range(63) * 4);
                else                a = RESULT_ERR + 32'($urandom_range(63) * 4);
                a  = a + ((sz == 3'b000) ? 32'($urandom_range(3)) : (sz == 3'b001) ? 32'($urandom_range(1) * 2) : 32'd0);
                ln = lanes(a, sz);
                wd = $urandom;
                if (kind < 4) begin
                    d_xfer(a, 1'b0, sz, '0, rd);
                    n_bfm_rom++;
                    if (rd !== img[a[13:2]])
                        fail($sformatf("bfm d_: boot ROM read %08h returned %08h, image has %08h", a, rd, img[a[13:2]]));
                end else if (kind < 7) begin
                    d_xfer(a, 1'b1, sz, wd, rd);
                    n_bfm_sdram_wr++;
                    for (int b = 0; b < 4; b++) if (ln[b]) shadow[{a[31:2], 2'b00} + b] = wd[8*b +: 8];
                end else begin
                    logic stale;
                    d_xfer(a, 1'b0, sz, '0, rd);
                    n_bfm_sdram_rd++;
                    if (rd !== bd_sdram_rdata)
                        fail($sformatf("bfm d_: SDRAM read %08h returned %08h, not the SDRAM read register %08h",
                                       a, rd, bd_sdram_rdata));
                    if (kind == 9) n_bfm_above++;
                    stale = 1'b0;
                    for (int b = 0; b < 4; b++)
                        if (ln[b] && shadow.exists({a[31:2], 2'b00} + b) && rd[8*b +: 8] !== shadow[{a[31:2], 2'b00} + b])
                            stale = 1'b1;
                    if (stale) n_bfm_stale++;
                end
            end
        join

        // FEAT-043 line buffer: read a line into it, write into that line, then read the
        // whole line back (each write must reach the buffered copy as well as SDRAM)
        for (int n = 0; n < 16; n++) begin
            logic [31:0] base, a, wd, rd;
            logic [2:0]  sz;
            logic [3:0]  ln;
            base = RESULT_ERR + 32'h100 + 32'(n * 16);
            d_xfer(base + 32'($urandom_range(3) * 4), 1'b0, 3'b010, '0, rd);
            n_bfm_sdram_rd++;
            for (int m = 0; m < 4; m++) begin
                sz = 3'($urandom_range(2));
                a  = base + 32'($urandom_range(3) * 4) +
                     ((sz == 3'b000) ? 32'($urandom_range(3)) : (sz == 3'b001) ? 32'($urandom_range(1) * 2) : 32'd0);
                wd = $urandom;
                d_xfer(a, 1'b1, sz, wd, rd);
                n_bfm_sdram_wr++;
                ln = lanes(a, sz);
                for (int b = 0; b < 4; b++) if (ln[b]) shadow[{a[31:2], 2'b00} + b] = wd[8*b +: 8];
            end
            for (int w = 0; w < 4; w++) begin
                logic stale;
                a = base + 32'(4 * w);
                d_xfer(a, 1'b0, 3'b010, '0, rd);
                n_bfm_sdram_rd++;
                stale = 1'b0;
                for (int b = 0; b < 4; b++)
                    if (shadow.exists(a + b) && rd[8*b +: 8] !== shadow[a + b]) stale = 1'b1;
                if (stale) begin
                    n_bfm_stale++;
                    fail($sformatf("bfm d_: line-buffer read %08h returned %08h after writes to its line", a, rd));
                end
            end
        end

        if (n_bfm_stale != 0)
            fail($sformatf("%0d SDRAM reads did not return the bytes last written", n_bfm_stale));

        d_xfer(UART_BAUD, 1'b1, 3'b010, 32'd9600, apb_rdata);
        d_xfer(UART_BAUD, 1'b0, 3'b010, '0, apb_rdata);
        if (apb_rdata !== 32'd9600)
            fail($sformatf("bfm d_: APB UART BAUD read %08h expected 00002580", apb_rdata));
    endtask

    //-----------------------------------------------------------------------------------
    // SDRAM #2 as main memory (FEAT-012), in bus-functional mode. The two SDRAM models'
    // memories are the reference: a write must change exactly the bytes
    // it writes, in the model its address selects, and a read must return that model's
    // bytes. The map: 0x0000_0000-0x01FF_FFFF SDRAM #1, 0x0200_0000-0x05FF_FFFF SDRAM #2,
    // any other address SDRAM #1 again (it wraps at 32 MB).
    //-----------------------------------------------------------------------------------
    int n_sd2_wr = 0, n_sd2_rd = 0, n_sd2_i = 0, n_sd1_wr = 0;

    function automatic bit is_sdram2(input logic [31:0] a);
        return (a[31:27] == 5'd0) && (a[26] ^ a[25]);
    endfunction

    // The word holding address a, as the model of the SDRAM that address selects holds it
    function automatic logic [31:0] model_word(input logic [31:0] a);
        longint unsigned hw;
        if (is_sdram2(a)) begin
            hw = {a[26], a[24:2], 1'b0};
            return {u_sdram2.rd_word(hw + 1), u_sdram2.rd_word(hw)};
        end
        hw = {1'b0, a[24:2], 1'b0};
        return {u_sdram1.rd_word(hw + 1), u_sdram1.rd_word(hw)};
    endfunction

    task automatic sd_xfer(input logic [31:0] a, input logic w, input logic [2:0] sz, input logic [31:0] wd);
        logic [31:0] rd, pre, post;
        logic [3:0]  ln;
        pre    = model_word(a);
        ln     = lanes(a, sz);
        d_xfer(a, w, sz, wd, rd);
        post   = model_word(a);
        for (int b = 0; b < 4; b++) begin
            if (w) begin
                if (post[8*b +: 8] !== (ln[b] ? wd[8*b +: 8] : pre[8*b +: 8]))
                    fail($sformatf("bfm d_: write %08h size %0d byte %0d: model has %02h, expected %02h",
                                   a, sz, b, post[8*b +: 8], ln[b] ? wd[8*b +: 8] : pre[8*b +: 8]));
            end else begin
                if (ln[b] && rd[8*b +: 8] !== pre[8*b +: 8])
                    fail($sformatf("bfm d_: read %08h size %0d byte %0d returned %02h, model has %02h",
                                   a, sz, b, rd[8*b +: 8], pre[8*b +: 8]));
                if (post[8*b +: 8] !== pre[8*b +: 8])
                    fail($sformatf("bfm d_: read %08h changed the model's byte %0d", a, b));
            end
        end
        if (w) begin
            if (is_sdram2(a)) n_sd2_wr++; else n_sd1_wr++;
        end else if (is_sdram2(a)) n_sd2_rd++;
    endtask

    // One instruction-port fetch (a word read); the word it returns is checked against the model
    task automatic sd_ifetch(input logic [31:0] a);
        i_sdram(a);
        if (u_dut.r_sdram_i_rdata !== model_word(a))
            fail($sformatf("bfm i_: fetch %08h returned %08h, model has %08h", a, u_dut.r_sdram_i_rdata, model_word(a)));
        if (is_sdram2(a)) n_sd2_i++;
    endtask

    //-----------------------------------------------------------------------------------
    // BUG-052: the next master's address phase arrives while an SDRAM data phase waits.
    // i_: an SDRAM fetch (a line-buffer miss, so its data phase waits), with a boot ROM
    // address presented during that data phase; d_: an SDRAM word write, with a UART
    // BAUD read presented during its data phase. The SDRAM transfer must complete with its
    // own data (the fetched word; the written word in the model), and the next transfer
    // then completes normally.
    //-----------------------------------------------------------------------------------
    int n_ovl_i = 0, n_ovl_d = 0;
    task automatic run_bfm_overlap();
        for (int n = 0; n < 16; n++) begin
            logic [31:0] a_sd, a_rom, exp, rd, wd;
            a_sd  = RESULT_ERR + 32'h400 + 32'(n * 16) + 32'($urandom_range(3) * 4);
            a_rom = ROM_BASE + 32'($urandom_range(img_words - 1) * 4);
            exp   = model_word(a_sd);
            // i_: SDRAM fetch, then a boot ROM address during its data phase
            @(negedge clk);
            bi_hsel = 1'b1; bi_htrans = 2'b10; bi_haddr = a_sd;
            #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
            @(posedge clk);
            @(negedge clk);
            bi_hsel = 1'b1; bi_htrans = 2'b10; bi_haddr = a_rom;
            #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
            if (u_dut.w_i_HRDATA_mux !== exp)
                fail($sformatf("bfm i_: SDRAM fetch %08h with a boot ROM address in its data phase returned %08h, SDRAM holds %08h",
                               a_sd, u_dut.w_i_HRDATA_mux, exp));
            @(posedge clk);
            @(negedge clk);
            bi_hsel = 1'b0; bi_htrans = 2'b00;
            #1; while (!u_dut.w_i_HREADY) begin @(negedge clk); #1; end
            if (u_dut.w_i_HRDATA_mux !== img[a_rom[13:2]])
                fail($sformatf("bfm i_: boot ROM fetch %08h after an SDRAM fetch returned %08h, image has %08h",
                               a_rom, u_dut.w_i_HRDATA_mux, img[a_rom[13:2]]));
            @(negedge clk);
            bi_haddr = '0;
            n_ovl_i++;
            // d_: SDRAM word write, then a UART BAUD read during its data phase
            wd = $urandom;
            @(negedge clk);
            bd_hsel = 1'b1; bd_htrans = 2'b10; bd_haddr = a_sd; bd_hwrite = 1'b1; bd_hsize = 3'b010; bd_hwdata = '0;
            wait_d_hready();
            @(posedge clk);
            @(negedge clk);
            bd_hwdata = wd;
            bd_hsel = 1'b1; bd_htrans = 2'b10; bd_haddr = UART_BAUD; bd_hwrite = 1'b0; bd_hsize = 3'b010;
            wait_d_hready();
            @(posedge clk);
            @(negedge clk);
            bd_hsel = 1'b0; bd_htrans = 2'b00; bd_haddr = '0; bd_hwdata = '0;
            wait_d_hready();
            rd = u_dut.w_d_HRDATA;
            if (rd !== 32'd9600)
                fail($sformatf("bfm d_: UART BAUD read after an SDRAM write returned %08h, expected 00002580", rd));
            @(posedge clk);
            repeat (40) @(negedge clk);
            if (model_word(a_sd) !== wd)
                fail($sformatf("bfm d_: SDRAM write %08h with a UART address in its data phase left %08h, expected %08h",
                               a_sd, model_word(a_sd), wd));
            n_ovl_d++;
        end
        $display("[stage0_boot_tb] bfm: BUG-052 overlaps: %0d i_ SDRAM fetches with a boot ROM address in the data phase, %0d d_ SDRAM writes with a UART address in the data phase",
                 n_ovl_i, n_ovl_d);
    endtask

    task automatic run_bfm_sdram2();
        logic [31:0] bounds [14] = '{32'h01FF_FFFC, 32'h0200_0000, 32'h0200_0004, 32'h01FF_FFF8,
                                     32'h03FF_FFFC, 32'h0400_0000, 32'h05FF_FFFC, 32'h0600_0000,
                                     32'h0600_0004, 32'h0000_0000, 32'h0800_0000, 32'h0A00_0000,
                                     32'h0200_0001, 32'h05FF_FFFE};
        logic [2:0]  bsz [14]    = '{3'd2, 3'd2, 3'd2, 3'd2, 3'd2, 3'd2, 3'd2, 3'd2,
                                     3'd2, 3'd2, 3'd2, 3'd2, 3'd0, 3'd1};
        logic [31:0] wrote [24];
        logic [31:0] a;
        logic [2:0]  sz;
        int          n1, n2;

        // The edges of each region, a word each, then the same addresses read back
        for (int i = 0; i < 14; i++)
            sd_xfer(bounds[i], 1'b1, bsz[i], 32'hA5A5_0000 + 32'(i) * 32'h0101_0101);
        for (int i = 0; i < 14; i++)
            sd_xfer(bounds[i], 1'b0, bsz[i], '0);

        // Random writes and reads in SDRAM #2 leave SDRAM #1's memory alone
        n1 = u_sdram1.mem.num();
        n2 = u_sdram2.mem.num();
        for (int i = 0; i < 24; i++) begin
            sz = 3'($urandom_range(2));
            a  = (32'h0200_0000 + 32'($urandom_range(32'h03FF_FFFF))) & ~((32'd1 << sz) - 32'd1);
            wrote[i] = a;
            sd_xfer(a, 1'b1, sz, $urandom);
        end
        if (u_sdram1.mem.num() != n1) fail("writes to SDRAM #2 changed SDRAM #1's memory");
        if (u_sdram2.mem.num() <= n2) fail("writes to SDRAM #2 did not reach its memory");
        for (int i = 0; i < 24; i++) begin
            sz = 3'($urandom_range(2));
            sd_xfer(wrote[i] & ~((32'd1 << sz) - 32'd1), 1'b0, sz, '0);
        end

        // Random writes in SDRAM #1 leave SDRAM #2's memory alone
        n2 = u_sdram2.mem.num();
        n1 = u_sdram1.mem.num();
        for (int i = 0; i < 12; i++) begin
            sz = 3'($urandom_range(2));
            a  = 32'($urandom_range(32'h01FF_FFFF)) & ~((32'd1 << sz) - 32'd1);
            sd_xfer(a, 1'b1, sz, $urandom);
        end
        if (u_sdram2.mem.num() != n2) fail("writes to SDRAM #1 changed SDRAM #2's memory");
        if (u_sdram1.mem.num() <= n1) fail("writes to SDRAM #1 did not reach its memory");

        // Instruction fetches from SDRAM #2, of words the data port wrote
        for (int i = 0; i < 8; i++) sd_ifetch(wrote[i] & 32'hFFFF_FFFC);
        sd_ifetch(32'h0200_0000);
        sd_ifetch(32'h05FF_FFFC);
    endtask

    // +TRACE=<n>: print core 0's EX-stage PC and GPR writes for its first n cycles
    int trace_n = 0, trace_cyc = 0;
    initial void'($value$plusargs("TRACE=%d", trace_n));
    always @(posedge clk) if (u_dut.w_rst_n_25mhz && trace_cyc < trace_n) begin
        trace_cyc++;
        $display("[TRACE] %0d ns: EX %08h%s%s", $time, u_dut.u_cpu.CPU_CORES[0].u_cpu.ex_pc,
                 u_dut.u_cpu.CPU_CORES[0].u_cpu.ex_stall ? " stall" : "",
                 u_dut.u_cpu.CPU_CORES[0].u_cpu.wb_c_val
                   ? $sformatf("  r%0d <= %08h", u_dut.u_cpu.CPU_CORES[0].u_cpu.wb_c_adr,
                               u_dut.u_cpu.CPU_CORES[0].u_cpu.wb_c_dat) : "");
    end

    // APB writes the bridge forwards.
    always @(posedge clk)
        if (u_dut.w_apb_psel && u_dut.w_apb_penable && u_dut.w_apb_pwrite && u_dut.w_apb_pready)
            $display("[INFO] %0d ns: APB write PADDR=%08h PWDATA=%08h", $time,
                     u_dut.w_apb_paddr, u_dut.w_apb_pwdata);

    //-----------------------------------------------------------------------------------
    // CP2102 model: 9600 8N1 on the UART pins (+MODE=uart)
    //-----------------------------------------------------------------------------------
    string uart_text = "";                  // every byte decoded from O_UART_TXD, in order
    int    n_uart_bytes = 0;            // uart_text.len(), as a signal the waits can see
    int    n_uart_frame_err = 0;

    function automatic string printable(input string s);
        string r = "";
        for (int i = 0; i < s.len(); i++)
            if      (s[i] == 8'h0D) r = {r, "\\r"};
            else if (s[i] == 8'h0A) r = {r, "\\n"};
            else if (s[i] < 8'h20 || s[i] > 8'h7E) r = {r, $sformatf("\\x%02h", s[i])};
            else r = {r, string'(s[i])};
        return r;
    endfunction

    // Receiver: find the start bit's falling edge, sample each bit at its centre.
    // Both model processes start at #1, after the plusargs are read.
    initial begin
        logic [7:0] b;
        #1;
        if (mode == "uart") begin
            wait (u_dut.w_rst_n_25mhz && O_UART_TXD === 1'b1);
            forever begin
                @(negedge O_UART_TXD);
                #(UART_BIT_NS / 2.0);
                if (O_UART_TXD !== 1'b0) begin
                    n_uart_frame_err++;
                    fail("UART TXD: start bit not low at its centre (glitch)");
                    continue;
                end
                for (int i = 0; i < 8; i++) begin
                    #(UART_BIT_NS);
                    b[i] = O_UART_TXD;          // LSB first
                end
                #(UART_BIT_NS);
                if (O_UART_TXD !== 1'b1) begin
                    n_uart_frame_err++;
                    fail($sformatf("UART TXD: framing error after byte %02h (stop bit low)", b));
                end
                uart_text = {uart_text, string'(b)};
                n_uart_bytes++;
                if (b == 8'h0A) $display("[uart] %0d ns: rx \"%s\"", $time, printable(uart_text));
            end
        end
    end

    // Transmitter: one 8N1 frame on I_UART_RXD.
    task automatic uart_send(input logic [7:0] b);
        uart_rxd = 1'b0;                    // start bit
        #(UART_BIT_NS);
        for (int i = 0; i < 8; i++) begin
            uart_rxd = b[i];
            #(UART_BIT_NS);
        end
        uart_rxd = 1'b1;                    // stop bit
        #(UART_BIT_NS);
    endtask

    // Wait for the banner, then type UART_ECHO_IN back to back, as a terminal pastes it.
    logic uart_done = 1'b0;
    initial begin
        #1;
        if (mode == "uart") begin
            wait (n_uart_bytes >= UART_BANNER.len());
            $display("[uart] %0d ns: banner received (%0d bytes); typing \"%s\"",
                     $time, uart_text.len(), printable(UART_ECHO_IN));
            for (int i = 0; i < UART_ECHO_IN.len(); i++) uart_send(UART_ECHO_IN[i]);
            wait (n_uart_bytes >= UART_BANNER.len() + UART_ECHO_OUT.len());
            #(UART_BIT_NS * 20);                // any extra byte would arrive in this window
            uart_done = 1'b1;
        end
    end

    //-----------------------------------------------------------------------------------
    // Run
    //-----------------------------------------------------------------------------------
    initial begin
        #2;
        $display("[stage0_boot_tb] mode=%s cores=%b image=%s main=%08h park=%08h",
                 mode, cores, HEX_FILE, main_addr, park_addr);

        #(KEY0_HOLD_NS - 2);
        if (u_dut.w_pll_locked) fail("PLL locked while KEY0 is held (I_RST_N low)");
        I_RST_N = 1'b1;                     // release KEY0
        fork
            begin
                if (mode == "bfm") begin
                    wait (u_dut.w_rst_n_25mhz);
                    run_bfm();
                    run_bfm_sdram2();
                    run_bfm_overlap();
                end
                else if (!cores[0])             #(PARKED_US * 1000);
                else if (mode == "dport_test")  wait (done_written);
                else if (mode == "dcache")      begin wait (done_written); repeat (4000) @(posedge clk); end
                else if (mode == "fetchcpi")    wait (done_written);
                else if (mode == "perfcnt")     begin wait (done_written); repeat (2000) @(posedge clk); end
                else if (mode == "uart")        wait (uart_done);
                else                            wait (status_read);
                repeat (200) @(posedge clk);
            end
            begin
                #(timeout_us * 1000);
                fail($sformatf("timeout after %0d us", timeout_us));
            end
        join_any
        disable fork;

        if (mode == "bfm")
            $display("[stage0_boot_tb] bfm: i_: %0d line refills, %0d SDRAM fetches; d_: %0d boot ROM reads, %0d SDRAM writes, %0d SDRAM reads (%0d above the ROM); image %0d words\n[stage0_boot_tb] bfm: %0d SDRAM reads did not return the bytes last written",
                     n_bfm_lines, n_bfm_i_sdram, n_bfm_rom, n_bfm_sdram_wr, n_bfm_sdram_rd, n_bfm_above, img_words, n_bfm_stale);
        if (!u_dut.w_pll_locked) fail("PLL not locked after KEY0 was released");
        if (first_fetch_seen != cores) fail($sformatf("connected cores %b, cores that fetched %b", cores, first_fetch_seen));
        for (int k = 1; k < 4; k++)
            if (cores[k] && last_ex_pc[k] != park_addr && last_ex_pc[k] != park_addr + 32'd4)
                fail($sformatf("core %0d: executing %08h at the end, not park", k, last_ex_pc[k]));
        if (n_viol != 0) fail($sformatf("sdram_model: %0d protocol/timing violations", n_viol));
        if (n_viol2 != 0) fail($sformatf("sdram_model (SDRAM #2): %0d protocol/timing violations", n_viol2));
        if (mode == "bfm") begin
            if (n_sd2_wr == 0 || n_sd2_rd == 0 || n_sd2_i == 0) fail("no SDRAM #2 traffic in the bus-functional run");
            if (n_act2 == 0 || n_read2 == 0 || n_write2 == 0)   fail("SDRAM #2's pins saw no ACTIVE, READ and WRITE");
            $display("[stage0_boot_tb] bfm: SDRAM #2 (0x0200_0000-0x05FF_FFFF): d_: %0d writes, %0d reads, i_: %0d fetches checked against the models; %0d writes to SDRAM #1",
                     n_sd2_wr, n_sd2_rd, n_sd2_i, n_sd1_wr);
        end
        if (cores[0]) begin
            if (!main_reached) fail("core 0 never executed main");
            if (n_rom_rd == 0) fail("no data-port read of the boot ROM");
            if (mode == "dport_test" || mode == "dcache" || mode == "fetchcpi" || mode == "perfcnt") begin
                if (!done_written)      fail("DONE_MAGIC never written");
                if (result_err !== 0)   fail($sformatf("%s reported %0d errors", mode, result_err));
            end else begin
                if (!baud_written)      fail("no write of 9600 to UART BAUD (0x1000_0084)");
                if (!status_read)       fail("no read of UART STATUS (0x1000_008C)");
                if (!apb_order_ok)      fail("the first APB accesses are not BAUD write, STATUS read");
            end
            if (mode == "uart") begin
                if (uart_text != {UART_BANNER, UART_ECHO_OUT})
                    fail($sformatf("UART text differs:\n  got      \"%s\"\n  expected \"%s\"",
                                   printable(uart_text), printable({UART_BANNER, UART_ECHO_OUT})));
                $display("[stage0_boot_tb] uart: %0d bytes received at %0d baud, %0d framing errors, %0d typed",
                         uart_text.len(), UART_BAUD_RATE, n_uart_frame_err, UART_ECHO_IN.len());
            end
            if (mode == "dcache" && done_written) begin
                $display("[stage0_boot_tb] dcache: D-caches %s; 64-line loops, cycles: NOP %0d, LW kseg0 cold %0d, warm %0d, LW kseg1 %0d, SW kseg0 %0d, SW kseg1 %0d; counters %0d %0d",
                         DCACHE_ENABLE ? "on" : "off", result_word[2], result_word[3], result_word[4],
                         result_word[5], result_word[6], result_word[7], result_word[8], result_word[9]);
                if (DCACHE_ENABLE && !(result_word[4] < result_word[3] && result_word[4] < result_word[5]))
                    fail("D-caches on, but warm kseg0 loads are not faster than cold and kseg1 loads");
            end
            if (mode == "perfcnt" && done_written) begin
                string v;
                v = "";
                for (int w = 2; w <= 31; w++) v = {v, $sformatf(" %0d", result_word[w])};
                $display("[stage0_boot_tb] perfcnt: D-caches %s; values%s", DCACHE_ENABLE ? "on" : "off", v);
            end
            if (mode == "fetchcpi" && done_written) begin
                $display("[stage0_boot_tb] fetchcpi: D-caches %s; call overhead %0d cycles", DCACHE_ENABLE ? "on" : "off", result_word[2]);
                // fetchcpi.c's kernels[] order: K1, K2, K3, K6, K4, K5
                for (int k = 1; k <= 6; k++)
                    $display("[stage0_boot_tb] fetchcpi: K%0d cold %0d warm %0d cycles", FETCHCPI_KERNEL[k - 1],
                             result_word[1 + 2 * k], result_word[2 + 2 * k]);
                for (int t = 0; t < 3; t++) if (sq_n[t] != 0)
                    $display("[stage0_boot_tb] SDRAM sequencer, %s: %0d transactions, cycles min %0d avg %0d.%02d max %0d",
                             t == 0 ? "i_ reads " : t == 1 ? "d_ reads " : "d_ writes", sq_n[t], sq_min[t],
                             sq_sum[t] / sq_n[t], (sq_sum[t] * 100 / sq_n[t]) % 100, sq_max[t]);
            end
            $display("[stage0_boot_tb] core 0 data port: %0d boot ROM reads, %0d SDRAM reads, %0d SDRAM writes, %0d APB (%0d STATUS reads)",
                     n_rom_rd, n_sdram_rd, n_sdram_wr, n_apb, n_status_rd);
        end
        $display("[stage0_boot_tb] instruction words captured per core: %0d %0d %0d %0d",
                 n_beats[0], n_beats[1], n_beats[2], n_beats[3]);
        $display("[stage0_boot_tb] sdram1: %0d ACT, %0d RD, %0d WR, %0d REF, %0d violations",
                 n_act, n_read, n_write, n_ref, n_viol);
        $display("[stage0_boot_tb] sdram2: %0d ACT, %0d RD, %0d WR, %0d REF, %0d violations",
                 n_act2, n_read2, n_write2, n_ref2, n_viol2);
        $display("[stage0_boot_tb] RESULT: %s (%s, cores=%b, %0d failures, %0d ns)",
                 n_fail == 0 ? "PASS" : "FAIL", mode, cores, n_fail, $time);
        $finish;
    end
endmodule : stage0_boot_tb
`default_nettype wire
