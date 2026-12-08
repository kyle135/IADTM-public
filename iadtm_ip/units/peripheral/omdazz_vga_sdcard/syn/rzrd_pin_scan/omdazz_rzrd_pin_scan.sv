//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        omdazz_rzrd_pin_scan.sv
//  Module:      omdazz_rzrd_pin_scan
//  Description:
//      Pin-coupling scanner for the RZ-EasyFPGA (RZRD) EP4CE6 board. An In-System
//      Sources and Probes instance, driven over JTAG by scan.tcl, selects one pin
//      and drives it high or low; every other pin stays an input and is read back
//      through the probe port. Pins tied together through the OMDAZZ module's
//      resistor ladder follow the driven pin. The design has no clock; the SDRAM
//      is held inert with its CLK and CKE low. pin_list.txt gives the FPGA pin
//      behind each bit and whether the scan may drive it.
//
//  Date:        2026-11-24
//---------------------------------------------------------------------------------------
`default_nettype none

module omdazz_rzrd_pin_scan
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer      NB = 79,             // Bidirectional (scannable) pins
    parameter integer      NI = 6               // Input-only pins (sensed, never driven)
)  (//------------------------------------------//---------------------------------------
    // Scanned pins                             // Descriptions
    //------------------------------------------//---------------------------------------
    inout  wire [NB-1:0]   t_pin,               // Driven one at a time, else sensed
    input  wire [NI-1:0]   i_pin,               // Clock-capable input-only pins
    //------------------------------------------//---------------------------------------
    // SDRAM hold-off                           // Descriptions
    //------------------------------------------//---------------------------------------
    output wire            o_sdram_clk,         // Held low: SDRAM sees no clock edge
    output wire            o_sdram_cke          // Held low: SDRAM ignores commands
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    // Bit n set: t_pin[n] may be driven. Clear for the reset key, the IR receiver,
    // UART RX and PS/2, which other devices drive (see pin_list.txt).
    localparam logic [NB-1:0] DRIVABLE =
        79'b1111111111111111100011111111110111111111111111111111111111111111111111111111111;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // w_source = {enable, drive value, pin select[7:0]}
    wire [9:0]             w_source;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_sdram_clk = 1'b0;
    assign o_sdram_cke = 1'b0;

    genvar g;
    generate
        for (g = 0; g < NB; g++) begin : PIN_DRIVE
            assign t_pin[g] = (w_source[9] && (w_source[7:0] == g) && DRIVABLE[g])
                            ? w_source[8] : 1'bz;
        end : PIN_DRIVE
    endgenerate

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    altsource_probe #(
        .sld_auto_instance_index ("YES"),
        .sld_instance_index      (0),
        .instance_id             ("SCAN"),
        .probe_width             (NB + NI),
        .source_width            (10),
        .source_initial_value    ("0"),
        .enable_metastability    ("NO")
    ) u_issp (
        .probe                   ({i_pin, t_pin}),
        .source                  (w_source)
    );

endmodule : omdazz_rzrd_pin_scan
`default_nettype wire
