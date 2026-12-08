//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        sram_controller.sv
//  Module:      sram_controller
//  Description:
//      Registered controller for an asynchronous external SRAM, with a strobe
//      interface on the fabric side. A one-clock go_i, accepted while idle, latches
//      addr_i, we_i, data_i and be_i and starts an access: chip_enable_o and
//      addr_valid_o assert, with output_enable_o for a read, or write_en_o, the byte
//      enables selected by be_i and the write data on data_io for a write. The access
//      lasts one clock, plus one for every clock wait_i is sampled high. done_o pulses
//      for the clock after the access; for a read, data_o then holds the word sampled
//      on the access's last clock, until the next read completes. go_i is accepted
//      again in the clock done_o is high, so accesses can follow every two clocks.
//      go_i is ignored during an access.
//
//      The SRAM controls are active high: invert them at the pads for an SRAM with
//      active-low CE#, OE#, WE#, LB# and UB#. Address, controls and write data are
//      held for the whole access; the controller returns to idle (chip enable low)
//      for at least one clock between accesses.
//
//      This was the body of axim_sram, which is now an AXI4-Lite slave built on it.
//---------------------------------------------------------------------------------------
`default_nettype none

module sram_controller
#(  //----------------------------------------------//--------------------------------------
    // Parameters                                   // Descriptions
    //----------------------------------------------//--------------------------------------
    parameter ADDR_WIDTH = 26,                      // SRAM word address width
    parameter DATA_WIDTH = 16                       // SRAM data width; the byte enables cover [7:0] and [15:8]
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
    output wire                  write_en_o,        // High during a write
    output wire                  lower_byte_en_o,   // data[7:0] enabled
    output wire                  upper_byte_en_o,   // data[15:8] enabled
    inout  wire [DATA_WIDTH-1:0] data_io,           // Driven with the write data during a write
    input  wire                  wait_i             // High holds the access open one more clock
);

    typedef enum logic [1:0] { S_IDLE, S_ACCESS } state_t;
    state_t r_state;

    logic [ADDR_WIDTH-1:0] r_addr;
    logic                  r_we;
    logic [DATA_WIDTH-1:0] r_wdata;
    logic [           1:0] r_be;
    logic [DATA_WIDTH-1:0] r_rdata;
    logic                  r_done;

    wire w_accessing  = (r_state == S_ACCESS);
    wire w_last_cycle = w_accessing & ~wait_i;

    always_ff @(posedge clk_i or negedge rst_n_i) begin
        if (!rst_n_i) begin
            r_state <= S_IDLE;
            r_addr  <= '0;
            r_we    <= 1'b0;
            r_wdata <= '0;
            r_be    <= 2'b00;
            r_rdata <= '0;
            r_done  <= 1'b0;
        end else begin
            r_done <= w_last_cycle;
            case (r_state)
                S_IDLE: begin
                    if (go_i) begin
                        r_addr  <= addr_i;
                        r_we    <= we_i;
                        r_wdata <= data_i;
                        r_be    <= we_i ? be_i : 2'b11;
                        r_state <= S_ACCESS;
                    end
                end
                S_ACCESS: begin
                    if (w_last_cycle) begin
                        if (!r_we) r_rdata <= data_io;      // sampled on the access's last clock
                        r_state <= S_IDLE;
                    end
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end

    assign clk_o             = clk_i;
    assign addr_o            = r_addr;
    assign addr_valid_o      = w_accessing;
    assign cntl_reg_enable_o = 1'b0;
    assign chip_enable_o     = w_accessing;
    assign output_enable_o   = w_accessing & ~r_we;
    assign write_en_o        = w_accessing &  r_we;
    assign lower_byte_en_o   = w_accessing &  r_be[0];
    assign upper_byte_en_o   = w_accessing &  r_be[1];
    assign data_o            = r_rdata;
    assign data_io           = (w_accessing & r_we) ? r_wdata : {DATA_WIDTH{1'bz}};
    assign done_o            = r_done;

endmodule : sram_controller
`default_nettype wire
