// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  fpga_top_tb.sv
//  Verification-suite entry point for the EP4CGX150 board.
//
//  This harness runs the board-level self-checking testbenches and aggregates a single
//  PASS/FAIL summary. Each checker is a self-contained module that owns its clocks, reset,
//  and stimulus, reports individual [PASS]/[FAIL] lines, and raises o_done/o_fail -- none
//  of them call $finish (this harness owns run termination and the global timeout).
//
//  Checkers instantiated here (always compiled, no external sim libraries required), all
//  against sdram_model (protocol and timing checks, data memory):
//    * sdram_512m16_controller_tb -- the SDRAM controllers at their own clock rate: the
//        SDRAM #2 engine (512m16, 50 MHz) at BURST_LEN 1, 2, 4 and 8 and at CAS latency 3,
//        and the SDRAM #1 engine (256m16, 25 MHz) at BURST_LEN 1 and 8. JEDEC init,
//        addressing (A9 die-select, A10 auto-precharge), burst data and order, random traffic.
//    * apb_sdram_cdc_tb            -- apb_sdram: SD_ASYNC 25 MHz APB <-> 50 MHz controller
//        (the SDRAM #2 configuration) at BURST_LEN 8 and 1, single-clock at BURST_LEN 8, and
//        the 256m16 engine at BURST_LEN 4. Init status, write and read across the crossing,
//        push / burst / pop through the register interface, random commands.
//
//  Related verification NOT run here (separate benches, run from their own directories):
//    * iadtm_ip/units/apb/apb_sdcard/hvl/apb_sdcard_tb.sv -- SDIO 4-bit card core unit TB.
//    * hvl/sdram_refresh_tb.sv -- refresh interval under traffic (`make sdram_refresh_check`).
//
//  The full-SoC smoke instantiation of fpga_top is gated behind `FPGA_TOP_SMOKE because it
//  contains an ALTPLL that requires the Altera simulation libraries (altera_mf) to elaborate;
//  without the define this file runs the self-contained checkers only, under Verilator:
//  `make hvl_check` in the board directory.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module fpga_top_tb;

  // ----------------------------------------------------------------------------
  // Board-level self-checking testbenches (no external sim libraries required).
  // ----------------------------------------------------------------------------
  localparam int NC = 20;
  wire [NC-1:0] done, fail;

  // SDRAM #2 engine, 50 MHz: BURST_LEN 1, 2, 4, 8 (CL2) and 8 (CL3)
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(1), .CLK_HZ(50_000_000), .SEED(1)) u_ctrl_512_bl1 (.o_done(done[0]), .o_fail(fail[0]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(2), .CLK_HZ(50_000_000), .SEED(2)) u_ctrl_512_bl2 (.o_done(done[1]), .o_fail(fail[1]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(4), .CLK_HZ(50_000_000), .SEED(3)) u_ctrl_512_bl4 (.o_done(done[2]), .o_fail(fail[2]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(8), .CLK_HZ(50_000_000), .SEED(4)) u_ctrl_512_bl8 (.o_done(done[3]), .o_fail(fail[3]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(8), .CLK_HZ(50_000_000), .CAS_LAT(3), .SEED(5)) u_ctrl_512_bl8_cl3 (.o_done(done[4]), .o_fail(fail[4]));
  // SDRAM #1 engine, 25 MHz: BURST_LEN 1 and 8
  sdram_512m16_controller_tb #(.ENGINE(0), .BURST_LEN(1), .CLK_HZ(25_000_000), .SEED(6)) u_ctrl_256_bl1 (.o_done(done[5]), .o_fail(fail[5]));
  sdram_512m16_controller_tb #(.ENGINE(0), .BURST_LEN(8), .CLK_HZ(25_000_000), .SEED(7)) u_ctrl_256_bl8 (.o_done(done[6]), .o_fail(fail[6]));
  // Chained reads (FEAT-043): fpga_top's SDRAM #1 configuration, and the SDRAM #2 engine
  sdram_512m16_controller_tb #(.ENGINE(0), .BURST_LEN(2), .READ_BURSTS(4), .CLK_HZ(25_000_000), .SEED(8)) u_ctrl_256_bl2x4 (.o_done(done[14]), .o_fail(fail[14]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(2), .READ_BURSTS(4), .CLK_HZ(50_000_000), .SEED(9)) u_ctrl_512_bl2x4 (.o_done(done[15]), .o_fail(fail[15]));
  // BURST_LEN 1 chained: the longest read is as many bursts as the length field can count
  sdram_512m16_controller_tb #(.ENGINE(0), .BURST_LEN(1), .READ_BURSTS(2), .CLK_HZ(25_000_000), .SEED(31)) u_ctrl_256_bl1x2 (.o_done(done[16]), .o_fail(fail[16]));
  sdram_512m16_controller_tb #(.ENGINE(0), .BURST_LEN(1), .READ_BURSTS(4), .CLK_HZ(25_000_000), .SEED(32)) u_ctrl_256_bl1x4 (.o_done(done[17]), .o_fail(fail[17]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(1), .READ_BURSTS(2), .CLK_HZ(50_000_000), .SEED(33)) u_ctrl_512_bl1x2 (.o_done(done[18]), .o_fail(fail[18]));
  sdram_512m16_controller_tb #(.ENGINE(1), .BURST_LEN(1), .READ_BURSTS(4), .CLK_HZ(50_000_000), .SEED(34)) u_ctrl_512_bl1x4 (.o_done(done[19]), .o_fail(fail[19]));
  // apb_sdram: async 25/50 MHz for SDRAM #2; synchronous 20 MHz and 50 MHz cases,
  // the 256m16 engine, and the halfword memory port.
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b1), .BURST_LEN(8), .SEED(11)) u_cdc_bl8 (.o_done(done[7]), .o_fail(fail[7]));
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b1), .BURST_LEN(1), .SEED(12)) u_cdc_bl1 (.o_done(done[8]), .o_fail(fail[8]));
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b0), .BURST_LEN(8), .PCLK_NS(20.0), .SEED(13)) u_sync_bl8 (.o_done(done[9]), .o_fail(fail[9]));
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b0), .BURST_LEN(4), .SD_256M16(1'b1), .PCLK_NS(50.0), .SEED(14)) u_sync_256_bl4 (.o_done(done[10]), .o_fail(fail[10]));
  // The same with the halfword memory port (the CPU main-memory path of SDRAM #2): the board
  // configuration, BURST_LEN 1, and single-clock
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b1), .BURST_LEN(8), .MEM_PORT(1'b1), .SEED(21)) u_mem_cdc_bl8 (.o_done(done[11]), .o_fail(fail[11]));
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b1), .BURST_LEN(1), .MEM_PORT(1'b1), .SEED(22)) u_mem_cdc_bl1 (.o_done(done[12]), .o_fail(fail[12]));
  apb_sdram_cdc_tb #(.SD_ASYNC(1'b0), .BURST_LEN(8), .MEM_PORT(1'b1), .PCLK_NS(20.0), .SEED(23)) u_mem_sync_bl8 (.o_done(done[13]), .o_fail(fail[13]));

  string name [NC] = '{
    "sdram_512m16_controller_tb 512m16 BL1",
    "sdram_512m16_controller_tb 512m16 BL2",
    "sdram_512m16_controller_tb 512m16 BL4",
    "sdram_512m16_controller_tb 512m16 BL8",
    "sdram_512m16_controller_tb 512m16 BL8 CL3",
    "sdram_512m16_controller_tb 256m16 BL1",
    "sdram_512m16_controller_tb 256m16 BL8",
    "apb_sdram_cdc_tb async BL8 (SDRAM #2)",
    "apb_sdram_cdc_tb async BL1",
    "apb_sdram_cdc_tb sync BL8",
    "apb_sdram_cdc_tb sync 256m16 BL4",
    "apb_sdram_cdc_tb async BL8 + memory port",
    "apb_sdram_cdc_tb async BL1 + memory port",
    "apb_sdram_cdc_tb sync BL8 + memory port",
    "sdram_512m16_controller_tb 256m16 BL2 x4",
    "sdram_512m16_controller_tb 512m16 BL2 x4",
    "sdram_512m16_controller_tb 256m16 BL1 x2",
    "sdram_512m16_controller_tb 256m16 BL1 x4",
    "sdram_512m16_controller_tb 512m16 BL1 x2",
    "sdram_512m16_controller_tb 512m16 BL1 x4"
  };

  // ----------------------------------------------------------------------------
  // Orchestration: wait for every checker to finish, then summarize once.
  // ----------------------------------------------------------------------------
  initial begin : orchestrator
    wait (&done);
    #1;
    $display("========================================================");
    $display("  EP4CGX150 verification suite summary");
    $display("--------------------------------------------------------");
    for (int i = 0; i < NC; i++)
      $display("  %-42s : %s", name[i], fail[i] ? "FAIL" : "PASS");
    $display("--------------------------------------------------------");
    if (|fail)
      $display("  RESULT: FAIL");
    else
      $display("  RESULT: PASS");
    $display("========================================================");
    $finish;
  end

  // Global watchdog: no single checker should take anywhere near this long.
  initial begin : watchdog
    #50_000_000;
    $display("[fpga_top_tb] TIMEOUT -- a checker never asserted o_done (done=%b)", done);
    $display("  RESULT: FAIL");
    $finish;
  end

