//-----------------------------------------------------------------------------
// Copyright (c) 2026 It's All Digital To Me (IADTM)
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// File:        vga_hvl_pkg.sv
// Package:     vga_hvl_pkg
// Description: UVM verification-environment package for the VGA display
//              controller IP. Includes all UVM sequence items, sequences, and
//              verification utilities in dependency order. The vga_interface
//              (SystemVerilog interface) is compiled as a separate source file.
// Date:        2026-06-15
//-----------------------------------------------------------------------------
`default_nettype none

package vga_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"

    // Sequence items — framebuffer transaction and BMP metadata
    `include "sequence_items/bitmap_sequence_item.svh"

endpackage : vga_hvl_pkg

`default_nettype wire
