`timescale 1ns/1ps
module fpga_top_tb;
  reg I_CLK = 1'b0;
  reg I_RST_N = 1'b0;
  reg [3:0] I_CKEY = 4'hF;
  reg I_PS2_KBD_CLK = 1'b1;
  reg I_PS2_KBD_DATA = 1'b1;
  reg I_PS2_MOUSE_CLK = 1'b1;
  reg I_PS2_MOUSE_DATA = 1'b1;
  reg I_UART_RXD = 1'b1;
  wire O_UART_TXD;
  tri T_I2C0_SCL, T_I2C0_SDA, T_I2C1_SCL, T_I2C1_SDA;
  tri [3:0] T_FLASH_IO;
  tri T_SD_CARD_CMD;
  tri [3:0] T_SD_CARD_DAT;
  reg I_SD_CARD_CD = 1'b1;
  tri [15:0] T_SD_DQ;
  tri [31:0] T_HR_DQ;
  tri [3:0] T_HR_RWDS;
  wire [3:0] O_LEDS;
  wire O_SD_CLK, O_SD_CKE, O_SD_CS_N, O_SD_RAS_N, O_SD_CAS_N, O_SD_WE_N, O_SD_LDQM, O_SD_UDQM;
  wire [1:0] O_SD_BS;
  wire [12:0] O_SD_A;
  wire O_VGA_HSYNC, O_VGA_VSYNC;
  wire [3:0] O_VGA_R, O_VGA_G, O_VGA_B;
  wire O_FLASH_CS_N, O_FLASH_CLK;
  wire O_SD_CARD_CLK;
  wire O_HR_CLK, O_HR_CS_N, O_HR_RSTN;
  wire O_BEEP;
  reg I_IR = 1'b1;
  wire O_LCD_RW, O_LCD_RS, O_LCD_EN;
  wire [7:0] O_LCD_D;

  always #10 I_CLK = ~I_CLK; // 50 MHz

  initial begin
    #200 I_RST_N = 1'b1;
    #50000000;
    $display("[sim] done. O_UART_TXD=%b O_LEDS=%b", O_UART_TXD, O_LEDS);
    $finish;
  end

  fpga_top dut (
    .I_CLK(I_CLK), .I_RST_N(I_RST_N), .O_LEDS(O_LEDS), .I_CKEY(I_CKEY),
    .O_SD_CLK(O_SD_CLK), .O_SD_CKE(O_SD_CKE), .O_SD_CS_N(O_SD_CS_N), .O_SD_RAS_N(O_SD_RAS_N), .O_SD_CAS_N(O_SD_CAS_N), .O_SD_WE_N(O_SD_WE_N),
    .O_SD_LDQM(O_SD_LDQM), .O_SD_UDQM(O_SD_UDQM), .O_SD_BS(O_SD_BS), .O_SD_A(O_SD_A), .T_SD_DQ(T_SD_DQ),
    .O_VGA_HSYNC(O_VGA_HSYNC), .O_VGA_VSYNC(O_VGA_VSYNC), .O_VGA_R(O_VGA_R), .O_VGA_G(O_VGA_G), .O_VGA_B(O_VGA_B),
    .I_PS2_KBD_CLK(I_PS2_KBD_CLK), .I_PS2_KBD_DATA(I_PS2_KBD_DATA), .I_PS2_MOUSE_CLK(I_PS2_MOUSE_CLK), .I_PS2_MOUSE_DATA(I_PS2_MOUSE_DATA),
    .O_UART_TXD(O_UART_TXD), .I_UART_RXD(I_UART_RXD),
    .T_I2C0_SCL(T_I2C0_SCL), .T_I2C0_SDA(T_I2C0_SDA), .T_I2C1_SCL(T_I2C1_SCL), .T_I2C1_SDA(T_I2C1_SDA),
    .O_FLASH_CS_N(O_FLASH_CS_N), .O_FLASH_CLK(O_FLASH_CLK), .T_FLASH_IO(T_FLASH_IO),
    .O_SD_CARD_CLK(O_SD_CARD_CLK), .T_SD_CARD_CMD(T_SD_CARD_CMD), .T_SD_CARD_DAT(T_SD_CARD_DAT), .I_SD_CARD_CD(I_SD_CARD_CD),
    .O_HR_CLK(O_HR_CLK), .O_HR_CS_N(O_HR_CS_N), .O_HR_RSTN(O_HR_RSTN), .T_HR_DQ(T_HR_DQ), .T_HR_RWDS(T_HR_RWDS),
    .O_BEEP(O_BEEP), .I_IR(I_IR), .O_LCD_RW(O_LCD_RW), .O_LCD_RS(O_LCD_RS), .O_LCD_EN(O_LCD_EN), .O_LCD_D(O_LCD_D)
  );
endmodule
