//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ng_cart.sv
//  Module:      ng_cart
//  Description:
//      Cartridge side of the 68000 bus (Gate 7): the P ROM bank latch of a standard
//      cartridge and a request and acknowledge P ROM port, so a slow memory (Gate 10's
//      SDRAM) can hold the 68000 in wait states.
//
//      Bank latch. A write anywhere in $2FFFF0-$2FFFFF (i_pbank_wr with A19-A4 all
//      ones) loads D2-D0 of the bus; a 68000 byte write carries its byte on both
//      halves, so either address of the pair works. Reset clears it. Writes elsewhere
//      in $200000-$2FFFFF do nothing, as on a cartridge with no protection chip.
//
//        68000 address        P ROM byte address
//        $000000-$0FFFFF      $000000-$0FFFFF (the fixed first MiB)
//        $200000-$2FFFFF      (bank + 1) x $100000 + A19-A0: MiB 1 to 8
//
//      Port. o_prom_req pulses for one clock in the first state of each P ROM read
//      cycle (i_rd rises), with the word address on o_prom_adr, which holds until the
//      cycle ends. The cartridge answers with a one-clock i_prom_ack, at least one
//      clock after the request, with the word on i_prom_dat; ng_cart keeps it on o_dat
//      and raises o_ready, which ng_cpu_map needs as well as the wait states before it
//      gives /DTACK. An acknowledge one clock after the request (a registered ROM read
//      of o_prom_adr) gives the timing of Gates 1-6, with o_ready by S4. One request is
//      outstanding at most: the next read cycle cannot start before /DTACK.
//
//  Date:        2026-12-06
//---------------------------------------------------------------------------------------
`default_nettype none
module ng_cart
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock (one 68000 bus state)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // 68000 side (ng_cpu_map, the bus)         // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_rd,                 // A P ROM read cycle (PROM or PWIN)
    /* verilator lint_off UNUSEDSIGNAL */
    input  wire  [23:1]   i_adr,                // A23-A1 (A21: the window; A19-A1)
    input  wire           i_pbank_wr,           // Write pulse to $200000-$2FFFFF
    input  wire  [15:0]   i_wdat,               // Write data (D2-D0: the bank)
    /* verilator lint_on UNUSEDSIGNAL */
    output logic          o_ready,              // The cycle's word is on o_dat
    output logic [15:0]   o_dat,                // Read data
    output logic [ 2:0]   o_bank,               // Bank latch
    //------------------------------------------//---------------------------------------
    // P ROM port                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_prom_req,           // Pulse: read the word at o_prom_adr
    output logic [23:1]   o_prom_adr,           // P ROM word address
    input  wire           i_prom_ack,           // Pulse: i_prom_dat is the word
    input  wire  [15:0]   i_prom_dat            // P ROM data
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals
    logic         r_rd_q;                       // i_rd last clock
    logic         r_ready;                      // The word has arrived
    logic [15:0]  r_dat;                        // The word
    logic [ 2:0]  r_bank;                       // Bank latch

    // Combinational signals
    logic [ 3:0]  c_mib;                        // MiB of the P ROM

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_mib      = i_adr[21] ? ({1'b0, r_bank} + 4'd1) : 4'd0;
    assign o_prom_req = i_rd && !r_rd_q;
    assign o_prom_adr = {c_mib, i_adr[19:1]};
    assign o_ready    = r_ready;
    assign o_dat      = r_dat;
    assign o_bank     = r_bank;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : PORT
        if (!i_rst_n) begin
            r_rd_q  <= 1'b0;
            r_ready <= 1'b0;
            r_dat   <= 16'd0;
        end
        else begin
            r_rd_q <= i_rd;
            if (i_prom_ack) begin
                r_ready <= 1'b1;
                r_dat   <= i_prom_dat;
            end
            else if (o_prom_req) begin
                r_ready <= 1'b0;
            end
        end
    end : PORT

    always_ff @(posedge i_clk) begin : BANK_LATCH
        if (!i_rst_n)
            r_bank <= 3'd0;
        else if (i_pbank_wr && (i_adr[19:4] == 16'hFFFF))
            r_bank <= i_wdat[2:0];
    end : BANK_LATCH

endmodule : ng_cart
`default_nettype wire
