//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ahb_decoder.sv
//  Module:      ahb_decoder
//  Description:
//      Parameterized AHB-Lite decoder and slave multiplexor with a default slave:
//      routes one AHB-Lite master to N slaves. From HADDR in the address phase it
//      drives one-hot slave selects (o_hselx); in the data phase it returns the
//      selected slave's HREADYOUT, HRDATA and HRESP to the master on o_hready,
//      o_hrdata and o_hresp. o_hready is also every slave's HREADY input. HWRITE,
//      HSIZE, HBURST, HPROT, HTRANS, HADDR and HWDATA go from the master to every
//      slave directly.
//
//      Slave i is addressed when (HADDR & MASK[i]) == BASE[i]; if windows overlap,
//      the lowest index wins, so at most one select is high. The default map gives
//      slave i the window starting at i * 2**SLOT_LSB and decodes only the index bits
//      [SLOT_LSB +: clog2(N)], so the map repeats through the higher address bits.
//      i_hsel low (an upstream decoder not selecting this bus) selects no slave.
//
//      Default slave: an address no slave decodes is answered here. An IDLE or BUSY
//      transfer gets a zero-wait OKAY; a NONSEQ or SEQ transfer gets the two-cycle
//      ERROR response of AHB-Lite (HREADY low then high, HRESP high in both cycles),
//      with HRDATA = 0. A data phase with no transfer behind it (after reset, or
//      after an unselected address phase) completes at once with OKAY.
//
//  Date:        2026-12-13
//---------------------------------------------------------------------------------------
`default_nettype none
module ahb_decoder
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer         N        = 4,      // Number of slaves, at least 1
    parameter integer         A        = 32,     // AHB address width in bits
    parameter integer         D        = 32,     // AHB data width in bits
    parameter integer         SLOT_LSB = 12,     // Default map: window of 2**SLOT_LSB bytes per slave
    parameter logic [N*A-1:0] BASE     = default_base(),  // Slave i base: BASE[i*A +: A]
    parameter logic [N*A-1:0] MASK     = default_mask()   // Slave i decode mask: MASK[i*A +: A]
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // HCLK
    input  wire           i_rst_n,              // HRESETn, active-low synchronous
    //------------------------------------------//---------------------------------------
    // Master side                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_hsel,               // This bus selected (tie high if alone)
    input  wire [  A-1:0] i_haddr,              // Address-phase address
    input  wire [    1:0] i_htrans,             // Address-phase transfer type
    output logic          o_hready,             // HREADY to the master and every slave
    output logic [ D-1:0] o_hrdata,             // Read data of the data-phase slave
    output logic          o_hresp,              // Response of the data-phase slave
    //------------------------------------------//---------------------------------------
    // Slave side                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ N-1:0] o_hselx,              // One-hot slave selects (address phase)
    input  wire  [ N-1:0] i_s_hreadyout,        // Slave i HREADYOUT
    input  wire [N*D-1:0] i_s_hrdata,           // Slave i read data: i_s_hrdata[i*D +: D]
    input  wire  [ N-1:0] i_s_hresp             // Slave i HRESP
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [1:0] HTRANS_NONSEQ = 2'b10;  // HTRANS[1] set: NONSEQ or SEQ

    //-----------------------------------------------------------------------------------
    // Default map
    //-----------------------------------------------------------------------------------
    function automatic logic [N*A-1:0] default_base();
        for (int i = 0; i < N; i++)
            default_base[i*A +: A] = A'(i) << SLOT_LSB;
    endfunction

    function automatic logic [N*A-1:0] default_mask();
        for (int i = 0; i < N; i++)
            default_mask[i*A +: A] = ((A'(1) << $clog2(N)) - A'(1)) << SLOT_LSB;
    endfunction

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    logic [N-1:0] r_dp_sel;                     // Slave owning the data phase (one-hot)
    logic         r_dp_err;                     // Data phase is an unmapped active transfer
    logic         r_err_second;                 // Second cycle of the default ERROR

    // Combinational signals
    logic [N-1:0] c_hit;                        // Slave windows containing HADDR
    logic [N-1:0] c_first;                      // Lowest-index hit only
    logic         c_unmapped_active;            // Selected, active and no slave decodes it

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    always_comb begin : DECODE
        for (int i = 0; i < N; i++)
            c_hit[i] = ((i_haddr & MASK[i*A +: A]) == BASE[i*A +: A]);
        c_first           = c_hit & (~c_hit + N'(1));
        o_hselx           = i_hsel ? c_first : '0;
        c_unmapped_active = i_hsel && (c_first == '0) && ((i_htrans & HTRANS_NONSEQ) != '0);
    end : DECODE

    //   The data phase belongs to the slave selected in the address phase that the last
    //   HREADY high completed, so the mux is steered by r_dp_sel, not by o_hselx (which
    //   already shows the next address phase).
    always_comb begin : RESPONSE
        o_hready = 1'b1;
        o_hrdata = '0;
        o_hresp  = 1'b0;
        if (r_dp_err) begin
            o_hready = r_err_second;
            o_hresp  = 1'b1;
        end
        else if (r_dp_sel != '0) begin
            o_hready = 1'b0;
            for (int i = 0; i < N; i++) begin
                if (r_dp_sel[i]) begin
                    o_hready = o_hready | i_s_hreadyout[i];
                    o_hrdata = o_hrdata | i_s_hrdata[i*D +: D];
                    o_hresp  = o_hresp  | i_s_hresp[i];
                end
            end
        end
    end : RESPONSE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : DATA_PHASE
        if (!i_rst_n) begin
            r_dp_sel     <= '0;
            r_dp_err     <= 1'b0;
            r_err_second <= 1'b0;
        end
        else if (o_hready) begin
            // An address phase completes: it owns the next data phase
            r_dp_sel     <= o_hselx;
            r_dp_err     <= c_unmapped_active;
            r_err_second <= 1'b0;
        end
        else if (r_dp_err) begin
            // First ERROR cycle done (HREADY low); the second has HREADY high
            r_err_second <= 1'b1;
        end
    end : DATA_PHASE

endmodule : ahb_decoder
`default_nettype wire
