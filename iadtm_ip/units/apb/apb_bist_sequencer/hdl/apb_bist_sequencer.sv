//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_bist_sequencer.sv
//  Module:      apb_bist_sequencer
//  Description:
//      Free-running APB bus master that exercises a fixed built-in self-test (BIST)
//      program against an apb_uart x2 + apb_i2c peripheral cluster, without needing
//      a CPU core on the board. Written for boards (e.g. ML505) whose "board shell"
//      gate is a diagnostic-only demo rather than a CPU-driven memory map.
//
//      Test program (runs once after reset, then latches results):
//        1. UART0 loopback: write TEST_BYTE to TXDATA, poll STATUS.rx_valid, read
//           RXDATA back, compare. Requires an external TXD->RXD loopback jumper on
//           the UART0 pins (or a terminal that echoes).
//        2. UART1 loopback: same, on the second APB UART slot.
//        3. I2C EEPROM: write TEST_BYTE to EEPROM_MEM_ADDR on an apb_i2c bus, wait
//           the EEPROM's internal write time, then read it back and compare.
//
//      Peripheral map (paddr[8:6] = slot index, paddr[5:0] = register offset,
//      matching the apb_peripherals convention used elsewhere in this repo):
//        slot UART0_SLOT -> apb_uart  (TXDATA=0x00, STATUS=0x0C, RXDATA=0x10)
//        slot UART1_SLOT -> apb_uart  (same register map)
//        slot I2C_SLOT   -> apb_i2c   (DEV_ADDR=0x00, WDATA=0x04, RDATA=0x08,
//                                      CTRL=0x0C, STATUS=0x10, LEN=0x18)
//
//  Date:        2026-09-19
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_bist_sequencer
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A               = 9,       // APB address width (3-bit slot + 6-bit register)
    parameter integer D               = 32,      // APB data width
    parameter [2:0]   UART0_SLOT      = 3'd0,    // Slot index of the first apb_uart
    parameter [2:0]   UART1_SLOT      = 3'd1,    // Slot index of the second apb_uart
    parameter [2:0]   I2C_SLOT        = 3'd2,    // Slot index of the apb_i2c (EEPROM bus)
    parameter [7:0]   TEST_BYTE       = 8'hA5,   // Pattern written/read back by every test
    parameter [6:0]   EEPROM_DEV_ADDR = 7'h50,   // 7-bit I2C device address of the EEPROM
    parameter [7:0]   EEPROM_MEM_ADDR = 8'h00,   // EEPROM byte address exercised by the test
    parameter integer POLL_TIMEOUT    = 32'd200_000, // Clocks to wait for a poll condition before failing
    parameter integer EEPROM_WRITE_WAIT = 32'd500_000 // Clocks to wait for the EEPROM's internal write cycle
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire         i_clk,                  // APB clock
    input  wire         i_rst_n,                 // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // APB master port                          // Descriptions
    //------------------------------------------//---------------------------------------
    output reg           o_psel,                // APB select
    output reg           o_penable,             // APB enable
    output reg           o_pwrite,              // APB write (1) / read (0)
    output reg  [A-1:0]  o_paddr,                // APB address
    output reg  [D-1:0]  o_pwdata,               // APB write data
    input  wire [D-1:0]  i_prdata,               // APB read data
    input  wire          i_pready,               // APB ready
    input  wire          i_pslverr,              // APB slave error (observed, not fatal)
    //------------------------------------------//---------------------------------------
    // Results (sticky until reset)             // Descriptions
    //------------------------------------------//---------------------------------------
    output reg           o_done,                // 1 once the whole program has finished
    output reg           o_uart0_pass,           // UART0 loopback matched TEST_BYTE
    output reg           o_uart0_fail,           // UART0 loopback timed out or mismatched
    output reg           o_uart1_pass,           // UART1 loopback matched TEST_BYTE
    output reg           o_uart1_fail,           // UART1 loopback timed out or mismatched
    output reg           o_i2c_pass,             // EEPROM write+read-back matched TEST_BYTE
    output reg           o_i2c_fail              // EEPROM transaction timed out, NACKed, or mismatched
);

    //-----------------------------------------------------------------------------------
    // Local parameters - APB register offsets
    //-----------------------------------------------------------------------------------
    localparam [5:0] UART_TXDATA = 6'h00;
    localparam [5:0] UART_STATUS = 6'h0C;
    localparam [5:0] UART_RXDATA = 6'h10;
    localparam [5:0] I2C_DEV_ADDR = 6'h00;
    localparam [5:0] I2C_WDATA    = 6'h04;
    localparam [5:0] I2C_RDATA    = 6'h08;
    localparam [5:0] I2C_CTRL     = 6'h0C;
    localparam [5:0] I2C_STATUS   = 6'h10;
    localparam [5:0] I2C_LEN      = 6'h18;

    function [A-1:0] slot_addr(input [2:0] slot, input [5:0] reg_off);
        slot_addr = {{(A-9){1'b0}}, slot, reg_off};
    endfunction

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        S_RESET_HOLD,
        // UART0
        S_U0_TX,        S_U0_POLL,      S_U0_READ,      S_U0_EVAL,
        // UART1
        S_U1_TX,        S_U1_POLL,      S_U1_READ,      S_U1_EVAL,
        // I2C write phase
        S_I2C_W_DEVADDR, S_I2C_W_CTRL_RST, S_I2C_W_LEN, S_I2C_W_PUSH_ADDR,
        S_I2C_W_PUSH_DATA, S_I2C_W_START, S_I2C_W_POLL, S_I2C_W_EVAL,
        S_I2C_WAIT,
        // I2C read-back phase
        S_I2C_R_DEVADDR, S_I2C_R_CTRL_RST, S_I2C_R_LEN, S_I2C_R_PUSH_ADDR,
        S_I2C_R_START, S_I2C_R_POLL, S_I2C_R_READ, S_I2C_R_EVAL,
        S_DONE,
        // Generic one-shot APB transaction helper (returns to r_return_state)
        S_TXN_SETUP, S_TXN_ACCESS
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t      r_state;                        // Main program counter
    state_t      r_return_state;                 // Where S_TXN_ACCESS returns to on completion
    reg  [D-1:0] r_last_rdata;                    // Captured APB read data from the last transaction
    reg          r_last_pslverr;                  // Captured APB pslverr from the last transaction
    reg  [31:0]  r_timeout_cnt;                   // Generic poll/wait counter
    reg          r_i2c_write_ok;                  // Latched write-phase ack/bus-error result

    // r_last_pslverr and the upper bits of r_last_rdata are captured for future
    // use (e.g. flagging an unmapped-register access) but not yet consumed by
    // any pass/fail decision; sink them explicitly rather than leaving them
    // silently unused.
    wire w_unused = &{1'b0, r_last_pslverr, r_last_rdata[31:8]};

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state         <= S_RESET_HOLD;
            r_return_state  <= S_RESET_HOLD;
            o_psel          <= 1'b0;
            o_penable       <= 1'b0;
            o_pwrite        <= 1'b0;
            o_paddr         <= '0;
            o_pwdata        <= '0;
            r_last_rdata    <= '0;
            r_last_pslverr  <= 1'b0;
            r_timeout_cnt   <= 32'd0;
            r_i2c_write_ok  <= 1'b0;
            o_done          <= 1'b0;
            o_uart0_pass    <= 1'b0;
            o_uart0_fail    <= 1'b0;
            o_uart1_pass    <= 1'b0;
            o_uart1_fail    <= 1'b0;
            o_i2c_pass      <= 1'b0;
            o_i2c_fail      <= 1'b0;
        end
        else begin
            case (r_state)
                //-----------------------------------------------------------------------
                // Generic one-shot APB transaction helper. A caller pre-loads
                // o_paddr/o_pwdata/o_pwrite and r_return_state, then jumps to
                // S_TXN_SETUP. On completion, i_prdata/i_pslverr are captured and
                // control returns to r_return_state.
                //-----------------------------------------------------------------------
                S_TXN_SETUP: begin
                    o_psel    <= 1'b1;
                    o_penable <= 1'b0;
                    r_state   <= S_TXN_ACCESS;
                end
                // Access phase: PENABLE rises at the first edge here, and the transfer
                // completes at a later edge with PENABLE high and PREADY high. (PREADY
                // was sampled in the setup cycle before, so a slave holding PREADY high
                // outside the access phase ended every transfer without an access.)
                S_TXN_ACCESS: begin
                    o_penable <= 1'b1;
                    if (o_penable && i_pready) begin
                        r_last_rdata   <= i_prdata;
                        r_last_pslverr <= i_pslverr;
                        o_psel         <= 1'b0;
                        o_penable      <= 1'b0;
                        r_state        <= r_return_state;
                    end
                end

                //-----------------------------------------------------------------------
                // UART0 loopback test
                //-----------------------------------------------------------------------
                S_RESET_HOLD: begin
                    r_state <= S_U0_TX;
                end
                S_U0_TX: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(UART0_SLOT, UART_TXDATA);
                    o_pwdata       <= {{(D-8){1'b0}}, TEST_BYTE};
                    r_return_state <= S_U0_POLL;
                    r_timeout_cnt  <= 32'd0;
                    r_state        <= S_TXN_SETUP;
                end
                S_U0_POLL: begin
                    o_pwrite       <= 1'b0;
                    o_paddr        <= slot_addr(UART0_SLOT, UART_STATUS);
                    r_return_state <= S_U0_READ;
                    r_state        <= S_TXN_SETUP;
                end
                S_U0_READ: begin
                    if (r_last_rdata[0]) begin       // rx_valid
                        o_pwrite       <= 1'b0;
                        o_paddr        <= slot_addr(UART0_SLOT, UART_RXDATA);
                        r_return_state <= S_U0_EVAL;
                        r_state        <= S_TXN_SETUP;
                    end
                    else if (r_timeout_cnt >= POLL_TIMEOUT) begin
                        o_uart0_fail <= 1'b1;
                        r_state      <= S_U1_TX;
                    end
                    else begin
                        r_timeout_cnt <= r_timeout_cnt + 32'd1;
                        r_state       <= S_U0_POLL;
                    end
                end
                S_U0_EVAL: begin
                    if (r_last_rdata[7:0] == TEST_BYTE)
                        o_uart0_pass <= 1'b1;
                    else
                        o_uart0_fail <= 1'b1;
                    r_state <= S_U1_TX;
                end

                //-----------------------------------------------------------------------
                // UART1 loopback test (identical shape to UART0)
                //-----------------------------------------------------------------------
                S_U1_TX: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(UART1_SLOT, UART_TXDATA);
                    o_pwdata       <= {{(D-8){1'b0}}, TEST_BYTE};
                    r_return_state <= S_U1_POLL;
                    r_timeout_cnt  <= 32'd0;
                    r_state        <= S_TXN_SETUP;
                end
                S_U1_POLL: begin
                    o_pwrite       <= 1'b0;
                    o_paddr        <= slot_addr(UART1_SLOT, UART_STATUS);
                    r_return_state <= S_U1_READ;
                    r_state        <= S_TXN_SETUP;
                end
                S_U1_READ: begin
                    if (r_last_rdata[0]) begin
                        o_pwrite       <= 1'b0;
                        o_paddr        <= slot_addr(UART1_SLOT, UART_RXDATA);
                        r_return_state <= S_U1_EVAL;
                        r_state        <= S_TXN_SETUP;
                    end
                    else if (r_timeout_cnt >= POLL_TIMEOUT) begin
                        o_uart1_fail <= 1'b1;
                        r_state      <= S_I2C_W_DEVADDR;
                    end
                    else begin
                        r_timeout_cnt <= r_timeout_cnt + 32'd1;
                        r_state       <= S_U1_POLL;
                    end
                end
                S_U1_EVAL: begin
                    if (r_last_rdata[7:0] == TEST_BYTE)
                        o_uart1_pass <= 1'b1;
                    else
                        o_uart1_fail <= 1'b1;
                    r_state <= S_I2C_W_DEVADDR;
                end

                //-----------------------------------------------------------------------
                // I2C EEPROM write phase: {EEPROM_MEM_ADDR, TEST_BYTE} -> device
                //-----------------------------------------------------------------------
                S_I2C_W_DEVADDR: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_DEV_ADDR);
                    o_pwdata       <= {{(D-7){1'b0}}, EEPROM_DEV_ADDR};
                    r_return_state <= S_I2C_W_CTRL_RST;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_CTRL_RST: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_CTRL);
                    o_pwdata       <= {{(D-3){1'b0}}, 3'b010};  // bit1 = FIFO/pointer reset
                    r_return_state <= S_I2C_W_LEN;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_LEN: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_LEN);
                    o_pwdata       <= {{(D-16){1'b0}}, 8'h00, 8'h02}; // rx_len=0, tx_len=2
                    r_return_state <= S_I2C_W_PUSH_ADDR;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_PUSH_ADDR: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_WDATA);
                    o_pwdata       <= {{(D-8){1'b0}}, EEPROM_MEM_ADDR};
                    r_return_state <= S_I2C_W_PUSH_DATA;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_PUSH_DATA: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_WDATA);
                    o_pwdata       <= {{(D-8){1'b0}}, TEST_BYTE};
                    r_return_state <= S_I2C_W_START;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_START: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_CTRL);
                    o_pwdata       <= {{(D-1){1'b0}}, 1'b1};    // bit0 = start
                    r_return_state <= S_I2C_W_POLL;
                    r_timeout_cnt  <= 32'd0;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_POLL: begin
                    o_pwrite       <= 1'b0;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_STATUS);
                    r_return_state <= S_I2C_W_EVAL;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_W_EVAL: begin
                    if (r_last_rdata[0]) begin                  // still busy
                        if (r_timeout_cnt >= POLL_TIMEOUT) begin
                            o_i2c_fail <= 1'b1;
                            r_state    <= S_DONE;
                        end
                        else begin
                            r_timeout_cnt <= r_timeout_cnt + 32'd1;
                            r_state       <= S_I2C_W_POLL;
                        end
                    end
                    else begin                                  // done: check ack/bus-err
                        r_i2c_write_ok <= ~r_last_rdata[3] & ~r_last_rdata[1]; // !bus_err & !addr_nack
                        r_timeout_cnt  <= 32'd0;
                        r_state        <= S_I2C_WAIT;
                    end
                end
                S_I2C_WAIT: begin
                    if (r_timeout_cnt >= EEPROM_WRITE_WAIT)
                        r_state <= S_I2C_R_DEVADDR;
                    else
                        r_timeout_cnt <= r_timeout_cnt + 32'd1;
                end

                //-----------------------------------------------------------------------
                // I2C EEPROM read-back phase: write EEPROM_MEM_ADDR, repeated-start read
                //-----------------------------------------------------------------------
                S_I2C_R_DEVADDR: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_DEV_ADDR);
                    o_pwdata       <= {{(D-7){1'b0}}, EEPROM_DEV_ADDR};
                    r_return_state <= S_I2C_R_CTRL_RST;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_R_CTRL_RST: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_CTRL);
                    o_pwdata       <= {{(D-3){1'b0}}, 3'b010};
                    r_return_state <= S_I2C_R_LEN;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_R_LEN: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_LEN);
                    o_pwdata       <= {{(D-16){1'b0}}, 8'h01, 8'h01}; // rx_len=1, tx_len=1
                    r_return_state <= S_I2C_R_PUSH_ADDR;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_R_PUSH_ADDR: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_WDATA);
                    o_pwdata       <= {{(D-8){1'b0}}, EEPROM_MEM_ADDR};
                    r_return_state <= S_I2C_R_START;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_R_START: begin
                    o_pwrite       <= 1'b1;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_CTRL);
                    o_pwdata       <= {{(D-1){1'b0}}, 1'b1};
                    r_return_state <= S_I2C_R_POLL;
                    r_timeout_cnt  <= 32'd0;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_R_POLL: begin
                    o_pwrite       <= 1'b0;
                    o_paddr        <= slot_addr(I2C_SLOT, I2C_STATUS);
                    r_return_state <= S_I2C_R_READ;
                    r_state        <= S_TXN_SETUP;
                end
                S_I2C_R_READ: begin
                    if (r_last_rdata[0]) begin                  // still busy
                        if (r_timeout_cnt >= POLL_TIMEOUT) begin
                            o_i2c_fail <= 1'b1;
                            r_state    <= S_DONE;
                        end
                        else begin
                            r_timeout_cnt <= r_timeout_cnt + 32'd1;
                            r_state       <= S_I2C_R_POLL;
                        end
                    end
                    else if (r_last_rdata[3] | r_last_rdata[1]) begin // bus_err | addr_nack
                        o_i2c_fail <= 1'b1;
                        r_state    <= S_DONE;
                    end
                    else begin
                        o_pwrite       <= 1'b0;
                        o_paddr        <= slot_addr(I2C_SLOT, I2C_RDATA);
                        r_return_state <= S_I2C_R_EVAL;
                        r_state        <= S_TXN_SETUP;
                    end
                end
                S_I2C_R_EVAL: begin
                    if (r_i2c_write_ok && (r_last_rdata[7:0] == TEST_BYTE))
                        o_i2c_pass <= 1'b1;
                    else
                        o_i2c_fail <= 1'b1;
                    r_state <= S_DONE;
                end

                S_DONE: begin
                    o_done <= 1'b1;
                end

                default: begin
                    r_state <= S_DONE;
                end
            endcase
        end
    end

endmodule : apb_bist_sequencer
`default_nettype wire
