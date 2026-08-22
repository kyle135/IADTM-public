//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_interface
// Description:  Generic AHB-Lite single-master / single-slave interface.
//               Used by AHB slave unit testbenches to connect a single
//               AHB-Lite master driver to a DUT slave port.
//
//               For multi-master arbitration use ahb_arbiter_interface
//               which carries N packed master slots.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
interface ahb_interface
#(  //----------------------------------//------------------------------------------
    // Parameters                       // Description
    //----------------------------------//------------------------------------------
    parameter integer A = 32,           // Address width in bits
    parameter integer D = 32            // Data width in bits
)  (//----------------------------------//------------------------------------------
    input wire        clk,              // Bus clock
    input wire        rst_n              // Active-low synchronous reset
);

    //-------------------------------------------------------------------------
    // Address-phase signals (master → slave)
    //-------------------------------------------------------------------------
    logic         HSEL;                 // Slave select
    logic         HWRITE;               // 1=write, 0=read
    logic [  1:0] HTRANS;               // Transfer type (ahb_htrans_e)
    logic [  2:0] HSIZE;                // Transfer size  (ahb_hsize_e)
    logic [  2:0] HBURST;               // Burst type     (ahb_hburst_e)
    logic [  3:0] HPROT;                // Protection control
    logic [A-1:0] HADDR;                // Transfer address

    //-------------------------------------------------------------------------
    // Data-phase signals
    //-------------------------------------------------------------------------
    logic [D-1:0] HWDATA;               // Write data (master → slave)
    logic [D-1:0] HRDATA;               // Read data  (slave → master)
    logic         HREADY;               // Transfer complete (slave → master)
    logic         HRESP;                // Error response    (slave → master)

    //-------------------------------------------------------------------------
    // Modports
    //-------------------------------------------------------------------------
    modport master (
        input  clk, rst_n, HRDATA, HREADY, HRESP,
        output HSEL, HWRITE, HTRANS, HSIZE, HBURST, HPROT, HADDR, HWDATA
    );

    modport slave (
        input  clk, rst_n, HSEL, HWRITE, HTRANS, HSIZE, HBURST, HPROT, HADDR, HWDATA,
        output HRDATA, HREADY, HRESP
    );

    //-------------------------------------------------------------------------
    // Interface tasks (for use by UVM drivers)
    //-------------------------------------------------------------------------
    task initialize_master;
    begin
        HSEL   = 1'b0;
        HWRITE = 1'b0;
        HTRANS = 2'b00;
        HSIZE  = 3'b010;
        HBURST = 3'b000;
        HPROT  = 4'b0011;
        HADDR  = '0;
        HWDATA = '0;
    end
    endtask : initialize_master

    task initialize_slave;
    begin
        HRDATA = '0;
        HREADY = 1'b1;
        HRESP  = 1'b0;
    end
    endtask : initialize_slave

endinterface : ahb_interface
