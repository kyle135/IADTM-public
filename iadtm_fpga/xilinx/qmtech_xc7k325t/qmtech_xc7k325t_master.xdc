# Author: Kyle D. Gilsdorf
# QMTECH XC7K325T development board (XC7K325T-1FFG676C): master constraints. Every line that
# sets a pin is commented out: copy the ones a design uses into its own XDC, uncomment them
# and rename the ports. The board shell's are in qmtech_xc7k325t.xdc.
#
# Pins are from QMTECH's schematic, QMTECH-XC7K325T-DEVELOPMENT-BOARD_SCHEMATIC_20231120_V01,
# in https://github.com/ChinaQMTECH/QMTECH_Kintex-7_Development_Board. (QMTECH's
# XC7K325T_CORE_BOARD is another board, with other pins.) All 400 I/O balls on it carry the
# function Vivado gives them for xc7k325tffg676-1. "make pin_check" compares every pin used
# in this folder with this file.
#
# Banks: 0, 13, 14, 15 and 16 have 3.3 V. Bank 12 (JP5, SW2, SW3) has VCCO_12, 3.3 V through
# R31 and R32 as the board ships. Banks 32 and 33 have 1.8 V and go only to the Raspberry Pi
# CM4 connector. Bank 34 has 1.5 V and is the DDR3's. 12 to 16 are High Range banks, 32 to 34
# High Performance.
#
# Not listed, because no part of the FPGA is on them: the two HDMI sockets, the four USB
# sockets, the mini USB, the Ethernet jack and the microSD slot. They are wired to the CM4
# connector and need a CM4 (or a compatible module) fitted. Also not listed: the FPGA pins that
# go to that connector (28 GPIO in banks 15 and 16, four more in bank 15, and banks 32 and 33).

## Clock: 50 MHz oscillator Y1 (bank 14)
#set_property -dict { PACKAGE_PIN F22  IOSTANDARD LVCMOS33 } [get_ports { clk_50    }] ; # Y1           IO_L12P_T1_MRCC_14
#create_clock -period 20.000 -name clk_50 [get_ports { clk_50 }]

## LEDs: lit by 0 (bank 13). D4 is the 3.3 V supply and D1 is DONE; neither is on an I/O.
#set_property -dict { PACKAGE_PIN R26  IOSTANDARD LVCMOS33 } [get_ports { led_n[0]  }] ; # D2 (LED2)    IO_L2P_T0_13
#set_property -dict { PACKAGE_PIN P26  IOSTANDARD LVCMOS33 } [get_ports { led_n[1]  }] ; # D3 (LED3)    IO_L2N_T0_13
#set_property -dict { PACKAGE_PIN N26  IOSTANDARD LVCMOS33 } [get_ports { led_n[2]  }] ; # D7 (LED4)    IO_L5P_T0_13

## Buttons: 0 while pressed, 4.7K to VCCO_12 (bank 12). SW1 is PROGRAM_B, not an I/O.
#set_property -dict { PACKAGE_PIN V26  IOSTANDARD LVCMOS33 } [get_ports { sw2_n     }] ; # SW2          IO_L4N_T0_12
#set_property -dict { PACKAGE_PIN U26  IOSTANDARD LVCMOS33 } [get_ports { sw3_n     }] ; # SW3          IO_L4P_T0_12

