//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ahb_n_to_1_arbiter.sv
//  Module:      ahb_n_to_1_arbiter
//  Description:
//      AHB-Lite arbiter for NUM_MASTERS masters (2 to 8) and one slave, with held
//      round-robin grants. It is ahb_4_to_1_arbiter with the master count as a parameter
//      and the master ports as packed arrays (index = master number); at NUM_MASTERS = 4
//      it is cycle-for-cycle the same (hvl/ahb_n_to_1_arbiter_tb.sv checks this).
//
//      mips32_1x4 uses it on the data bus, where the JTAG debug master (HW-017) is master
//      NUM_CORES after the cores.
//
//      - A master requests with HTRANS[1]. The grant moves only while no transfer is
//        active or when the slave is ready, so a stalled address phase keeps its grant.
//      - The granted master sees HREADY for its address phase; the owner of the data
//        phase in progress sees HREADY and HRDATA for it. HWDATA follows the data phase.
//      - s_master is the master whose address phase is on s_*.
//
//  Date:        2026-12-01
//---------------------------------------------------------------------------------------
`timescale 1 ps / 1 ps
`default_nettype none

module ahb_n_to_1_arbiter
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer NUM_MASTERS = 4,          // Masters (2 to 8)
    parameter integer ADDR_BITS   = 32,         // Address bus width in bits
    parameter integer DATA_BITS   = 32,         // Data bus width in bits
    parameter integer GW          = (NUM_MASTERS > 4) ? 3 : (NUM_MASTERS > 2) ? 2 : 1 // Grant width
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire                                   clk,      // Clock
    input  wire                                   rst_n,    // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Slave (shared resource)                  // Descriptions
    //------------------------------------------//---------------------------------------
    output wire                                   s_HSEL,   // Slave select
    output logic [ADDR_BITS-1:0]                  s_HADDR,  // Address
    output logic                                  s_HWRITE, // Write enable
    output logic [2:0]                            s_HSIZE,  // Transfer size
    output logic [1:0]                            s_HTRANS, // Transfer type
    output logic [3:0]                            s_HPROT,  // Protection
    output logic [DATA_BITS-1:0]                  s_HWDATA, // Write data (data phase)
    input  wire  [DATA_BITS-1:0]                  s_HRDATA, // Read data (data phase)
    input  wire                                   s_HREADY, // Transfer ready
    output logic [GW-1:0]                         s_master, // Master whose address phase is on s_*
    //------------------------------------------//---------------------------------------
    // Masters (index = master number)          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [NUM_MASTERS-1:0][ADDR_BITS-1:0] m_HADDR,  // Address
    input  wire  [NUM_MASTERS-1:0]                m_HWRITE, // Write enable
    input  wire  [NUM_MASTERS-1:0][2:0]           m_HSIZE,  // Transfer size
    input  wire  [NUM_MASTERS-1:0][1:0]           m_HTRANS, // Transfer type
    input  wire  [NUM_MASTERS-1:0][3:0]           m_HPROT,  // Protection
    input  wire  [NUM_MASTERS-1:0][DATA_BITS-1:0] m_HWDATA, // Write data (data phase)
    output logic [NUM_MASTERS-1:0][DATA_BITS-1:0] m_HRDATA, // Read data (data phase)
    output logic [NUM_MASTERS-1:0]                m_HREADY  // Transfer ready
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    logic [NUM_MASTERS-1:0] request;            // HTRANS[1] of each master
    logic [GW-1:0]          grant;              // Master on the address phase
    logic [GW-1:0]          last_grant;         // Round-robin pointer
    logic [GW-1:0]          data_owner;         // Master that owns the data phase
    logic                   active;             // An address phase is granted
    logic                   data_valid;         // A data phase is in progress

    always_comb
        for (int m = 0; m < NUM_MASTERS; m++)
            request[m] = m_HTRANS[m][1];

    // First requesting master after `last` in round-robin order, else `last`
    function automatic logic [GW-1:0] next_grant(
        input logic [NUM_MASTERS-1:0] req,
        input logic [GW-1:0]          last
    );
        logic       found;
        integer     candidate;
    begin
        next_grant = last;
        found      = 1'b0;
        for (int offset = 1; offset <= NUM_MASTERS; offset++) begin
            candidate = int'(last) + offset;
            if (candidate >= NUM_MASTERS)
                candidate = candidate - NUM_MASTERS;
            if (!found && req[candidate]) begin
                next_grant = GW'(candidate);
                found      = 1'b1;
            end
        end
    end
    endfunction

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            grant      <= '0;
            last_grant <= GW'(NUM_MASTERS - 1);
            data_owner <= '0;
            active     <= 1'b0;
            data_valid <= 1'b0;
        end
        else if (!active || s_HREADY) begin
            if (s_HREADY) begin
                if (s_HSEL && s_HTRANS[1]) begin
                    data_owner <= grant;
                    data_valid <= 1'b1;
                end
                else begin
                    data_valid <= 1'b0;
                end
            end

            if (|request) begin
                if (active)
                    last_grant <= grant;
                grant  <= next_grant(request, active ? grant : last_grant);
                active <= 1'b1;
            end
            else begin
                if (active)
                    last_grant <= grant;
                active <= 1'b0;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Slave side: address/control from the grant, write data from the data owner
    //-----------------------------------------------------------------------------------
    assign s_HADDR  = m_HADDR[grant];
    assign s_HWRITE = m_HWRITE[grant];
    assign s_HSIZE  = m_HSIZE[grant];
    assign s_HTRANS = m_HTRANS[grant];
    assign s_HPROT  = m_HPROT[grant];
    assign s_HWDATA = m_HWDATA[data_owner];
    assign s_master = grant;
    assign s_HSEL   = active && request[grant];

    //-----------------------------------------------------------------------------------
    // Master side: the grant gets HREADY for its address phase, the data owner gets
    // HREADY and HRDATA for its data phase
    //-----------------------------------------------------------------------------------
    always_comb begin
        m_HREADY = '0;
        m_HRDATA = '0;
        if (active && request[grant])
            m_HREADY[grant] = s_HREADY;
        if (data_valid) begin
            m_HREADY[data_owner] = s_HREADY;
            m_HRDATA[data_owner] = s_HREADY ? s_HRDATA : '0;
        end
    end

endmodule : ahb_n_to_1_arbiter
`default_nettype wire
