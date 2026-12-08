//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        apb_decoder.sv
//  Module:      apb_decoder
//  Description:
//      Parameterized APB address decoder: routes one APB master to N slaves. From the
//      master's PSEL and PADDR it drives one-hot slave selects (o_pselx, the i_pselx
//      bus the repository's APB slaves take with O = N, I = slave index) and muxes the
//      selected slave's PREADY, PRDATA and PSLVERR back to the master. PADDR, PENABLE,
//      PWRITE, PWDATA, PSTRB and PPROT go from the master to every slave directly.
//      Combinational: APB holds the address and select for the whole transfer.
//
//      Slave i is addressed when (PADDR & MASK[i]) == BASE[i]; if windows overlap,
//      the lowest index wins, so at most one select is high. The default map gives
//      slave i the window starting at i * 2**SLOT_LSB and decodes only the index bits
//      [SLOT_LSB +: clog2(N)], so the map repeats through the higher address bits (as
//      the board peripheral decoders do; for example N = 8, SLOT_LSB = 6 decodes
//      PADDR[8:6]). An address no slave decodes completes at once: PREADY = 1,
//      PRDATA = 0, and PSLVERR = 1 in the access phase.
//---------------------------------------------------------------------------------------
`default_nettype none
module apb_decoder
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer         N        = 4,      // Number of slaves, at least 1
    parameter integer         A        = 32,     // APB address width in bits
    parameter integer         D        = 32,     // APB data width in bits
    parameter integer         SLOT_LSB = 12,     // Default map: window of 2**SLOT_LSB bytes per slave
    parameter logic [N*A-1:0] BASE     = default_base(),  // Slave i base: BASE[i*A +: A]
    parameter logic [N*A-1:0] MASK     = default_mask()   // Slave i decode mask: MASK[i*A +: A]
)  (//------------------------------------------//---------------------------------------
    // Master side                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_psel,               // Master select for this bus
    input  wire           i_penable,            // Access phase
    input  wire [  A-1:0] i_paddr,              // Address
    output logic          o_pready,             // Ready from the selected slave
    output logic [ D-1:0] o_prdata,             // Read data from the selected slave
    output logic          o_pslverr,            // Error from the selected slave, or unmapped
    //------------------------------------------//---------------------------------------
    // Slave side                               // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [ N-1:0] o_pselx,              // One-hot slave selects
    input  wire  [ N-1:0] i_s_pready,           // Slave i ready
    input  wire [N*D-1:0] i_s_prdata,           // Slave i read data: i_s_prdata[i*D +: D]
    input  wire  [ N-1:0] i_s_pslverr           // Slave i error
);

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
    // Address decode: lowest-index hit
    //-----------------------------------------------------------------------------------
    logic [N-1:0] w_hit;                        // Slave windows containing PADDR
    logic [N-1:0] w_first;                      // Lowest-index hit only

    always_comb begin : DECODE
        for (int i = 0; i < N; i++)
            w_hit[i] = ((i_paddr & MASK[i*A +: A]) == BASE[i*A +: A]);
        w_first = w_hit & (~w_hit + N'(1));
        o_pselx = i_psel ? w_first : '0;
    end : DECODE

    //-----------------------------------------------------------------------------------
    // Response mux; with no slave selected, the bus completes at once and reports an
    // error in the access phase of an unmapped transfer
    //-----------------------------------------------------------------------------------
    always_comb begin : RESPONSE
        o_pready  = 1'b0;
        o_prdata  = '0;
        o_pslverr = 1'b0;
        for (int i = 0; i < N; i++) begin
            if (o_pselx[i]) begin
                o_pready  = o_pready  | i_s_pready[i];
                o_prdata  = o_prdata  | i_s_prdata[i*D +: D];
                o_pslverr = o_pslverr | i_s_pslverr[i];
            end
        end
        if (o_pselx == '0) begin
            o_pready  = 1'b1;
            o_pslverr = i_psel & i_penable;
        end
    end : RESPONSE

endmodule : apb_decoder
`default_nettype wire