## Pmod J11 (3.3 V; pins 1-3 and 7-9 bank 15, 4 and 10 bank 14). Pins 1/7, 2/8, 3/9 and 4/10 are
## P/N pairs (2/8 and 4/10 with N on the top row): the one for a DVI or HDMI module.
#set_property -dict { PACKAGE_PIN C16  IOSTANDARD LVCMOS33 } [get_ports { j11[1]    }] ; # J11 pin 1    IO_L1P_T0_AD0P_15
#set_property -dict { PACKAGE_PIN A17  IOSTANDARD LVCMOS33 } [get_ports { j11[2]    }] ; # J11 pin 2    IO_L3N_T0_DQS_AD1N_15
#set_property -dict { PACKAGE_PIN A18  IOSTANDARD LVCMOS33 } [get_ports { j11[3]    }] ; # J11 pin 3    IO_L2P_T0_AD8P_15
#set_property -dict { PACKAGE_PIN A20  IOSTANDARD LVCMOS33 } [get_ports { j11[4]    }] ; # J11 pin 4    IO_L8N_T1_D12_14
#set_property -dict { PACKAGE_PIN B16  IOSTANDARD LVCMOS33 } [get_ports { j11[7]    }] ; # J11 pin 7    IO_L1N_T0_AD0N_15
#set_property -dict { PACKAGE_PIN B17  IOSTANDARD LVCMOS33 } [get_ports { j11[8]    }] ; # J11 pin 8    IO_L3P_T0_DQS_AD1P_15
#set_property -dict { PACKAGE_PIN A19  IOSTANDARD LVCMOS33 } [get_ports { j11[9]    }] ; # J11 pin 9    IO_L2N_T0_AD8N_15
#set_property -dict { PACKAGE_PIN B20  IOSTANDARD LVCMOS33 } [get_ports { j11[10]   }] ; # J11 pin 10   IO_L8P_T1_D11_14

## Pmod J12 (3.3 V, bank 14). Pairs: 1/7, 2/8 and 3/9 (3/9 with N on the top row). Pins 4 and
## 10 are two N pins of different pairs.
#set_property -dict { PACKAGE_PIN E21  IOSTANDARD LVCMOS33 } [get_ports { j12[1]    }] ; # J12 pin 1    IO_L9P_T1_DQS_14
#set_property -dict { PACKAGE_PIN D23  IOSTANDARD LVCMOS33 } [get_ports { j12[2]    }] ; # J12 pin 2    IO_L11P_T1_SRCC_14
#set_property -dict { PACKAGE_PIN D25  IOSTANDARD LVCMOS33 } [get_ports { j12[3]    }] ; # J12 pin 3    IO_L15N_T2_DQS_DOUT_CSO_B_14
#set_property -dict { PACKAGE_PIN F23  IOSTANDARD LVCMOS33 } [get_ports { j12[4]    }] ; # J12 pin 4    IO_L13N_T2_MRCC_14
#set_property -dict { PACKAGE_PIN E22  IOSTANDARD LVCMOS33 } [get_ports { j12[7]    }] ; # J12 pin 7    IO_L9N_T1_DQS_D13_14
#set_property -dict { PACKAGE_PIN D24  IOSTANDARD LVCMOS33 } [get_ports { j12[8]    }] ; # J12 pin 8    IO_L11N_T1_SRCC_14
#set_property -dict { PACKAGE_PIN E25  IOSTANDARD LVCMOS33 } [get_ports { j12[9]    }] ; # J12 pin 9    IO_L15P_T2_DQS_RDWR_B_14
#set_property -dict { PACKAGE_PIN F24  IOSTANDARD LVCMOS33 } [get_ports { j12[10]   }] ; # J12 pin 10   IO_L14N_T2_SRCC_14

## Pmod J13 (3.3 V, bank 14). Pairs 1/7 (N on the top row), 2/8 (likewise), 3/9 and 4/10.
## Pin 8 (B25) is PUDC_B with R39, 1K to ground: do not put USB data or an input that expects a
## pull-up there. An output or an unused module pin is fine.
#set_property -dict { PACKAGE_PIN A24  IOSTANDARD LVCMOS33 } [get_ports { j13[1]    }] ; # J13 pin 1    IO_L4N_T0_D05_14
#set_property -dict { PACKAGE_PIN B26  IOSTANDARD LVCMOS33 } [get_ports { j13[2]    }] ; # J13 pin 2    IO_L3N_T0_DQS_EMCCLK_14
#set_property -dict { PACKAGE_PIN D26  IOSTANDARD LVCMOS33 } [get_ports { j13[3]    }] ; # J13 pin 3    IO_L5P_T0_D06_14
#set_property -dict { PACKAGE_PIN F25  IOSTANDARD LVCMOS33 } [get_ports { j13[4]    }] ; # J13 pin 4    IO_L17P_T2_A14_D30_14
#set_property -dict { PACKAGE_PIN A23  IOSTANDARD LVCMOS33 } [get_ports { j13[7]    }] ; # J13 pin 7    IO_L4P_T0_D04_14
#set_property -dict { PACKAGE_PIN B25  IOSTANDARD LVCMOS33 } [get_ports { j13[8]    }] ; # J13 pin 8    IO_L3P_T0_DQS_PUDC_B_14
#set_property -dict { PACKAGE_PIN C26  IOSTANDARD LVCMOS33 } [get_ports { j13[9]    }] ; # J13 pin 9    IO_L5N_T0_D07_14
#set_property -dict { PACKAGE_PIN E26  IOSTANDARD LVCMOS33 } [get_ports { j13[10]   }] ; # J13 pin 10   IO_L17N_T2_A13_D29_14

