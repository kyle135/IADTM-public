//---------------------------------------------------------------------------------------
// Copyright (c) 2025 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        hdmi_hvl_pkg.sv
// Description: HVL package for HDMI transmitter verification.
//              Provides a pixel transaction type and basic UVM boilerplate.
//              The hdmi module implements TMDS encoding + 10:1 serialisation
//              stub. A full agent/env with TMDS protocol checking is deferred
//              until the serialiser primitive is technology-mapped.
//---------------------------------------------------------------------------------------
package hdmi_hvl_pkg;

    import uvm_pkg::*;
    `include "uvm_macros.svh"

    //-------------------------------------------------------------------------
    // HDMI pixel transaction
    //   Carries one pixel's worth of RGB data along with sync signals.
    //   The driver presents this on the DUT's pixel input ports; the monitor
    //   checks that the DUT produces non-X TMDS output during active video.
    //-------------------------------------------------------------------------
    class hdmi_pixel_item extends uvm_sequence_item;

        `uvm_object_utils_begin(hdmi_pixel_item)
            `uvm_field_int(red,    UVM_ALL_ON)
            `uvm_field_int(green,  UVM_ALL_ON)
            `uvm_field_int(blue,   UVM_ALL_ON)
            `uvm_field_int(hsync,  UVM_ALL_ON)
            `uvm_field_int(vsync,  UVM_ALL_ON)
            `uvm_field_int(de,     UVM_ALL_ON)
        `uvm_object_utils_end

        rand logic [7:0] red;
        rand logic [7:0] green;
        rand logic [7:0] blue;
        logic            hsync;
        logic            vsync;
        logic            de;

        function new(string name = "hdmi_pixel_item");
            super.new(name);
        endfunction : new

        virtual function string convert2string();
            return $sformatf("HDMI pixel R=%02X G=%02X B=%02X HS=%b VS=%b DE=%b",
                             red, green, blue, hsync, vsync, de);
        endfunction : convert2string

    endclass : hdmi_pixel_item

endpackage : hdmi_hvl_pkg
