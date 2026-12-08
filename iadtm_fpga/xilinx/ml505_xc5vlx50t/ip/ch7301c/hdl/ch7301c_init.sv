//---------------------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        ch7301c_init.sv
// Module:      ch7301c_init
// Description: One-shot I2C register-write sequencer that brings a Chrontel
//              CH7301C DVI transmitter chip out of its cold-start power-down
//              state into 12-bit DDR RGB mode. The chip has no usable output
//              on cold start until this sequence runs (it is not optional).
//
//              Register sequence and the 7-bit I2C slave address (0x76) are
//              the same 5 writes Xilinx's own EDK reference core for this
//              exact chip family (xps_tft_v2_01_a, specifically its
//              iic_init.v submodule - "This module consists of logic to
//              configure the Chrontel CH-7301 DVI transmitter chip through
//              I2C interface") issues, transcribed from that source's
//              parameters rather than a third-party register-map guess:
//                0x49 <= 0xC0   (power/output enable)
//                0x21 <= 0x09
//                0x33 <= 0x08
//                0x34 <= 0x16
//                0x36 <= 0x60
//              (0x33/0x34/0x36 use that file's "...b" data constants, the
//              ones its actual state machine issues - it also defines
//              unused "...a" alternates for a different, unselected mode).
//              This module is an original reimplementation of that same
//              register sequence and I2C protocol (facts, not the vendor's
//              copyrighted source) built on this repo's own i2c_master
//              (iadtm_ip/units/peripheral/i2c), the same core already used
//              for the EEPROM bus elsewhere on this board, rather than a
//              bespoke bit-banged state machine.
//---------------------------------------------------------------------------------------
`default_nettype none
module ch7301c_init
(   //--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_clk,                // System clock
    input  wire       i_rst_n,              // Active-low asynchronous reset
    //--------------------------------------//-------------------------------------------
    // Control                              // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       i_start,              // 1-cycle pulse: run the init sequence
    output wire        o_done,              // 1 = sequence complete (idle after running)
    output wire        o_bus_err,           // I2C bus error occurred during init
    //--------------------------------------//-------------------------------------------
    // I2C Bus (open-drain, tri-state at the board top level)             // Descriptions
    //--------------------------------------//-------------------------------------------
    output wire       o_scl_oen,            // SCL drive (0 = pull low, 1 = release)
    input  wire       i_scl_in,             // SCL bus value
    output wire       o_sda_oen,            // SDA drive (0 = pull low, 1 = release)
    input  wire       i_sda_in              // SDA bus value
);

    //-----------------------------------------------------------------------------------
    // Local parameters
    //-----------------------------------------------------------------------------------
    localparam [6:0] SLAVE_ADDR = 7'h76; // CH7301C fixed I2C slave address
    localparam int   NUM_REGS   = 5;

    // Register address / data pairs, indexed 0..4 - see module header for source.
    function automatic [7:0] reg_addr_lut;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: reg_addr_lut = 8'h49;
                3'd1: reg_addr_lut = 8'h21;
                3'd2: reg_addr_lut = 8'h33;
                3'd3: reg_addr_lut = 8'h34;
                default: reg_addr_lut = 8'h36;
            endcase
        end
    endfunction

    function automatic [7:0] reg_data_lut;
        input [2:0] idx;
        begin
            case (idx)
                3'd0: reg_data_lut = 8'hC0;
                3'd1: reg_data_lut = 8'h09;
                3'd2: reg_data_lut = 8'h08;
                3'd3: reg_data_lut = 8'h16;
                default: reg_data_lut = 8'h60;
            endcase
        end
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    localparam [1:0] S_IDLE      = 2'd0;
    localparam [1:0] S_ISSUE     = 2'd1;
    localparam [1:0] S_WAIT_DONE = 2'd2;
    localparam [1:0] S_NEXT      = 2'd3;

    reg  [1:0] r_state;
    reg  [2:0] r_reg_idx;      // 0..4, which of the 5 register writes
    reg        r_i2c_start;
    reg        o_done_r;
    reg        o_bus_err_r;

    wire       w_i2c_done;
    wire       w_i2c_bus_err;
    wire [7:0] w_tx_data;
    wire       w_tx_pop;

    // The two bytes of the current register write, selected by which pop
    // the master is on (0 = register address, 1 = register data). tx_len=2
    // per transaction, so at most one pop of each occurs.
    reg        r_byte_sel;

    assign o_done    = o_done_r;
    assign o_bus_err = o_bus_err_r;
    assign w_tx_data = r_byte_sel ? reg_data_lut(r_reg_idx) : reg_addr_lut(r_reg_idx);

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_byte_sel <= 1'b0;
        end
        else if (w_tx_pop) begin
            r_byte_sel <= 1'b1; // after the first pop (address), next pop is data
        end
        else if (r_state == S_ISSUE) begin
            r_byte_sel <= 1'b0; // reset for the upcoming transaction
        end
    end

    always @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            r_state     <= S_IDLE;
            r_reg_idx   <= 3'd0;
            r_i2c_start <= 1'b0;
            o_done_r    <= 1'b0;
            o_bus_err_r <= 1'b0;
        end
        else begin
            r_i2c_start <= 1'b0;

            case (r_state)
                S_IDLE: begin
                    o_done_r <= 1'b0;
                    if (i_start) begin
                        r_reg_idx   <= 3'd0;
                        o_bus_err_r <= 1'b0;
                        r_state     <= S_ISSUE;
                    end
                end

                S_ISSUE: begin
                    r_i2c_start <= 1'b1;
                    r_state     <= S_WAIT_DONE;
                end

                S_WAIT_DONE: begin
                    // w_i2c_done is combinational "idle" from i2c_master, so it
                    // reads 1 for one cycle right after r_i2c_start before the
                    // FSM there actually leaves S_IDLE; wait for it to drop then
                    // rise again to be sure a full transaction actually ran.
                    if (!w_i2c_done) begin
                        r_state <= S_NEXT;
                    end
                    if (w_i2c_bus_err) begin
                        o_bus_err_r <= 1'b1;
                    end
                end

                S_NEXT: begin
                    if (w_i2c_done) begin
                        if (r_reg_idx == NUM_REGS - 1) begin
                            o_done_r <= 1'b1;
                            r_state  <= S_IDLE;
                        end
                        else begin
                            r_reg_idx <= r_reg_idx + 3'd1;
                            r_state   <= S_ISSUE;
                        end
                    end
                    if (w_i2c_bus_err) begin
                        o_bus_err_r <= 1'b1;
                    end
                end

                default: r_state <= S_IDLE;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    i2c_master
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .SCL_DIV             ( 250              )) // 100 MHz / (2*250) = 200 kHz (< CH7301C's 400 kHz max)
    u_i2c_master                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Clocks and resets                       // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_clk               ( i_clk            ), // [ 1] System clock
        .i_rst_n             ( i_rst_n          ), // [ 1] Active-low asynchronous reset
        //-----------------------------------------//------------------------------------
        // Controller Interface                    // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .i_i2c_start         ( r_i2c_start      ), // [ 1] Begin a transaction
        .i_i2c_recover       ( 1'b0             ), // [ 1] Bus recovery (unused)
        .o_i2c_done          ( w_i2c_done       ), // [ 1] Idle / ready
        .o_i2c_bus_err       ( w_i2c_bus_err    ), // [ 1] Bus-error flag
        .o_i2c_arb_lost      (                  ), // [ 1] Arbitration-lost (unused, sole master)
        .o_i2c_addr_ack      (                  ), // [ 1] Address-phase ACK (unused)
        .o_i2c_data_ack      (                  ), // [ 1] Data-phase ACK (unused)
        .i_i2c_addr10        ( 1'b0             ), // [ 1] 7-bit addressing
        .i_i2c_dev_addr      ( {3'b000, SLAVE_ADDR} ), // [10] CH7301C slave address
        .i_i2c_tx_len        ( 8'd2             ), // [ 8] 2 bytes: reg addr + reg data
        .i_i2c_rx_len        ( 8'd0             ), // [ 8] Write-only
        //-----------------------------------------//------------------------------------
        // TX FIFO pop                              // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_tx_pop            ( w_tx_pop         ), // [ 1] Advance TX "FIFO"
        .i_tx_data           ( w_tx_data        ), // [ 8] Current byte (addr then data)
        //-----------------------------------------//------------------------------------
        // RX FIFO push                             // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_rx_push           (                  ), // [ 1] Unused (write-only)
        .o_rx_data           (                  ), // [ 8] Unused
        //-----------------------------------------//------------------------------------
        // I2C Bus                                  // Size & Descriptions
        //-----------------------------------------//------------------------------------
        .o_scl_oen           ( o_scl_oen        ), // [ 1] SCL drive
        .i_scl_in            ( i_scl_in         ), // [ 1] SCL bus value
        .o_sda_oen           ( o_sda_oen        ), // [ 1] SDA drive
        .i_sda_in            ( i_sda_in         ));// [ 1] SDA bus value

endmodule : ch7301c_init
`default_nettype wire
