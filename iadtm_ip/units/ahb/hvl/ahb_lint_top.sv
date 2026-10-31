//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_lint_top
// Description:  Elaboration top for the shared AHB packages and interface,
//               so they are checked on their own and not only through the
//               child units that use them. `make verilator_lint` in the
//               unit directory elaborates it against UVM; it is never
//               simulated.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
module ahb_lint_top
    import uvm_pkg::*;
    import ahb_hdl_pkg::*;
    import ahb_hvl_pkg::*;
(   //----------------------------------//------------------------------------------
    // Ports                            // Description
    //----------------------------------//------------------------------------------
    output wire       o_observed        // Reads every bus signal, as a DUT would
);

    logic clk;
    logic rst_n;
    logic status;

    // Default widths, and a 64-bit data bus to elaborate the parameters.
    ahb_interface                   bus     (.clk(clk), .rst_n(rst_n));
    ahb_interface #(.A(32), .D(64)) bus_d64 (.clk(clk), .rst_n(rst_n));

    // The handles a UVM agent takes from uvm_config_db. Only the full
    // interface goes through it: Verilator 5.052 rejects a modport virtual
    // interface as a class type parameter, even an identical one.
    virtual ahb_interface        vif;
    virtual ahb_interface.master vif_master;
    virtual ahb_interface.slave  vif_slave;

    initial begin
        clk   = 1'b0;
        rst_n = 1'b0;
        bus.initialize_master();
        bus.initialize_slave();
        bus_d64.initialize_master();
        bus_d64.initialize_slave();

        // The ahb_hdl_pkg encodings must fit the interface signals.
        bus.HTRANS     = AHB_NONSEQ;
        bus.HSIZE      = AHB_WORD;
        bus.HBURST     = AHB_INCR4;
        bus.HPROT      = ahb_hprot_s'{cacheable: 1'b0, bufferable: 1'b0, privileged: 1'b1, instruction: 1'b1};
        bus.HRESP      = AHB_OKAY;
        bus_d64.HSIZE  = AHB_DWORD;
        bus_d64.HWDATA = 64'h0123_4567_89AB_CDEF;
        status         = (bus.HRESP == AHB_ERROR) ? FAILURE : SUCCESS;

        vif        = bus;
        vif_master = bus;
        vif_slave  = bus;
        uvm_config_db#(virtual ahb_interface)::set(null, "*", "vif", vif);
    end

    assign o_observed = status
        ^ (^{bus.clk, bus.rst_n, bus.HSEL, bus.HWRITE, bus.HTRANS, bus.HSIZE, bus.HBURST,
             bus.HPROT, bus.HADDR, bus.HWDATA, bus.HRDATA, bus.HREADY, bus.HRESP})
        ^ (^{bus_d64.clk, bus_d64.rst_n, bus_d64.HSEL, bus_d64.HWRITE, bus_d64.HTRANS,
             bus_d64.HSIZE, bus_d64.HBURST, bus_d64.HPROT, bus_d64.HADDR, bus_d64.HWDATA,
             bus_d64.HRDATA, bus_d64.HREADY, bus_d64.HRESP});

endmodule : ahb_lint_top
