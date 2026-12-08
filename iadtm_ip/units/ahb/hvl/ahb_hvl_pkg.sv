//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_hvl_pkg
// Description:  Shared HVL declarations for the AHB bus family.
//               Imported by all AHB unit HVL packages.
//---------------------------------------------------------------------------------------
package ahb_hvl_pkg;
    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import ahb_hdl_pkg::*;

    const logic FAILURE = 1'b0;
    const logic SUCCESS = 1'b1;

endpackage : ahb_hvl_pkg
