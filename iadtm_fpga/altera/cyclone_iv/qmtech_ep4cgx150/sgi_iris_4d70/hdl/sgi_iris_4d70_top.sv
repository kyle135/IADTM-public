//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sgi_iris_4d70_top.sv
//  Module:      sgi_iris_4d70_top
//  Description:
//      The SGI IRIS 4D/70 (sgi_iris_4d70) on the QMTECH EP4CGX150 core board and its I/O
//      board, at 25 MHz:
//
//        RAM            8 MB with parity flags in the core board's SDRAM (sgi_sdram)
//        CPU PROM       256 KB of the FPGA's block RAM, from PROM_FILE
//        serial port 0  the console: the core board's own CH340 USB port
//        serial port 1  the CP2102 module on the I/O board
//        SCSI disk 1    a raw image on the microSD module on the I/O board (sgi_sd_disk)
//
//      Everything but serial port 1 and the disk works on the bare core board. KEY0 resets.
//      LED 0 is the CPU board's LED 0 as the PROM drives it. LED 1 lights while the disk is
//      busy, and blinks fast while it is trying a block again after an error. Both LEDs are
//      active low.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`default_nettype none
module sgi_iris_4d70_top
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter PROM_FILE  = "prom.hex",          // $readmemh image, 65536 words
    parameter NVRAM_FILE = "nvram.hex"          // $readmemh image, 2048 bytes
)
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           I_CLK,                // [CLK] 50 MHz oscillator
    input  wire           I_RST_N,              // KEY0, active low
    //------------------------------------------//---------------------------------------
    // Serial ports                             // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           I_UART_RXD,           // Port 0, from the PC (CH340)
    output wire           O_UART_TXD,           // Port 0, to the PC
    input  wire           I_UART1_RXD,          // Port 1, from the PC (CP2102)
    output wire           O_UART1_TXD,          // Port 1, to the PC
    output wire           O_UART1_GND,          // The CP2102 module's ground, on a bare header
    //------------------------------------------//---------------------------------------
    // microSD, SPI mode                        // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           O_CARD_CS_N,          // DAT3
    output wire           O_CARD_CLK,           // CLK
    output wire           O_CARD_MOSI,          // CMD
    input  wire           I_CARD_MISO,          // DAT0
    //------------------------------------------//---------------------------------------
    // SDRAM #1 (core board)                    // Descriptions
    //------------------------------------------//---------------------------------------
    output wire           O_SD_CLK,             // Clock
    output wire           O_SD_CKE,             // Clock enable
    output wire           O_SD_CS_N,            // Chip select
    output wire           O_SD_RAS_N,           // Row address strobe
    output wire           O_SD_CAS_N,           // Column address strobe
    output wire           O_SD_WE_N,            // Write enable
    output wire           O_SD_LDQM,            // DQ[7:0] mask
    output wire           O_SD_UDQM,            // DQ[15:8] mask
    output wire  [1:0]    O_SD_BS,              // Bank
    output wire  [12:0]   O_SD_A,               // Address
    inout  wire  [15:0]   T_SD_DQ,              // Data
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [1:0]    O_LEDS                // Active-low LEDs
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam int CLK_HZ    = 25_000_000;
    localparam int RAM_BYTES = 8 << 20;

    //-----------------------------------------------------------------------------------
    // Clock and reset
    //-----------------------------------------------------------------------------------
    wire         w_clk, w_locked;
    logic [7:0]  r_rst_sr;
    wire         w_rst_n = r_rst_sr[7];

    /* verilator lint_off PINCONNECTEMPTY */
    sys_pll u_pll (
        .areset(!I_RST_N), .inclk0(I_CLK), .c0(), .c1(), .c2(w_clk), .locked(w_locked));
    /* verilator lint_on PINCONNECTEMPTY */

    always_ff @(posedge w_clk or negedge w_locked) begin : p_reset
        if (!w_locked) r_rst_sr <= 8'd0;
        else           r_rst_sr <= {r_rst_sr[6:0], 1'b1};
    end : p_reset

    //-----------------------------------------------------------------------------------
    // Serial inputs, registered twice
    //-----------------------------------------------------------------------------------
    logic [1:0]  r_rxd0, r_rxd1;
    always_ff @(posedge w_clk) begin : p_rxd
        if (!w_rst_n) begin
            r_rxd0 <= 2'b11;
            r_rxd1 <= 2'b11;
        end else begin
            r_rxd0 <= {r_rxd0[0], I_UART_RXD};
            r_rxd1 <= {r_rxd1[0], I_UART1_RXD};
        end
    end : p_rxd

    //-----------------------------------------------------------------------------------
    // The machine
    //-----------------------------------------------------------------------------------
    logic        w_rom_req, r_rom_ack;
    logic [17:2] w_rom_adr;
    logic [31:0] r_rom_dat;
    logic        w_mem_req, w_mem_we, w_mem_ack;
    logic [$clog2(RAM_BYTES)-1:2] w_mem_adr;
    logic [3:0]  w_mem_be, w_mem_wbad, w_mem_rbad;
    logic [31:0] w_mem_wdat, w_mem_rdat;
    logic        w_present, w_blk_req, w_blk_we, w_blk_ack, w_blk_rvalid, w_blk_rready, w_blk_wvalid, w_blk_wready;
    logic [31:0] w_blocks, w_blk_lba;
    logic [7:0]  w_blk_rdata, w_blk_wdata;
    /* verilator lint_off UNUSEDSIGNAL */
    logic [5:0]  w_leds, w_txd;                 // One LED and two of the six channels have pins
    /* verilator lint_on UNUSEDSIGNAL */

    /* verilator lint_off PINCONNECTEMPTY */
    sgi_iris_4d70 #(
        .CLK_HZ(CLK_HZ), .RAM_BYTES(RAM_BYTES), .NVRAM_FILE(NVRAM_FILE)
    ) u_sgi (
        .i_clk(w_clk), .i_rst_n(w_rst_n), .i_switches(16'h0000), .i_acfail_n(1'b1), .o_leds(w_leds),
        .i_rxd({2'b11, r_rxd1[1], r_rxd0[1], 2'b11}), .o_txd(w_txd), .i_duart_ip(21'd0), .o_duart_op(),
        .o_snd_wr(), .o_snd_a0(), .o_snd_dat(),
        .o_rom_req(w_rom_req), .o_rom_adr(w_rom_adr), .i_rom_ack(r_rom_ack), .i_rom_dat(r_rom_dat),
        .o_mem_req(w_mem_req), .o_mem_we(w_mem_we), .o_mem_adr(w_mem_adr), .o_mem_be(w_mem_be),
        .o_mem_wdat(w_mem_wdat), .o_mem_wbad(w_mem_wbad),
        .i_mem_ack(w_mem_ack), .i_mem_rdat(w_mem_rdat), .i_mem_rbad(w_mem_rbad),
        .i_present({6'd0, w_present, 1'b0}), .i_cdrom(8'h00), .i_blocks({192'd0, w_blocks, 32'd0}),
        .o_blk_req(w_blk_req), .o_blk_we(w_blk_we), .o_blk_id(), .o_blk_lba(w_blk_lba),
        .i_blk_ack(w_blk_ack), .i_blk_rvalid(w_blk_rvalid), .i_blk_rdata(w_blk_rdata),
        .o_blk_rready(w_blk_rready), .o_blk_wvalid(w_blk_wvalid), .o_blk_wdata(w_blk_wdata),
        .i_blk_wready(w_blk_wready));
    /* verilator lint_on PINCONNECTEMPTY */

    // Idle until the DUART has been reset, so that power-on and KEY0 send no character
    assign O_UART_TXD  = w_txd[2] | !w_rst_n;   // DUART 1 channel A
    assign O_UART1_TXD = w_txd[3] | !w_rst_n;   // DUART 1 channel B
    assign O_UART1_GND = 1'b0;

    //-----------------------------------------------------------------------------------
    // CPU PROM: address and data registered at the block RAM, so it answers in 4 clocks
    //-----------------------------------------------------------------------------------
    (* ramstyle = "M9K" *) logic [31:0] r_prom [0:65535];
    logic [17:2] r_prom_adr;
    logic [31:0] r_prom_q;
    logic [1:0]  r_prom_run;

    initial $readmemh(PROM_FILE, r_prom);

    always_ff @(posedge w_clk) begin : p_prom_ram
        r_prom_adr <= w_rom_adr;
        r_prom_q   <= r_prom[r_prom_adr];
        r_rom_dat  <= r_prom_q;
    end : p_prom_ram

    always_ff @(posedge w_clk) begin : p_prom
        if (!w_rst_n) begin
            r_prom_run <= 2'b00;
            r_rom_ack  <= 1'b0;
        end else begin
            r_prom_run <= {r_prom_run[0], w_rom_req && (r_prom_run == 2'b00) && !r_rom_ack};
            r_rom_ack  <= r_prom_run[1];
        end
    end : p_prom

    //-----------------------------------------------------------------------------------
    // RAM and disk
    //-----------------------------------------------------------------------------------
    sgi_sdram #(.CLK_HZ(CLK_HZ), .RAM_BYTES(RAM_BYTES)) u_ram (
        .i_clk(w_clk), .i_rst_n(w_rst_n),
        .i_mem_req(w_mem_req), .i_mem_we(w_mem_we), .i_mem_adr(w_mem_adr), .i_mem_be(w_mem_be),
        .i_mem_wdat(w_mem_wdat), .i_mem_wbad(w_mem_wbad),
        .o_mem_ack(w_mem_ack), .o_mem_rdat(w_mem_rdat), .o_mem_rbad(w_mem_rbad),
        .o_sd_clk(O_SD_CLK), .o_sd_cke(O_SD_CKE), .o_sd_cs_n(O_SD_CS_N), .o_sd_ras_n(O_SD_RAS_N),
        .o_sd_cas_n(O_SD_CAS_N), .o_sd_we_n(O_SD_WE_N), .o_sd_ldqm(O_SD_LDQM), .o_sd_udqm(O_SD_UDQM),
        .o_sd_bs(O_SD_BS), .o_sd_a(O_SD_A), .t_sd_dq(T_SD_DQ));

    logic        w_busy, w_retry;
    sgi_sd_disk u_disk (
        .i_clk(w_clk), .i_rst_n(w_rst_n),
        .o_present(w_present), .o_blocks(w_blocks), .o_busy(w_busy), .o_retry(w_retry),
        .i_blk_req(w_blk_req), .i_blk_we(w_blk_we), .i_blk_lba(w_blk_lba), .o_blk_ack(w_blk_ack),
        .o_blk_rvalid(w_blk_rvalid), .o_blk_rdata(w_blk_rdata), .i_blk_rready(w_blk_rready),
        .i_blk_wvalid(w_blk_wvalid), .i_blk_wdata(w_blk_wdata), .o_blk_wready(w_blk_wready),
        .o_sd_cs_n(O_CARD_CS_N), .o_sd_sclk(O_CARD_CLK), .o_sd_mosi(O_CARD_MOSI),
        .i_sd_miso(I_CARD_MISO));

    //-----------------------------------------------------------------------------------
    // LEDs
    //-----------------------------------------------------------------------------------
    logic [21:0] r_blink;                       // About 6 Hz
    always_ff @(posedge w_clk) begin : p_blink
        if (!w_rst_n) r_blink <= '0;
        else          r_blink <= r_blink + 22'd1;
    end : p_blink
    assign O_LEDS = {!(w_retry ? r_blink[21] : w_busy), !w_leds[0]};

endmodule : sgi_iris_4d70_top
`default_nettype wire
