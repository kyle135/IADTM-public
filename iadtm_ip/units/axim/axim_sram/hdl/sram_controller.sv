//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sram_controller.sv
//  Module:      sram_controller
//  Description:
//      Registered controller for an asynchronous external SRAM, with a strobe
//      interface on the fabric side. A one-clock go_i, accepted while idle, latches
//      addr_i, we_i, data_i and be_i and starts an access. Every SRAM control comes
//      straight from a flip-flop.
//
//      Read: chip_enable_o, output_enable_o and both byte enables assert for
//      1 + READ_WAIT clocks, plus one for every clock wait_i is sampled high, and the
//      word on data_io is sampled on the access's last clock edge.
//
//      Write: the address, chip enable and write data are held for WRITE_SETUP clocks,
//      then write_en_o and the byte enables selected by be_i assert for WRITE_PULSE
//      clocks (plus one for every clock wait_i is sampled high), then the address,
//      chip enable and data are held for WRITE_HOLD more clocks. A setup and a hold
//      clock keep the address steady for a full clock on each side of the write pulse,
//      as an SRAM with 0 ns address setup and hold needs when its pins can switch at
//      different times. Output enable stays off for the whole write.
//
//      done_o pulses for the clock after the access; for a read, data_o then holds the
//      word read, until the next read completes. go_i is accepted again in the clock
//      done_o is high and ignored during an access. With the defaults (no read wait,
//      no setup or hold, a one-clock pulse) an access is one clock and accesses can
//      follow every two clocks.
//
//      The SRAM controls are active high: invert them at the pads for an SRAM with
//      active-low CE#, OE#, WE#, LB# and UB#. The controller returns to idle (chip
//      enable low) for at least one clock between accesses.
//
//      This was the body of axim_sram, which is now an AXI4-Lite slave built on it.
//---------------------------------------------------------------------------------------
`default_nettype none

module sram_controller
#(  //----------------------------------------------//--------------------------------------
    // Parameters                                   // Descriptions
    //----------------------------------------------//--------------------------------------
    parameter ADDR_WIDTH = 26,                      // SRAM word address width
    parameter DATA_WIDTH = 16,                      // SRAM data width; the byte enables cover [7:0] and [15:8]
    parameter READ_WAIT   = 0,                      // Clocks added to every read (0 to 255)
    parameter WRITE_SETUP = 0,                      // Clocks of address, chip enable and data before the write pulse (0 to 255)
    parameter WRITE_PULSE = 1,                      // Clocks of write enable and byte enables (1 to 255)
    parameter WRITE_HOLD  = 0                       // Clocks of address, chip enable and data after the write pulse (0 to 255)
)  (//----------------------------------------------//--------------------------------------
    // Clock and Reset(s)                           // Descriptions
    //----------------------------------------------//--------------------------------------
    input  wire                  clk_i,             // Controller clock
    input  wire                  rst_n_i,           // Active-low asynchronous reset
    //----------------------------------------------//--------------------------------------
    // Fabric side                                  // Descriptions
    //----------------------------------------------//--------------------------------------
    input  wire [ADDR_WIDTH-1:0] addr_i,            // Word address
    input  wire                  we_i,              // 1 = write, 0 = read
    input  wire [DATA_WIDTH-1:0] data_i,            // Write data
    input  wire [           1:0] be_i,              // Write byte enables: [0] lower byte, [1] upper byte; a read enables both
    input  wire                  go_i,              // One-clock request; accepted while idle
    output wire [DATA_WIDTH-1:0] data_o,            // Read data, valid from the clock done_o is high
    output wire                  done_o,            // One-clock pulse the clock after an access
    //----------------------------------------------//--------------------------------------
    // External SRAM                                // Descriptions
    //----------------------------------------------//--------------------------------------
    output wire                  clk_o,             // Clock mirror
    output wire [ADDR_WIDTH-1:0] addr_o,            // Address, held for the access
    output wire                  addr_valid_o,      // High during an access
    output wire                  cntl_reg_enable_o, // Unused, tied low
    output wire                  chip_enable_o,     // High during an access
    output wire                  output_enable_o,   // High during a read
    output wire                  write_en_o,        // High during the write pulse
    output wire                  lower_byte_en_o,   // data[7:0] enabled (whole read, write pulse only)
    output wire                  upper_byte_en_o,   // data[15:8] enabled (whole read, write pulse only)
    inout  wire [DATA_WIDTH-1:0] data_io,           // Driven with the write data during a write
    input  wire                  wait_i             // High lengthens the read or the write pulse by one clock
);

    //-----------------------------------------------------------------------------------
    // Parameter checks
    //-----------------------------------------------------------------------------------
    if (READ_WAIT < 0 || READ_WAIT > 255 || WRITE_SETUP < 0 || WRITE_SETUP > 255 ||
        WRITE_PULSE < 1 || WRITE_PULSE > 255 || WRITE_HOLD < 0 || WRITE_HOLD > 255) begin : g_bad_timing
        $error("sram_controller: READ_WAIT, WRITE_SETUP and WRITE_HOLD must be 0 to 255, WRITE_PULSE 1 to 255");
    end

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    typedef enum logic [1:0] { S_IDLE, S_SETUP, S_ACTIVE, S_HOLD } state_t;
    state_t r_state;

    logic [ADDR_WIDTH-1:0] r_addr;
    logic                  r_we;
    logic [DATA_WIDTH-1:0] r_wdata;
    logic [           1:0] r_be;
    logic [DATA_WIDTH-1:0] r_rdata;
    logic                  r_done;
    logic [           7:0] r_count;     // Clocks left in this phase after the current one

    // SRAM controls, each straight from a flip-flop
    logic                  r_ce;
    logic                  r_oe;
    logic                  r_wen;
    logic                  r_lb;
    logic                  r_ub;
    logic                  r_drive;     // data_io driven with the write data

    // The read, or the write pulse, ends in a clock with no count left and wait_i low
    wire w_active_end = (r_state == S_ACTIVE) && (r_count == 8'd0) && !wait_i;

    localparam logic [7:0] READ_COUNT  = 8'(READ_WAIT);
    localparam logic [7:0] SETUP_COUNT = 8'(WRITE_SETUP - 1);
    localparam logic [7:0] PULSE_COUNT = 8'(WRITE_PULSE - 1);
    localparam logic [7:0] HOLD_COUNT  = 8'(WRITE_HOLD - 1);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            r_state <= S_IDLE;
            r_addr  <= '0;
            r_we    <= 1'b0;
            r_wdata <= '0;
            r_be    <= 2'b00;
            r_rdata <= '0;
            r_done  <= 1'b0;
            r_count <= 8'd0;
            r_ce    <= 1'b0;
            r_oe    <= 1'b0;
            r_wen   <= 1'b0;
            r_lb    <= 1'b0;
            r_ub    <= 1'b0;
            r_drive <= 1'b0;
        end else begin
            r_done <= 1'b0;
            case (r_state)
                S_IDLE: begin
                    if (go_i) begin
                        r_addr  <= addr_i;
                        r_we    <= we_i;
                        r_wdata <= data_i;
                        r_be    <= we_i ? be_i : 2'b11;
                        r_ce    <= 1'b1;
                        if (!we_i) begin                    // Read
                            r_state <= S_ACTIVE;
                            r_count <= READ_COUNT;
                            r_oe    <= 1'b1;
                            r_lb    <= 1'b1;
                            r_ub    <= 1'b1;
                        end else if (WRITE_SETUP > 0) begin // Write, address and data first
                            r_state <= S_SETUP;
                            r_count <= SETUP_COUNT;
                            r_drive <= 1'b1;
                        end else begin                      // Write, pulse at once
                            r_state <= S_ACTIVE;
                            r_count <= PULSE_COUNT;
                            r_drive <= 1'b1;
                            r_wen   <= 1'b1;
                            r_lb    <= be_i[0];
                            r_ub    <= be_i[1];
                        end
                    end
                end
                S_SETUP: begin
                    if (r_count != 8'd0) begin
                        r_count <= r_count - 8'd1;
                    end else begin
                        r_state <= S_ACTIVE;
                        r_count <= PULSE_COUNT;
                        r_wen   <= 1'b1;
                        r_lb    <= r_be[0];
                        r_ub    <= r_be[1];
                    end
                end
                S_ACTIVE: begin
                    if (w_active_end) begin
                        if (!r_we) r_rdata <= data_io;      // sampled on the read's last clock
                        r_oe  <= 1'b0;
                        r_wen <= 1'b0;
                        r_lb  <= 1'b0;
                        r_ub  <= 1'b0;
                        if (r_we && (WRITE_HOLD > 0)) begin // Address, chip enable and data stay
                            r_state <= S_HOLD;
                            r_count <= HOLD_COUNT;
                        end else begin
                            r_state <= S_IDLE;
                            r_ce    <= 1'b0;
                            r_drive <= 1'b0;
                            r_done  <= 1'b1;
                        end
                    end else if (!wait_i && (r_count != 8'd0)) begin
                        r_count <= r_count - 8'd1;
                    end
                end
                S_HOLD: begin
                    if (r_count != 8'd0) begin
                        r_count <= r_count - 8'd1;
                    end else begin
                        r_state <= S_IDLE;
                        r_ce    <= 1'b0;
                        r_drive <= 1'b0;
                        r_done  <= 1'b1;
                    end
                end
                default: begin
                    r_state <= S_IDLE;
                    r_ce    <= 1'b0;
                    r_oe    <= 1'b0;
                    r_wen   <= 1'b0;
                    r_lb    <= 1'b0;
                    r_ub    <= 1'b0;
                    r_drive <= 1'b0;
                end
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Continuous assignments
    //-----------------------------------------------------------------------------------
    assign clk_o             = clk_i;
    assign addr_o            = r_addr;
    assign addr_valid_o      = r_ce;
    assign cntl_reg_enable_o = 1'b0;
    assign chip_enable_o     = r_ce;
    assign output_enable_o   = r_oe;
    assign write_en_o        = r_wen;
    assign lower_byte_en_o   = r_lb;
    assign upper_byte_en_o   = r_ub;
    assign data_o            = r_rdata;
    assign data_io           = r_drive ? r_wdata : {DATA_WIDTH{1'bz}};
    assign done_o            = r_done;

endmodule : sram_controller
`default_nettype wire
