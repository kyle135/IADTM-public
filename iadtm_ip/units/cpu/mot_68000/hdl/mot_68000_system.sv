//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mot_68000_system.sv
//  Module:      mot_68000_system
//  Description:
//      Gate 12 system bring-up wrapper: the mot_68000 core in a 68000-style single-board
//      memory map with the glue a real board needs -- chip selects, /DTACK generation
//      with wait states, a bus-error watchdog, autovectored interrupt acknowledge, and a
//      small I/O block. It is the entry point for a board-level ladder: the board only
//      has to supply the pads, a clock and the reset.
//
//        $000000-$00FFFF  ROM   64 KB, reset vectors at $000000; a write answers /BERR
//        $100000-$10FFFF  RAM   64 KB, byte-lane writes (/UDS, /LDS)
//        $F00000-$F000FF  I/O   word registers, below
//        anything else          unmapped: no /DTACK, so the watchdog answers /BERR
//        FC=111           interrupt acknowledge: answered with /VPA (autovector)
//
//      I/O registers (byte offsets from $F00000; a byte access picks its lane):
//        $00 W  console data: the low byte is sent, o_console_valid pulses once
//        $02 R  console status: bit 0 = transmitter ready (always 1)
//        $04 RW GPIO output, drives o_gpio_out
//        $06 R  GPIO input, i_gpio_in
//        $10 RW timer reload, in CPU clocks (a count of N interrupts every N+1 clocks)
//        $12 RW timer control: bit 0 = run, bit 1 = interrupt enable; reads bit 7 = pending
//        $14 W  timer acknowledge: any write clears the pending flag
//        $16 R  timer expirations so far (wraps at 16 bits)
//        $FE W  result: the word is held in o_result and o_result_valid sets
//
//      Interrupts: the timer raises level 5 while pending and enabled; i_irq_n is a level-2
//      request. Both are autovectored (vectors 29 and 26). /IPL carries the higher level.
//      /RESET into the core is i_rst_n; the RESET instruction's output is not used here.
//      The memories read through a register (block-RAM style), so every device answers in
//      at least two bus states, which is the zero-wait /DTACK timing.
//
//  Date:        2026-10-09
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_system
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer ROM_WAITS    = 2,         // CPU clocks of wait states on a ROM read
    parameter integer RAM_WAITS    = 0,         // ...on a RAM cycle
    parameter integer IO_WAITS     = 1,         // ...on an I/O cycle
    parameter integer BERR_CLOCKS  = 32,        // CPU clocks without /DTACK before /BERR
    parameter         ROM_FILE     = ""        // $readmemh image of 16-bit words ("" = none)
)  (//------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // 2x CPU clock (one period per bus state)
    input  wire          i_rst_n,               // Active-low reset
    //------------------------------------------//---------------------------------------
    // Board pins                               // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_irq_n,               // Level-2 interrupt request (active low)
    input  wire [15:0]   i_gpio_in,             // GPIO input pins
    output logic [15:0]  o_gpio_out,            // GPIO output pins
    output logic         o_console_valid,       // One-cycle pulse: a console byte was sent
    output logic [ 7:0]  o_console_byte,        // The byte sent
    output logic         o_result_valid,        // The program wrote the result register
    output logic [15:0]  o_result,              // ...and this is the word it wrote
    output logic         o_halted,              // The core halted (double bus fault)
    //------------------------------------------//---------------------------------------
    // Bus monitor (for a logic analyser or a testbench)    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_mon_as_n,            // /AS
    output logic         o_mon_rd_wr_n,         // R/W
    output logic         o_mon_uds_n,           // /UDS
    output logic         o_mon_lds_n,           // /LDS
    output logic [23:1]  o_mon_adr,             // A23-A1
    output logic [ 2:0]  o_mon_fc,              // FC2-FC0
    output logic [15:0]  o_mon_dat,             // The resolved data bus
    output logic         o_mon_dtack_n,         // /DTACK as the core sees it
    output logic         o_mon_berr_n           // /BERR as the core sees it
);

    localparam logic [7:0] REG_CONSOLE = 8'h00;
    localparam logic [7:0] REG_CON_STS = 8'h02;
    localparam logic [7:0] REG_GPIO_O  = 8'h04;
    localparam logic [7:0] REG_GPIO_I  = 8'h06;
    localparam logic [7:0] REG_TIM_RLD = 8'h10;
    localparam logic [7:0] REG_TIM_CTL = 8'h12;
    localparam logic [7:0] REG_TIM_ACK = 8'h14;
    localparam logic [7:0] REG_TIM_CNT = 8'h16;
    localparam logic [7:0] REG_RESULT  = 8'hFE;

    localparam logic [8:0] ROM_DTACK = 9'd2 + 9'd2 * 9'(ROM_WAITS);   // Bus states from /AS
    localparam logic [8:0] RAM_DTACK = 9'd2 + 9'd2 * 9'(RAM_WAITS);
    localparam logic [8:0] IO_DTACK  = 9'd2 + 9'd2 * 9'(IO_WAITS);
    localparam logic [8:0] BERR_AT   = 9'd2 * 9'(BERR_CLOCKS);

    //-----------------------------------------------------------------------------------
    // Core and bus nets
    //-----------------------------------------------------------------------------------
    logic         w_as_n, w_rd_wr_n, w_uds_n, w_lds_n;
    logic [23:1]  w_adr;
    logic [ 2:0]  w_fc;
    logic         w_dtack_n, w_berr_n, w_vpa_n;
    logic [ 2:0]  w_ipl_n;
    tri   [15:0]  w_dat;
    tri1          w_halt_n;                     // /HALT needs a pull-up, as on the chip

    // Memories
    logic [15:0]  r_rom [0:32767];
    logic [15:0]  r_ram [0:32767];
    logic [15:0]  r_rom_rdat, r_ram_rdat;
    logic [15:0]  w_io_rdat;

    // Chip selects: a cycle is a data/program cycle unless FC=111 (interrupt acknowledge)
    logic         w_iack, w_cyc;
    logic         w_rom_rd, w_ram, w_io, w_none;
    logic         w_rd;
    logic [ 8:0]  r_as_cnt;                     // Bus states since /AS asserted
    logic [ 8:0]  w_dtack_at;                   // ...at which this device answers
    logic         w_dev;                        // A device answers this cycle
    logic         w_tas_gap;                    // Between TAS's read and write: /AS on, no strobe

    assign w_tas_gap = w_rd_wr_n && w_uds_n && w_lds_n;
    assign w_iack    = !w_as_n && (w_fc == 3'b111);
    assign w_cyc     = !w_as_n && !w_iack;
    assign w_rd      = w_rd_wr_n;
    assign w_rom_rd  = w_cyc && (w_adr[23:16] == 8'h00) && w_rd;
    assign w_ram     = w_cyc && (w_adr[23:16] == 8'h10);
    assign w_io      = w_cyc && (w_adr[23:16] == 8'hF0);
    assign w_none    = w_cyc && !w_rom_rd && !w_ram && !w_io;
    assign w_dev     = w_rom_rd || w_ram || w_io;
    assign w_dtack_at = w_rom_rd ? ROM_DTACK : w_ram ? RAM_DTACK : IO_DTACK;
    assign w_dtack_n = !(w_dev && (r_as_cnt >= w_dtack_at));
    assign w_berr_n  = !(w_none && (r_as_cnt >= BERR_AT));
    assign w_vpa_n   = !w_iack;                 // Every level is autovectored

    always_ff @(posedge i_clk or negedge i_rst_n) begin : AS_COUNT
        if (!i_rst_n)      r_as_cnt <= 9'd0;
        else if (w_as_n || w_tas_gap) r_as_cnt <= 9'd0;
        else if (r_as_cnt != 9'h1FF) r_as_cnt <= r_as_cnt + 9'd1;
    end : AS_COUNT

    //-----------------------------------------------------------------------------------
    // ROM and RAM (registered read, byte-lane write)
    //-----------------------------------------------------------------------------------
    initial if (ROM_FILE != "") $readmemh(ROM_FILE, r_rom);

    always_ff @(posedge i_clk) begin : ROM_READ
        r_rom_rdat <= r_rom[w_adr[15:1]];
    end : ROM_READ

    always_ff @(posedge i_clk) begin : RAM_ACCESS
        r_ram_rdat <= r_ram[w_adr[15:1]];
        if (w_ram && !w_rd_wr_n) begin
            if (!w_uds_n) r_ram[w_adr[15:1]][15:8] <= w_dat[15:8];
            if (!w_lds_n) r_ram[w_adr[15:1]][ 7:0] <= w_dat[ 7:0];
        end
    end : RAM_ACCESS

    //-----------------------------------------------------------------------------------
    // I/O block: registers are written when the cycle ends (/AS negates while the data
    // bus is still driven), from strobes latched during the cycle.
    //-----------------------------------------------------------------------------------
    logic         r_as_q;
    logic         r_wr_q, r_io_q;
    logic         r_uds_q, r_lds_q;
    logic [ 7:1]  r_reg_q;                      // Register offset, bits 7:1
    logic [15:0]  r_dat_q;                      // Write data as of the last bus state
    logic         w_io_wr;                      // The cycle that just ended wrote an I/O register
    logic [ 7:0]  w_reg_adr;

    logic [15:0]  r_tim_reload, r_tim_cnt, r_tim_total;
    logic         r_tim_run, r_tim_ie, r_tim_pend, r_tim_phase;
    logic         w_tim_expire;

    assign w_io_wr    = r_as_q && w_as_n && r_io_q && r_wr_q;
    assign w_reg_adr  = {r_reg_q, 1'b0};
    assign w_tim_expire = r_tim_run && r_tim_phase && (r_tim_cnt == 16'd0);

    always_ff @(posedge i_clk or negedge i_rst_n) begin : IO_LATCH
        if (!i_rst_n) begin
            r_as_q  <= 1'b0;
            r_wr_q  <= 1'b0;
            r_io_q  <= 1'b0;
            r_uds_q <= 1'b0;
            r_lds_q <= 1'b0;
            r_reg_q <= 7'd0;
            r_dat_q <= 16'd0;
        end else begin
            r_as_q <= !w_as_n;
            if (!w_as_n) begin
                r_wr_q  <= !w_rd_wr_n;
                r_io_q  <= w_io;
                r_reg_q <= w_adr[7:1];
                r_dat_q <= w_dat;
                if (!w_uds_n) r_uds_q <= 1'b1;
                if (!w_lds_n) r_lds_q <= 1'b1;
            end else begin
                r_uds_q <= 1'b0;
                r_lds_q <= 1'b0;
            end
        end
    end : IO_LATCH

    always_ff @(posedge i_clk or negedge i_rst_n) begin : IO_REGS
        if (!i_rst_n) begin
            o_gpio_out      <= 16'd0;
            o_console_valid <= 1'b0;
            o_console_byte  <= 8'd0;
            o_result_valid  <= 1'b0;
            o_result        <= 16'd0;
            r_tim_reload    <= 16'd0;
            r_tim_run       <= 1'b0;
            r_tim_ie        <= 1'b0;
            r_tim_pend      <= 1'b0;
            r_tim_total     <= 16'd0;
            r_tim_cnt       <= 16'd0;
            r_tim_phase     <= 1'b0;
        end else begin
            o_console_valid <= 1'b0;
            r_tim_phase     <= !r_tim_phase;     // The timer counts CPU clocks
            if (w_tim_expire) begin
                r_tim_cnt   <= r_tim_reload;
                r_tim_pend  <= 1'b1;
                r_tim_total <= r_tim_total + 16'd1;
            end else if (r_tim_run && r_tim_phase) begin
                r_tim_cnt   <= r_tim_cnt - 16'd1;
            end
            if (w_io_wr) begin
                case (w_reg_adr)
                    REG_CONSOLE: if (r_lds_q) begin
                        o_console_valid <= 1'b1;
                        o_console_byte  <= r_dat_q[7:0];
                    end
                    REG_GPIO_O: begin
                        if (r_uds_q) o_gpio_out[15:8] <= r_dat_q[15:8];
                        if (r_lds_q) o_gpio_out[ 7:0] <= r_dat_q[ 7:0];
                    end
                    REG_TIM_RLD: begin
                        if (r_uds_q) r_tim_reload[15:8] <= r_dat_q[15:8];
                        if (r_lds_q) r_tim_reload[ 7:0] <= r_dat_q[ 7:0];
                        r_tim_cnt <= {(r_uds_q ? r_dat_q[15:8] : r_tim_reload[15:8]),
                                      (r_lds_q ? r_dat_q[ 7:0] : r_tim_reload[ 7:0])};
                    end
                    REG_TIM_CTL: if (r_lds_q) begin
                        r_tim_run <= r_dat_q[0];
                        r_tim_ie  <= r_dat_q[1];
                    end
                    REG_TIM_ACK: r_tim_pend <= 1'b0;
                    REG_RESULT: begin
                        o_result_valid <= 1'b1;
                        o_result       <= r_dat_q;
                    end
                    default: ;
                endcase
            end
        end
    end : IO_REGS

    always_comb begin : IO_READ
        case ({w_adr[7:1], 1'b0})
            REG_CON_STS: w_io_rdat = 16'h0001;
            REG_GPIO_O:  w_io_rdat = o_gpio_out;
            REG_GPIO_I:  w_io_rdat = i_gpio_in;
            REG_TIM_RLD: w_io_rdat = r_tim_reload;
            REG_TIM_CTL: w_io_rdat = {8'd0, r_tim_pend, 5'd0, r_tim_ie, r_tim_run};
            REG_TIM_CNT: w_io_rdat = r_tim_total;
            default:     w_io_rdat = 16'h0000;
        endcase
    end : IO_READ

    //-----------------------------------------------------------------------------------
    // Data bus drive and interrupt priority
    //-----------------------------------------------------------------------------------
    assign w_dat = (w_rom_rd) ? r_rom_rdat
                 : (w_ram && w_rd) ? r_ram_rdat
                 : (w_io  && w_rd) ? w_io_rdat
                 : 16'hzzzz;

    // Level 5 (timer) over level 2 (external); /IPL is the complement of the level.
    assign w_ipl_n = (r_tim_pend && r_tim_ie) ? ~3'd5
                   : !i_irq_n                 ? ~3'd2
                                              : ~3'd0;

    // The RESET instruction's output, /BG, E, /VMA and the implementation pins aren't used here.
    /* verilator lint_off PINCONNECTEMPTY */
    mot_68000 u_cpu (
        .i_clk      ( i_clk      ),
        .i_rst_n    ( i_rst_n    ),
        .i_ce       ( 1'b1       ),
        .o_rst_n    (            ),
        .o_as_n     ( w_as_n     ),
        .o_rd_wr_n  ( w_rd_wr_n  ),
        .o_uds_n    ( w_uds_n    ),
        .o_lds_n    ( w_lds_n    ),
        .i_dtack_n  ( w_dtack_n  ),
        .o_adr      ( w_adr      ),
        .t_dat      ( w_dat      ),
        .o_fc       ( w_fc       ),
        .i_ipl_n    ( w_ipl_n    ),
        .i_berr_n   ( w_berr_n   ),
        .t_halt_n   ( w_halt_n   ),
        .i_br_n     ( 1'b1       ),
        .o_bg_n     (            ),
        .i_bgack_n  ( 1'b1       ),
        .o_e        (            ),
        .o_vma_n    (            ),
        .i_vpa_n    ( w_vpa_n    ),
        .o_clk      (            ),
        .o_bus_oe_n (            ),
        .o_adr_oe_n (            )
    );
    /* verilator lint_on PINCONNECTEMPTY */

    assign o_halted      = !w_halt_n;
    assign o_mon_as_n    = w_as_n;
    assign o_mon_rd_wr_n = w_rd_wr_n;
    assign o_mon_uds_n   = w_uds_n;
    assign o_mon_lds_n   = w_lds_n;
    assign o_mon_adr     = w_adr;
    assign o_mon_fc      = w_fc;
    assign o_mon_dat     = w_dat;
    assign o_mon_dtack_n = w_dtack_n;
    assign o_mon_berr_n  = w_berr_n;

endmodule : mot_68000_system
