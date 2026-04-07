//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//               Creative Commons Attribution 4.0 International.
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