`ifdef FPGA_TOP_SMOKE
  //-------------------------------------------------------------------------------------
  //  Full-SoC smoke: elaborate and free-run fpga_top. Requires the Altera sim libraries
  //  (ALTPLL / altera_mf) on the compile line, e.g. with Questa/ModelSim:
  //    vlog -sv +define+FPGA_TOP_SMOKE <altera_mf> fpga_top.sv ... fpga_top_tb.sv
  //-------------------------------------------------------------------------------------
  reg I_CLK = 1'b0;
  reg I_RST_N = 1'b0;
  reg I_UART_RXD = 1'b1;
  wire O_UART_TXD;
  wire O_UART_GND;
  tri [3:0] T_FLASH_IO;
  tri T_SD_CARD_CMD;
  tri [3:0] T_SD_CARD_DAT;
  tri [15:0] T_SD_DQ;
  tri [15:0] T_SD2_DQ;
  wire [1:0] O_LEDS;
  wire O_SD_CLK, O_SD_CKE, O_SD_CS_N, O_SD_RAS_N, O_SD_CAS_N, O_SD_WE_N, O_SD_LDQM, O_SD_UDQM;
  wire [1:0] O_SD_BS;
  wire [12:0] O_SD_A;
  wire O_VGA_HSYNC, O_VGA_VSYNC;
  wire [3:0] O_VGA_R, O_VGA_G, O_VGA_B;
  wire O_FLASH_CS_N, O_FLASH_CLK;
  wire O_SD_CARD_CLK;
  // SDRAM #2 (I/O board, J4/CONN A)
  wire O_SD2_CLK, O_SD2_CS_N, O_SD2_RAS_N, O_SD2_CAS_N, O_SD2_WE_N, O_SD2_LDQM, O_SD2_UDQM;
  wire [1:0] O_SD2_BS;
  wire [12:0] O_SD2_A;

  always #10 I_CLK = ~I_CLK; // 50 MHz

  initial begin
    #200 I_RST_N = 1'b1;
    #50000000;
    $display("[sim] fpga_top smoke done. O_UART_TXD=%b O_LEDS=%b", O_UART_TXD, O_LEDS);
  end

  fpga_top dut (
    .I_CLK(I_CLK), .I_RST_N(I_RST_N), .O_LEDS(O_LEDS),
    .O_SD_CLK(O_SD_CLK), .O_SD_CKE(O_SD_CKE), .O_SD_CS_N(O_SD_CS_N), .O_SD_RAS_N(O_SD_RAS_N), .O_SD_CAS_N(O_SD_CAS_N), .O_SD_WE_N(O_SD_WE_N),
    .O_SD_LDQM(O_SD_LDQM), .O_SD_UDQM(O_SD_UDQM), .O_SD_BS(O_SD_BS), .O_SD_A(O_SD_A), .T_SD_DQ(T_SD_DQ),
    .O_VGA_HSYNC(O_VGA_HSYNC), .O_VGA_VSYNC(O_VGA_VSYNC), .O_VGA_R(O_VGA_R), .O_VGA_G(O_VGA_G), .O_VGA_B(O_VGA_B),
    .O_UART_TXD(O_UART_TXD), .I_UART_RXD(I_UART_RXD), .O_UART_GND(O_UART_GND),
    .O_FLASH_CS_N(O_FLASH_CS_N), .O_FLASH_CLK(O_FLASH_CLK), .T_FLASH_IO(T_FLASH_IO),
    .O_SD_CARD_CLK(O_SD_CARD_CLK), .T_SD_CARD_CMD(T_SD_CARD_CMD), .T_SD_CARD_DAT(T_SD_CARD_DAT),
    .O_SD2_CLK(O_SD2_CLK), .O_SD2_CS_N(O_SD2_CS_N), .O_SD2_RAS_N(O_SD2_RAS_N), .O_SD2_CAS_N(O_SD2_CAS_N), .O_SD2_WE_N(O_SD2_WE_N),
    .O_SD2_LDQM(O_SD2_LDQM), .O_SD2_UDQM(O_SD2_UDQM), .O_SD2_BS(O_SD2_BS), .O_SD2_A(O_SD2_A), .T_SD2_DQ(T_SD2_DQ)
  );
`endif

endmodule
