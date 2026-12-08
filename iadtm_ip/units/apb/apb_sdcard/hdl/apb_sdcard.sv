//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_sdcard.sv
//  Module:      apb_sdcard
//  Description:
//      APB slave register-mapped SD/microSD ("disk") controller wrapping sd_sdio_core.
//      Native SD mode, 1- or 4-bit DAT bus, one 512-byte block per data command. Firmware
//      sequences the protocol (CMD0/8, ACMD41, CMD2/3/7, ACMD6, CMD16, CMD17/24, ...) by
//      writing ARG/CMD then pulsing CTRL.start; the core frames CRC7/CRC16, captures the
//      response, and moves the block through the 128x32 buffer window (ADDR_DATA).
//
//      Register map (byte offsets within the 64-byte slot; D=32):
//        0x00 ARG     [31:0] rw  command argument
//        0x04 CMD     [5:0] index, [7:6] resp_type (0 none,1 R48,2 R136,3 R48+busy),
//                     [8] data_present, [9] data_write (1=to card)              rw
//        0x08 CTRL    [0] start (W1, self-clear), [1] bus_width4, [2] clk_en,
//                     [4] buf_ptr_reset (W1)                                    rw
//        0x0C CLKDIV  [15:0] SD_CLK half-period-1 (SD_CLK = pclk/(2*(div+1)))   rw
//        0x10 STATUS  [0] busy, [1] cmd_crc_err, [2] cmd_timeout, [3] dat_crc_err,
//                     [4] dat0_busy, [5] card_detect (raw i_sd_cd)              ro
//        0x14 RESP0   [31:0] response bits [31:0]                               ro
//        0x18 RESP1   response [63:32]                                          ro
//        0x1C RESP2   response [95:64]                                          ro
//        0x20 RESP3   response [127:96]                                         ro
//        0x24 DATA    [31:0] block buffer at BUFPTR; access auto-increments     rw
//        0x28 BUFPTR  [6:0] buffer word pointer (0..127)                        rw
//        0x2C IRQ     [0] pending (W1C), [1] enable                             rw
//
//  Date:        2026-07-23
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_sdcard
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer D = 32,                   // APB data width in bits
    parameter integer A = 8,                    // APB address width in bits
    parameter integer O = 8,                    // APB slave-select bus width (one-hot)
    parameter integer I = 7                     // This slave's index within i_pselx
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,              // Peripheral clock
    input  wire            i_presetn,           // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB slave interface                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [A-1:0]    i_paddr,             // APB byte address
    input  wire [2:0]      i_pprot,             // APB protection (unused)
    input  wire [O-1:0]    i_pselx,             // APB slave select (one-hot)
    input  wire            i_penable,           // APB enable
    input  wire            i_pwrite,            // APB write direction
    input  wire [D-1:0]    i_pwdata,            // APB write data
    input  wire [(D/8)-1:0] i_pstrb,            // APB write strobe
    output logic           o_pready,            // APB ready
    output logic [D-1:0]   o_prdata,            // APB read data
    output logic           o_pslverr,           // APB slave error
    //------------------------------------------//---------------------------------------
    // SD / microSD pads                        // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_sd_clk,            // SD clock
    inout  wire            t_sd_cmd,            // SD command line (bidir)
    inout  wire [3:0]      t_sd_dat,            // SD data lines DAT[3:0] (bidir)
    input  wire            i_sd_cd,             // Card-detect (Digilent Pmod J1 pin 9)
    //------------------------------------------//---------------------------------------
    // Interrupt                                // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_irq                // Transaction-complete interrupt
);
    //-----------------------------------------------------------------------------------
    //  Local parameters (register byte offsets)
    //-----------------------------------------------------------------------------------
    localparam logic [A-1:0] ADDR_ARG    = 'h00;    // command argument
    localparam logic [A-1:0] ADDR_CMD    = 'h04;    // command index, response type, data present/write
    localparam logic [A-1:0] ADDR_CTRL   = 'h08;    // start, bus width, clock enable, buffer pointer reset
    localparam logic [A-1:0] ADDR_CLKDIV = 'h0C;    // SD_CLK half-period-1 (SD_CLK = pclk/(2*(div+1)))
    localparam logic [A-1:0] ADDR_STATUS = 'h10;    // busy, cmd/dat CRC error, cmd timeout, DAT0 busy, card detect
    localparam logic [A-1:0] ADDR_RESP0  = 'h14;    // response bits [31:0]
    localparam logic [A-1:0] ADDR_RESP1  = 'h18;    // response bits [63:32]
    localparam logic [A-1:0] ADDR_RESP2  = 'h1C;    // response bits [95:64]
    localparam logic [A-1:0] ADDR_RESP3  = 'h20;    // response bits [127:96]
    localparam logic [A-1:0] ADDR_DATA   = 'h24;    // buffer window (128x32) for block data transfer
    localparam logic [A-1:0] ADDR_BUFPTR = 'h28;    // buffer word pointer (0..127)
    localparam logic [A-1:0] ADDR_IRQ    = 'h2C;    // interrupt pending (W1C), enable

    //-----------------------------------------------------------------------------------
    // Local nets / registers
    //-----------------------------------------------------------------------------------
    // Config registers                             //-----------------------------------
    logic [ 31:0] r_arg;                            // command argument
    logic [  5:0] r_cmd_index;                      // command index (0..63)
    logic [  1:0] r_resp_type;                      // response type (0 none,1 R48,2 R136,3 R48+busy)
    logic         r_data_present;                   // 1=command has data transfer, 0=no data transfer
    logic         r_data_write;                     // 1=to card, 0=from card
    logic         r_bus_width4, r_clk_en;           // 1=4-bit DAT bus, 0=1-bit DAT bus; 1=enable SD_CLK, 0=hold SD_CLK low
    logic  [15:0] r_clk_div;                        // SD_CLK half-period-1 (SD_CLK = pclk/(2*(div+1)))
    logic [  6:0] r_buf_ptr;                        // buffer word pointer (0..127)
    logic         r_irq_enable;                     // 1=enable interrupt, 0=disable interrupt
    logic         r_irq_pending;                    // 1=transaction complete, 0=no interrupt pending
    logic         r_start;                          // 1-cycle start pulse to the core
    // APB access decode                            //-----------------------------------
    logic         w_selected;                       // This slave is selected (i_pselx[I])
    logic         w_access;                         // APB access (selected & penable)
    logic         w_wr;                             // APB write access (access & pwrite)  
    logic         w_rd;                             // APB read access (access & ~pwrite)   
    logic         w_addr_valid;                     // APB address is valid (matches one of the defined offsets)
    logic         w_unused;                         // APB protection bits are unused (XOR of all bits is 0)
    logic         w_unused_pstrb;                   // Upper APB write strobes are unused in this register map
    // Core interface                               //-----------------------------------
    logic         w_busy;                           // Core is busy (command in progress)
    logic         w_done;                           // Core has completed the transaction
    logic [127:0] w_resp;                           // Response bits (R1/R3/R7=32, R2=136)
    logic         w_cmd_crc_err;                    // Command CRC error
    logic         w_cmd_timeout;                    // Command timeout error
    logic         w_dat_crc_err;                    // Data CRC error
    logic         w_dat0_busy;                      // DAT0 line busy  
    logic [ 31:0] w_buf_rdata;                      // Buffer read data (to APB)
    // Tri-state split                              //-----------------------------------
    logic         w_cmd_out;                        // Command output (to SD card)
    logic         w_cmd_oe;                         // Command output enable (1=drive cmd_out, 0=tri-state)
    logic         w_cmd_in;                         // Command input (from SD card)
    logic [  3:0] w_dat_out;                        // Data output (to SD card)
    logic [  3:0] w_dat_in;                         // Data input (from SD card)
    logic         w_dat_oe;                         // Data output enable (1=drive dat_out, 0=tri-state)
    logic         w_buf_we;                         // Buffer write enable (1=write to buffer, 0=read from buffer)

    //-----------------------------------------------------------------------------------
    // Continuous assignments and tri-state pads
    //-----------------------------------------------------------------------------------
    assign w_selected = i_pselx[I];                 // This slave is selected (one-hot)
    assign w_access   = w_selected & i_penable;     // APB access (selected & penable)
    assign w_wr       = w_access &  i_pwrite;       // APB write access (access & pwrite)
    assign w_rd       = w_access & ~i_pwrite;       // APB read access (access & ~pwrite)
    assign w_unused   = ^i_pprot;                   // APB protection bits are unused (XOR of all bits is 0)
    assign w_unused_pstrb = ^i_pstrb[(D/8)-1:2];    // Only pstrb[1:0] are consumed by this 32-bit APB map

    assign w_addr_valid = (i_paddr == ADDR_ARG)    || (i_paddr == ADDR_CMD)    ||
                          (i_paddr == ADDR_CTRL)   || (i_paddr == ADDR_CLKDIV) ||
                          (i_paddr == ADDR_STATUS) || (i_paddr == ADDR_RESP0)  ||
                          (i_paddr == ADDR_RESP1)  || (i_paddr == ADDR_RESP2)  ||
                          (i_paddr == ADDR_RESP3)  || (i_paddr == ADDR_DATA)   ||
                          (i_paddr == ADDR_BUFPTR) || (i_paddr == ADDR_IRQ);

    assign o_irq = r_irq_pending & r_irq_enable;        // Transaction-complete interrupt is pending and enabled
    // Bidirectional pads (wrapper owns the inouts; core drives out/oe, samples in).
    assign t_sd_cmd = w_cmd_oe ? w_cmd_out : 1'bz;      // Tri-state command line (1=drive, 0=tri-state)
    assign w_cmd_in = t_sd_cmd;                         // Command input (from SD card)
    assign t_sd_dat = w_dat_oe ? w_dat_out : 4'bzzzz;   // Tri-state data lines (1=drive, 0=tri-state)
    assign w_dat_in = t_sd_dat;                         // Data input (from SD card)
    
    assign w_buf_we = w_wr && (i_paddr == ADDR_DATA);   // Buffer write enable is true when APB writes to the DATA register.

    //-----------------------------------------------------------------------------------
    // APB read mux (single-cycle; pready always high)
    //-----------------------------------------------------------------------------------
    always_comb begin : APB_READ
        o_pready  = 1'b1;
        o_prdata  = '0;
        o_pslverr = 1'b0;
        if (w_access) begin
            if (!w_addr_valid) o_pslverr = 1'b1;
            if (w_rd) begin
                unique case (i_paddr)
                    ADDR_ARG:    o_prdata = r_arg;
                    ADDR_CMD:    o_prdata = {22'd0, r_data_write, r_data_present,
                                             r_resp_type, r_cmd_index};
                    ADDR_CTRL:   o_prdata = {29'd0, r_clk_en, r_bus_width4, 1'b0};
                    ADDR_CLKDIV: o_prdata = {16'd0, r_clk_div};
                    ADDR_STATUS: o_prdata = {26'd0, i_sd_cd, w_dat0_busy, w_dat_crc_err,
                                             w_cmd_timeout, w_cmd_crc_err, w_busy};
                    ADDR_RESP0:  o_prdata = w_resp[ 31: 0];
                    ADDR_RESP1:  o_prdata = w_resp[ 63:32];
                    ADDR_RESP2:  o_prdata = w_resp[ 95:64];
                    ADDR_RESP3:  o_prdata = w_resp[127:96];
                    ADDR_DATA:   o_prdata = w_buf_rdata;
                    ADDR_BUFPTR: o_prdata = {25'd0, r_buf_ptr};
                    ADDR_IRQ:    o_prdata = {30'd0, r_irq_enable, r_irq_pending};
                    default:     o_prdata = '0;
                endcase
            end
        end
    end : APB_READ

    //-----------------------------------------------------------------------------------
    // Register file / control (sequential)
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_pclk or negedge i_presetn) begin : REGS
        if (!i_presetn) begin
            r_arg          <= 32'd0;
            r_cmd_index    <= 6'd0;
            r_resp_type    <= 2'd0;
            r_data_present <= 1'b0;
            r_data_write   <= 1'b0;
            r_bus_width4   <= 1'b0;
            r_clk_en       <= 1'b0;
            r_clk_div      <= 16'd63;      // ~safe slow default; firmware sets init/run rates
            r_buf_ptr      <= 7'd0;
            r_irq_enable   <= 1'b0;
            r_irq_pending  <= 1'b0;
            r_start        <= 1'b0;
        end
        else begin
            r_start <= 1'b0;               // start is a 1-cycle pulse

            if (w_wr) begin
                unique case (i_paddr)
                    ADDR_ARG:    if (i_pstrb[0]) r_arg <= i_pwdata;
                    ADDR_CMD: if (i_pstrb[0]) begin
                        r_cmd_index    <= i_pwdata[5:0];
                        r_resp_type    <= i_pwdata[7:6];
                        r_data_present <= i_pwdata[8];
                        r_data_write   <= i_pwdata[9];
                    end
                    ADDR_CTRL: if (i_pstrb[0]) begin
                        if (i_pwdata[0]) r_start <= 1'b1;      // start transaction
                        r_bus_width4 <= i_pwdata[1];
                        r_clk_en     <= i_pwdata[2];
                        if (i_pwdata[4]) r_buf_ptr <= 7'd0;    // buffer-pointer reset
                    end
                    ADDR_CLKDIV: if (i_pstrb[0] || i_pstrb[1]) r_clk_div <= i_pwdata[15:0];
                    ADDR_DATA:   r_buf_ptr <= r_buf_ptr + 7'd1;         // auto-increment
                    ADDR_BUFPTR: if (i_pstrb[0]) r_buf_ptr <= i_pwdata[6:0];
                    ADDR_IRQ: if (i_pstrb[0]) begin
                        if (i_pwdata[0]) r_irq_pending <= 1'b0;         // W1C
                        r_irq_enable <= i_pwdata[1];
                    end
                    default: ;
                endcase
            end

            // Auto-increment the buffer pointer on DATA reads as well.
            if (w_rd && i_paddr == ADDR_DATA)
                r_buf_ptr <= r_buf_ptr + 7'd1;

            // Starting a transaction resets the buffer pointer so the block window is
            // addressed from word 0 for the following DATA accesses.
            if (r_start) r_buf_ptr <= 7'd0;

            // Latch a completion interrupt on the core's done pulse.
            if (w_done) r_irq_pending <= 1'b1;
        end
    end : REGS

    //-----------------------------------------------------------------------------------
    // SDIO core instance
    //-----------------------------------------------------------------------------------
    sd_sdio_core
    #(  //---------------------------------//--------------------------------------------
        // Parameters                      // Descriptions
        //---------------------------------//--------------------------------------------
        .BLOCK_BYTES   ( 512            ), // [  9] Block size in bytes (512 for SD)
        .BUF_WORDS     ( 128            ), // [  7] Buffer size in words (128 for 512-byte block)
        .AW            ( 7              )) // [  7] Buffer address width (log2(BUF_WORDS))
    u_core                                 //--------------------------------------------
    (   //---------------------------------//--------------------------------------------
        // Global Signals                  // Size & Descriptions
        //---------------------------------//--------------------------------------------
        .i_clk         ( i_pclk         ), // [  1] Peripheral clock
        .i_rst_n        ( i_presetn      ), // [  1] Active-low asynchronous reset
        .i_clk_div     ( r_clk_div      ), // [ 16] SD_CLK half-period-1 (SD_CLK = pclk/(2*(div+1)))
        .i_bus_width4  ( r_bus_width4   ), // [  1] 1=4-bit DAT bus, 0=1-bit DAT bus
        .i_clk_en      ( r_clk_en       ), // [  1] 1=enable SD_CLK, 0=hold SD_CLK low
        .i_start       ( r_start        ), // [  1] 1-cycle start pulse to initiate a transaction
        .i_cmd_index   ( r_cmd_index    ), // [  6] Command index (0..63)
        .i_cmd_arg     ( r_arg          ), // [ 32] Command argument
        .i_resp_type   ( r_resp_type    ), // [  2] Response type (0 none,1 R48,2 R136,3 R48+busy)
        .i_data_present( r_data_present ), // [  1] 1=command has data transfer, 0=no data transfer
        .i_data_write  ( r_data_write   ), // [  1] 1=write to card, 0=read from card
        .i_buf_we      ( w_buf_we       ), // [  1] 1=write to buffer (from APB), 0=read from buffer (to APB)
        .i_buf_addr    ( r_buf_ptr      ), // [  7] Buffer word pointer (0..127)
        .i_buf_wdata   ( i_pwdata       ), // [ 32] Buffer write data (from APB)
        .o_buf_rdata   ( w_buf_rdata    ), // [ 32] Buffer read data (to APB)
        .o_busy        ( w_busy         ), // [  1] Core is busy (command in progress)
        .o_done        ( w_done         ), // [  1] Core has completed the transaction
        .o_resp        ( w_resp         ), // [128] Response bits (R1/R3/R7=32, R2=136)
        .o_cmd_crc_err ( w_cmd_crc_err  ), // [  1] Command CRC error
        .o_cmd_timeout ( w_cmd_timeout  ), // [  1] Command timeout error
        .o_dat_crc_err ( w_dat_crc_err  ), // [  1] Data CRC error
        .o_dat0_busy   ( w_dat0_busy    ), // [  1] DAT0 is busy (card is busy)
        .o_sd_clk      ( o_sd_clk       ), // [  1] SD clock
        .o_cmd_out     ( w_cmd_out      ), // [  1] Command output (to SD card)
        .o_cmd_oe      ( w_cmd_oe       ), // [  1] Command output enable (1=drive cmd_out, 0=tri-state)
        .i_cmd_in      ( w_cmd_in       ), // [  1] Command input (from SD card)
        .o_dat_out     ( w_dat_out      ), // [  4] Data output (to SD card)
        .o_dat_oe      ( w_dat_oe       ), // [  4] Data output enable (1=drive dat_out, 0=tri-state)
        .i_dat_in      ( w_dat_in       ));// [  4] Data input (from SD card)

endmodule : apb_sdcard
`default_nettype wire