## JP5, 50-pin header (bank 12). Pins 1, 2, 47 and 48 are ground, 3 and 4 VCCO_12, 49 and 50 5 V.
## Each odd pin and the even one beside it are a P/N pair. If VCCO_12 is ever changed (R31 and R32
## off, another supply on pins 3 and 4), these and SW2 and SW3 change with it.
#set_property -dict { PACKAGE_PIN AD21 IOSTANDARD LVCMOS33 } [get_ports { jp5[5]    }] ; # JP5 pin 5    IO_L19P_T3_12
#set_property -dict { PACKAGE_PIN AE21 IOSTANDARD LVCMOS33 } [get_ports { jp5[6]    }] ; # JP5 pin 6    IO_L19N_T3_VREF_12
#set_property -dict { PACKAGE_PIN AE22 IOSTANDARD LVCMOS33 } [get_ports { jp5[7]    }] ; # JP5 pin 7    IO_L24P_T3_12
#set_property -dict { PACKAGE_PIN AF22 IOSTANDARD LVCMOS33 } [get_ports { jp5[8]    }] ; # JP5 pin 8    IO_L24N_T3_12
#set_property -dict { PACKAGE_PIN AE23 IOSTANDARD LVCMOS33 } [get_ports { jp5[9]    }] ; # JP5 pin 9    IO_L22P_T3_12
#set_property -dict { PACKAGE_PIN AF23 IOSTANDARD LVCMOS33 } [get_ports { jp5[10]   }] ; # JP5 pin 10   IO_L22N_T3_12
#set_property -dict { PACKAGE_PIN V21  IOSTANDARD LVCMOS33 } [get_ports { jp5[11]   }] ; # JP5 pin 11   IO_L6P_T0_12
#set_property -dict { PACKAGE_PIN W21  IOSTANDARD LVCMOS33 } [get_ports { jp5[12]   }] ; # JP5 pin 12   IO_L6N_T0_VREF_12
#set_property -dict { PACKAGE_PIN Y22  IOSTANDARD LVCMOS33 } [get_ports { jp5[13]   }] ; # JP5 pin 13   IO_L13P_T2_MRCC_12
#set_property -dict { PACKAGE_PIN AA22 IOSTANDARD LVCMOS33 } [get_ports { jp5[14]   }] ; # JP5 pin 14   IO_L13N_T2_MRCC_12
#set_property -dict { PACKAGE_PIN AF24 IOSTANDARD LVCMOS33 } [get_ports { jp5[15]   }] ; # JP5 pin 15   IO_L20P_T3_12
#set_property -dict { PACKAGE_PIN AF25 IOSTANDARD LVCMOS33 } [get_ports { jp5[16]   }] ; # JP5 pin 16   IO_L20N_T3_12
#set_property -dict { PACKAGE_PIN AB21 IOSTANDARD LVCMOS33 } [get_ports { jp5[17]   }] ; # JP5 pin 17   IO_L18P_T2_12
#set_property -dict { PACKAGE_PIN AC21 IOSTANDARD LVCMOS33 } [get_ports { jp5[18]   }] ; # JP5 pin 18   IO_L18N_T2_12
#set_property -dict { PACKAGE_PIN AB22 IOSTANDARD LVCMOS33 } [get_ports { jp5[19]   }] ; # JP5 pin 19   IO_L17P_T2_12
#set_property -dict { PACKAGE_PIN AC22 IOSTANDARD LVCMOS33 } [get_ports { jp5[20]   }] ; # JP5 pin 20   IO_L17N_T2_12
#set_property -dict { PACKAGE_PIN AD23 IOSTANDARD LVCMOS33 } [get_ports { jp5[21]   }] ; # JP5 pin 21   IO_L16P_T2_12
#set_property -dict { PACKAGE_PIN AD24 IOSTANDARD LVCMOS33 } [get_ports { jp5[22]   }] ; # JP5 pin 22   IO_L16N_T2_12
#set_property -dict { PACKAGE_PIN AC23 IOSTANDARD LVCMOS33 } [get_ports { jp5[23]   }] ; # JP5 pin 23   IO_L14P_T2_SRCC_12
#set_property -dict { PACKAGE_PIN AC24 IOSTANDARD LVCMOS33 } [get_ports { jp5[24]   }] ; # JP5 pin 24   IO_L14N_T2_SRCC_12
#set_property -dict { PACKAGE_PIN AD25 IOSTANDARD LVCMOS33 } [get_ports { jp5[25]   }] ; # JP5 pin 25   IO_L23P_T3_12
#set_property -dict { PACKAGE_PIN AE25 IOSTANDARD LVCMOS33 } [get_ports { jp5[26]   }] ; # JP5 pin 26   IO_L23N_T3_12
#set_property -dict { PACKAGE_PIN AA23 IOSTANDARD LVCMOS33 } [get_ports { jp5[27]   }] ; # JP5 pin 27   IO_L11P_T1_SRCC_12
#set_property -dict { PACKAGE_PIN AB24 IOSTANDARD LVCMOS33 } [get_ports { jp5[28]   }] ; # JP5 pin 28   IO_L11N_T1_SRCC_12
#set_property -dict { PACKAGE_PIN AA25 IOSTANDARD LVCMOS33 } [get_ports { jp5[29]   }] ; # JP5 pin 29   IO_L7P_T1_12
#set_property -dict { PACKAGE_PIN AB25 IOSTANDARD LVCMOS33 } [get_ports { jp5[30]   }] ; # JP5 pin 30   IO_L7N_T1_12
#set_property -dict { PACKAGE_PIN Y23  IOSTANDARD LVCMOS33 } [get_ports { jp5[31]   }] ; # JP5 pin 31   IO_L12P_T1_MRCC_12
#set_property -dict { PACKAGE_PIN AA24 IOSTANDARD LVCMOS33 } [get_ports { jp5[32]   }] ; # JP5 pin 32   IO_L12N_T1_MRCC_12
#set_property -dict { PACKAGE_PIN AD26 IOSTANDARD LVCMOS33 } [get_ports { jp5[33]   }] ; # JP5 pin 33   IO_L21P_T3_DQS_12
#set_property -dict { PACKAGE_PIN AE26 IOSTANDARD LVCMOS33 } [get_ports { jp5[34]   }] ; # JP5 pin 34   IO_L21N_T3_DQS_12
#set_property -dict { PACKAGE_PIN AB26 IOSTANDARD LVCMOS33 } [get_ports { jp5[35]   }] ; # JP5 pin 35   IO_L9P_T1_DQS_12
#set_property -dict { PACKAGE_PIN AC26 IOSTANDARD LVCMOS33 } [get_ports { jp5[36]   }] ; # JP5 pin 36   IO_L9N_T1_DQS_12
#set_property -dict { PACKAGE_PIN W23  IOSTANDARD LVCMOS33 } [get_ports { jp5[37]   }] ; # JP5 pin 37   IO_L8P_T1_12
#set_property -dict { PACKAGE_PIN W24  IOSTANDARD LVCMOS33 } [get_ports { jp5[38]   }] ; # JP5 pin 38   IO_L8N_T1_12
#set_property -dict { PACKAGE_PIN Y25  IOSTANDARD LVCMOS33 } [get_ports { jp5[39]   }] ; # JP5 pin 39   IO_L10P_T1_12
#set_property -dict { PACKAGE_PIN Y26  IOSTANDARD LVCMOS33 } [get_ports { jp5[40]   }] ; # JP5 pin 40   IO_L10N_T1_12
#set_property -dict { PACKAGE_PIN W25  IOSTANDARD LVCMOS33 } [get_ports { jp5[41]   }] ; # JP5 pin 41   IO_L5P_T0_12
#set_property -dict { PACKAGE_PIN W26  IOSTANDARD LVCMOS33 } [get_ports { jp5[42]   }] ; # JP5 pin 42   IO_L5N_T0_12
#set_property -dict { PACKAGE_PIN V23  IOSTANDARD LVCMOS33 } [get_ports { jp5[43]   }] ; # JP5 pin 43   IO_L3P_T0_DQS_12
#set_property -dict { PACKAGE_PIN V24  IOSTANDARD LVCMOS33 } [get_ports { jp5[44]   }] ; # JP5 pin 44   IO_L3N_T0_DQS_12
#set_property -dict { PACKAGE_PIN U24  IOSTANDARD LVCMOS33 } [get_ports { jp5[45]   }] ; # JP5 pin 45   IO_L2P_T0_12
#set_property -dict { PACKAGE_PIN U25  IOSTANDARD LVCMOS33 } [get_ports { jp5[46]   }] ; # JP5 pin 46   IO_L2N_T0_12

