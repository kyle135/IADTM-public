//---------------------------------------------------------------------------------------
//  fpga_top_tb.sv
//  Verification-suite entry point for the EP4CGX150 board.
//
//  This harness runs the board-level self-checking testbenches and aggregates a single
//  PASS/FAIL summary. Each checker is a self-contained module that owns its clocks, reset,
//  and stimulus, reports individual [PASS]/[FAIL] lines, and raises o_done/o_fail -- none
//  of them call $finish (this harness owns run termination and the global timeout).
//
//  Checkers instantiated here (always compiled, no external sim libraries required):
//    * sdram_512m16_controller_tb -- SDRAM #2 controller (TANG SDRAM V1.1, 64 MB dual-die):
//        JEDEC init, read data return, A9 die-select / A10 auto-precharge addressing.
//    * apb_sdram_cdc_tb            -- apb_sdram in SD_ASYNC mode: 20 MHz APB <-> 50 MHz
//        controller toggle-handshake CDC (init status, write, read across the crossing).
//
//  Related verification NOT run here (separate benches, run from their own directories):
//    * iadtm_ip/units/apb/apb_sdcard/hvl/apb_sdcard_tb.sv -- SDIO 4-bit card core unit TB.
//
//  The full-SoC smoke instantiation of fpga_top is gated behind `FPGA_TOP_SMOKE because it
//  contains an ALTPLL that requires the Altera simulation libraries (altera_mf) to elaborate;
//  plain `iverilog -g2012` of this file (no define) runs the self-contained checkers only:
//
//    iverilog -g2012 -o /tmp/fts \
//      iadtm_fpga/altera/cyclone_iv_ep4cgx150/hdl/sdram_512m16_controller.sv \
//      iadtm_ip/units/apb/apb_sdram/hdl/apb_sdram.sv \
//      iadtm_fpga/altera/cyclone_iv_ep4cgx150/hvl/sdram_512m16_controller_tb.sv \
//      iadtm_fpga/altera/cyclone_iv_ep4cgx150/hvl/apb_sdram_cdc_tb.sv \
//      iadtm_fpga/altera/cyclone_iv_ep4cgx150/hvl/fpga_top_tb.sv && /tmp/fts
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
module fpga_top_tb;

  // ----------------------------------------------------------------------------
  // Board-level self-checking testbenches (no external sim libraries required).
  // ----------------------------------------------------------------------------
  wire ctrl_done, ctrl_fail;
  wire cdc_done,  cdc_fail;

  sdram_512m16_controller_tb u_ctrl (.o_done(ctrl_done), .o_fail(ctrl_fail));
  apb_sdram_cdc_tb           u_cdc  (.o_done(cdc_done),  .o_fail(cdc_fail));

  // ----------------------------------------------------------------------------
  // Orchestration: wait for every checker to finish, then summarize once.
  // ----------------------------------------------------------------------------
  initial begin : orchestrator
    wait (ctrl_done && cdc_done);
    #1;
    $display("========================================================");
    $display("  EP4CGX150 verification suite summary");
    $display("--------------------------------------------------------");
    $display("  sdram_512m16_controller_tb : %s", ctrl_fail ? "FAIL" : "PASS");
    $display("  apb_sdram_cdc_tb           : %s", cdc_fail  ? "FAIL" : "PASS");
    $display("--------------------------------------------------------");
    if (ctrl_fail || cdc_fail)
      $display("  RESULT: FAIL");
    else
      $display("  RESULT: PASS");
    $display("========================================================");
    $finish;
  end

  // Global watchdog: no single checker should take anywhere near this long.
  initial begin : watchdog
    #5_000_000;
    $display("[fpga_top_tb] TIMEOUT -- a checker never asserted o_done (ctrl_done=%b cdc_done=%b)",
             ctrl_done, cdc_done);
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
  reg [3:0] I_CKEY = 4'hF;
  reg I_UART_RXD = 1'b1;
  wire O_UART_TXD;
  wire O_UART_GND;
  tri [3:0] T_FLASH_IO;
  tri T_SD_CARD_CMD;
  tri [3:0] T_SD_CARD_DAT;
  tri [15:0] T_SD_DQ;
  tri [15:0] T_SD2_DQ;
  wire [3:0] O_LEDS;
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
  wire O_BEEP;
  reg I_IR = 1'b1;

  always #10 I_CLK = ~I_CLK; // 50 MHz

  initial begin
    #200 I_RST_N = 1'b1;
    #50000000;
    $display("[sim] fpga_top smoke done. O_UART_TXD=%b O_LEDS=%b", O_UART_TXD, O_LEDS);
  end

  fpga_top dut (
    .I_CLK(I_CLK), .I_RST_N(I_RST_N), .O_LEDS(O_LEDS), .I_CKEY(I_CKEY),
    .O_SD_CLK(O_SD_CLK), .O_SD_CKE(O_SD_CKE), .O_SD_CS_N(O_SD_CS_N), .O_SD_RAS_N(O_SD_RAS_N), .O_SD_CAS_N(O_SD_CAS_N), .O_SD_WE_N(O_SD_WE_N),
    .O_SD_LDQM(O_SD_LDQM), .O_SD_UDQM(O_SD_UDQM), .O_SD_BS(O_SD_BS), .O_SD_A(O_SD_A), .T_SD_DQ(T_SD_DQ),
    .O_VGA_HSYNC(O_VGA_HSYNC), .O_VGA_VSYNC(O_VGA_VSYNC), .O_VGA_R(O_VGA_R), .O_VGA_G(O_VGA_G), .O_VGA_B(O_VGA_B),
    .O_UART_TXD(O_UART_TXD), .I_UART_RXD(I_UART_RXD), .O_UART_GND(O_UART_GND),
    .O_FLASH_CS_N(O_FLASH_CS_N), .O_FLASH_CLK(O_FLASH_CLK), .T_FLASH_IO(T_FLASH_IO),
    .O_SD_CARD_CLK(O_SD_CARD_CLK), .T_SD_CARD_CMD(T_SD_CARD_CMD), .T_SD_CARD_DAT(T_SD_CARD_DAT),
    .O_SD2_CLK(O_SD2_CLK), .O_SD2_CS_N(O_SD2_CS_N), .O_SD2_RAS_N(O_SD2_RAS_N), .O_SD2_CAS_N(O_SD2_CAS_N), .O_SD2_WE_N(O_SD2_WE_N),
    .O_SD2_LDQM(O_SD2_LDQM), .O_SD2_UDQM(O_SD2_UDQM), .O_SD2_BS(O_SD2_BS), .O_SD2_A(O_SD2_A), .T_SD2_DQ(T_SD2_DQ),
    .O_BEEP(O_BEEP), .I_IR(I_IR)
  );
`endif

endmodule
