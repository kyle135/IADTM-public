//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_apb_lcd.sv
//  Module:      ml505_apb_lcd
//  Description:
//      APB write port for the ML505's 16 x 2 character LCD (DisplayTech S162D with a
//      Sitronix ST7066U, HD44780-compatible) on its 4-bit bus (DB7-DB4, RS, E; RW is
//      held low, so the module never reads the busy flag and times every transfer
//      itself). The board's XC95144XL CPLD level-shifts these pins.
//
//      Registers:
//        0x00 DATA   W  [7:0] byte; [8] RS (1 = character, 0 = command);
//                       [9] NIBBLE: send only [7:4] (the 8-bit-mode reset steps of
//                       the 4-bit initialization). Ignored while STATUS.busy is set.
//        0x04 STATUS R  [0] busy
//      Timing at CLK_FREQ: RS and data settle 200 ns before E rises, E is high
//      500 ns and low 500 ns per nibble; after the last nibble the module stays busy
//      50 us, or 2 ms for Clear Display and Return Home (commands 0x01-0x03). The
//      power-on delay (40 ms after VCC) and the initialization sequence are the
//      firmware's.
//
//  Date:        2026-11-25
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_apb_lcd
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer CLK_FREQ = 100_000_000,   // i_pclk frequency (Hz)
    parameter integer O        = 8,             // APB slave-select width
    parameter integer I        = 0              // This slave's index in i_pselx
)  (//------------------------------------------//---------------------------------------
    // APB                                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_pclk,              // APB clock
    input  wire            i_presetn,           // Active-low reset
    input  wire [5:0]      i_paddr,             // Register offset
    input  wire [O-1:0]    i_pselx,             // One-hot slave select
    input  wire            i_penable,           // Access phase
    input  wire            i_pwrite,            // 1 = write
    input  wire [31:0]     i_pwdata,            // Write data
    output wire            o_pready,            // Always ready
    output wire [31:0]     o_prdata,            // Read data
    output wire            o_pslverr,           // Never an error
    //------------------------------------------//---------------------------------------
    // LCD pins                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output reg  [3:0]      o_lcd_db,            // DB7-DB4
    output reg             o_lcd_rs,            // Register select
    output wire            o_lcd_rw,            // Read/write (always write)
    output reg             o_lcd_e              // Enable strobe
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [23:0] T_SETUP = CLK_FREQ / 5_000_000;   // 200 ns
    localparam [23:0] T_E     = CLK_FREQ / 2_000_000;   // 500 ns
    localparam [23:0] T_EXEC  = CLK_FREQ / 20_000;      // 50 us
    localparam [23:0] T_HOME  = CLK_FREQ / 500;         // 2 ms

    localparam [2:0] S_IDLE  = 3'd0,
                     S_SETUP = 3'd1,
                     S_E_HI  = 3'd2,
                     S_E_LO  = 3'd3,
                     S_EXEC  = 3'd4;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    reg  [2:0]  r_state;                        // Transfer state
    reg  [23:0] r_count;                        // Clocks left in this state
    reg  [7:0]  r_byte;                         // Byte being sent
    reg         r_low_next;                     // The low nibble is still to go
    reg         r_long;                         // Clear/home: 2 ms execution
    wire        w_busy = (r_state != S_IDLE);
    wire        w_write = i_pselx[I] & i_penable & i_pwrite & (i_paddr[5:2] == 4'd0);

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_pready  = 1'b1;
    assign o_pslverr = 1'b0;
    assign o_prdata  = (i_paddr[5:2] == 4'd1) ? {31'd0, w_busy} : 32'd0;
    assign o_lcd_rw  = 1'b0;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_pclk or negedge i_presetn) begin
        if (!i_presetn) begin
            r_state    <= S_IDLE;
            r_count    <= 24'd0;
            r_byte     <= 8'd0;
            r_low_next <= 1'b0;
            r_long     <= 1'b0;
            o_lcd_db   <= 4'd0;
            o_lcd_rs   <= 1'b0;
            o_lcd_e    <= 1'b0;
        end
        else begin
            case (r_state)
                S_IDLE: begin
                    if (w_write) begin
                        r_byte     <= i_pwdata[7:0];
                        r_low_next <= ~i_pwdata[9];
                        r_long     <= ~i_pwdata[8] & (i_pwdata[7:2] == 6'd0) & (i_pwdata[1:0] != 2'd0);
                        o_lcd_rs   <= i_pwdata[8];
                        o_lcd_db   <= i_pwdata[7:4];
                        r_count    <= T_SETUP;
                        r_state    <= S_SETUP;
                    end
                end
                S_SETUP: begin
                    if (r_count == 24'd0) begin
                        o_lcd_e <= 1'b1;
                        r_count <= T_E;
                        r_state <= S_E_HI;
                    end
                    else
                        r_count <= r_count - 24'd1;
                end
                S_E_HI: begin
                    if (r_count == 24'd0) begin
                        o_lcd_e <= 1'b0;
                        r_count <= T_E;
                        r_state <= S_E_LO;
                    end
                    else
                        r_count <= r_count - 24'd1;
                end
                S_E_LO: begin
                    if (r_count == 24'd0) begin
                        if (r_low_next) begin
                            r_low_next <= 1'b0;
                            o_lcd_db   <= r_byte[3:0];
                            r_count    <= T_SETUP;
                            r_state    <= S_SETUP;
                        end
                        else begin
                            r_count <= r_long ? T_HOME : T_EXEC;
                            r_state <= S_EXEC;
                        end
                    end
                    else
                        r_count <= r_count - 24'd1;
                end
                S_EXEC: begin
                    if (r_count == 24'd0)
                        r_state <= S_IDLE;
                    else
                        r_count <= r_count - 24'd1;
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end

endmodule : ml505_apb_lcd
`default_nettype wire