## DDR3, MT41K128M16JT-125:K (bank 34, 1.5 V). For reference: the controller's own constraints
## place these, from mig/ddr3_mig.prj. CS# is grounded through R2 on the board, not driven.
#set_property PACKAGE_PIN AF5  [get_ports { ddr3_addr[0]   }] ; # IO_L21P_T3_DQS_34
#set_property PACKAGE_PIN AF2  [get_ports { ddr3_addr[1]   }] ; # IO_L24N_T3_34
#set_property PACKAGE_PIN AD6  [get_ports { ddr3_addr[2]   }] ; # IO_L18P_T2_34
#set_property PACKAGE_PIN AC6  [get_ports { ddr3_addr[3]   }] ; # IO_L16N_T2_34
#set_property PACKAGE_PIN AD4  [get_ports { ddr3_addr[4]   }] ; # IO_L19P_T3_34
#set_property PACKAGE_PIN AB6  [get_ports { ddr3_addr[5]   }] ; # IO_L16P_T2_34
#set_property PACKAGE_PIN AE2  [get_ports { ddr3_addr[6]   }] ; # IO_L22N_T3_34
#set_property PACKAGE_PIN Y5   [get_ports { ddr3_addr[7]   }] ; # IO_L17N_T2_34
#set_property PACKAGE_PIN AA4  [get_ports { ddr3_addr[8]   }] ; # IO_L13P_T2_MRCC_34
#set_property PACKAGE_PIN AE6  [get_ports { ddr3_addr[9]   }] ; # IO_L23P_T3_34
#set_property PACKAGE_PIN AE3  [get_ports { ddr3_addr[10]  }] ; # IO_L22P_T3_34
#set_property PACKAGE_PIN AD5  [get_ports { ddr3_addr[11]  }] ; # IO_L18N_T2_34
#set_property PACKAGE_PIN AB4  [get_ports { ddr3_addr[12]  }] ; # IO_L13N_T2_MRCC_34
#set_property PACKAGE_PIN Y6   [get_ports { ddr3_addr[13]  }] ; # IO_L17P_T2_34
#set_property PACKAGE_PIN AD3  [get_ports { ddr3_ba[0]     }] ; # IO_L19N_T3_VREF_34
#set_property PACKAGE_PIN AE1  [get_ports { ddr3_ba[1]     }] ; # IO_L20N_T3_34
#set_property PACKAGE_PIN AE5  [get_ports { ddr3_ba[2]     }] ; # IO_L23N_T3_34
#set_property PACKAGE_PIN AC4  [get_ports { ddr3_cas_n     }] ; # IO_L14P_T2_SRCC_34
#set_property PACKAGE_PIN AB5  [get_ports { ddr3_ck_n[0]   }] ; # IO_L15N_T2_DQS_34
#set_property PACKAGE_PIN AA5  [get_ports { ddr3_ck_p[0]   }] ; # IO_L15P_T2_DQS_34
#set_property PACKAGE_PIN AD1  [get_ports { ddr3_cke[0]    }] ; # IO_L20P_T3_34
#set_property PACKAGE_PIN V1   [get_ports { ddr3_dm[0]     }] ; # IO_L8N_T1_34
#set_property PACKAGE_PIN V3   [get_ports { ddr3_dm[1]     }] ; # IO_L4P_T0_34
#set_property PACKAGE_PIN W1   [get_ports { ddr3_dq[0]     }] ; # IO_L10P_T1_34
#set_property PACKAGE_PIN V2   [get_ports { ddr3_dq[1]     }] ; # IO_L8P_T1_34
#set_property PACKAGE_PIN Y1   [get_ports { ddr3_dq[2]     }] ; # IO_L10N_T1_34
#set_property PACKAGE_PIN Y3   [get_ports { ddr3_dq[3]     }] ; # IO_L7P_T1_34
#set_property PACKAGE_PIN AC2  [get_ports { ddr3_dq[4]     }] ; # IO_L11N_T1_SRCC_34
#set_property PACKAGE_PIN Y2   [get_ports { ddr3_dq[5]     }] ; # IO_L7N_T1_34
#set_property PACKAGE_PIN AB2  [get_ports { ddr3_dq[6]     }] ; # IO_L11P_T1_SRCC_34
#set_property PACKAGE_PIN AA3  [get_ports { ddr3_dq[7]     }] ; # IO_L12P_T1_MRCC_34
#set_property PACKAGE_PIN U1   [get_ports { ddr3_dq[8]     }] ; # IO_L2N_T0_34
#set_property PACKAGE_PIN V4   [get_ports { ddr3_dq[9]     }] ; # IO_L6P_T0_34
#set_property PACKAGE_PIN U6   [get_ports { ddr3_dq[10]    }] ; # IO_L1P_T0_34
#set_property PACKAGE_PIN W3   [get_ports { ddr3_dq[11]    }] ; # IO_L4N_T0_34
#set_property PACKAGE_PIN V6   [get_ports { ddr3_dq[12]    }] ; # IO_L5N_T0_34
#set_property PACKAGE_PIN U2   [get_ports { ddr3_dq[13]    }] ; # IO_L2P_T0_34
#set_property PACKAGE_PIN U7   [get_ports { ddr3_dq[14]    }] ; # IO_L5P_T0_34
#set_property PACKAGE_PIN U5   [get_ports { ddr3_dq[15]    }] ; # IO_L1N_T0_34
#set_property PACKAGE_PIN AC1  [get_ports { ddr3_dqs_n[0]  }] ; # IO_L9N_T1_DQS_34
#set_property PACKAGE_PIN W5   [get_ports { ddr3_dqs_n[1]  }] ; # IO_L3N_T0_DQS_34
#set_property PACKAGE_PIN AB1  [get_ports { ddr3_dqs_p[0]  }] ; # IO_L9P_T1_DQS_34
#set_property PACKAGE_PIN W6   [get_ports { ddr3_dqs_p[1]  }] ; # IO_L3P_T0_DQS_34
#set_property PACKAGE_PIN AF3  [get_ports { ddr3_odt[0]    }] ; # IO_L24P_T3_34
#set_property PACKAGE_PIN AC3  [get_ports { ddr3_ras_n     }] ; # IO_L14N_T2_SRCC_34
#set_property PACKAGE_PIN W4   [get_ports { ddr3_reset_n   }] ; # IO_L6N_T0_VREF_34
#set_property PACKAGE_PIN AF4  [get_ports { ddr3_we_n      }] ; # IO_L21N_T3_DQS_34
