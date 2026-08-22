//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ahb_arbiter_interface
// Description:  UVM Interface for ahb_arbiter verification.
//               Exposes N packed master ports and one slave port, mirroring
//               the DUT's port list exactly. The driver controls all N
//               master-side stimuli and the slave response (s_HRDATA, s_HREADY).
//               The monitor observes slave-side outputs (s_HSEL, s_HADDR, ...)
//               and per-master HREADY/HRDATA outputs.
//
// Bit-packing convention (matches DUT):
//   Signal[master_id * W +: W]   addresses master master_id's W-bit slice.
//   e.g. m_HADDR[1*32 +: 32] is master 1's 32-bit address.
//-----------------------------------------------------------------------------
`timescale 1ns/1ps
interface ahb_arbiter_interface
#(  //----------------------------------//------------------------------------------
    // Parameters                       // Description
    //----------------------------------//------------------------------------------
    parameter int N = 4,                // Number of masters
    parameter int A = 32,               // Address width in bits
    parameter int D = 32                // Data width in bits
)  (//----------------------------------//------------------------------------------
    input wire clk                      // Shared clock
);

    //-------------------------------------------------------------------------
    // Global
    //-------------------------------------------------------------------------
    logic                rst_n;          // Active-low reset (TB controls)

    //-------------------------------------------------------------------------
    // Master ports — driven by TB Driver, observed by Monitor
    // Packed as [master*W +: W] to match the DUT port list.
    //-------------------------------------------------------------------------
    logic [N-1:0]        m_HSEL;        // Per-master select / request
    logic [N-1:0]        m_HWRITE;      // Per-master direction (1=write)
    logic [N*2-1:0]      m_HTRANS;      // 2 bits per master — transfer type
    logic [N*3-1:0]      m_HSIZE;       // 3 bits per master — transfer size
    logic [N*4-1:0]      m_HPROT;       // 4 bits per master — protection
    logic [N*A-1:0]      m_HADDR;       // A bits per master — address
    logic [N*D-1:0]      m_HWDATA;      // D bits per master — write data

    // DUT outputs to masters — captured by Monitor
    logic [N*D-1:0]      m_HRDATA;      // Broadcast read data (all masters)
    logic [N-1:0]        m_HREADY;      // Per-master ready

    //-------------------------------------------------------------------------
    // Slave port
    //   DUT drives: s_HSEL, s_HWRITE, s_HTRANS, s_HSIZE, s_HPROT, s_HADDR, s_HWDATA
    //   TB drives:  s_HRDATA, s_HREADY  (TB models the downstream slave)
    //-------------------------------------------------------------------------
    logic                s_HSEL;        // DUT output → captured by monitor
    logic                s_HWRITE;
    logic [  1:0]        s_HTRANS;
    logic [  2:0]        s_HSIZE;
    logic [  3:0]        s_HPROT;
    logic [A-1:0]        s_HADDR;
    logic [D-1:0]        s_HWDATA;

    logic [D-1:0]        s_HRDATA;      // TB drives — slave read data response
    logic                s_HREADY;      // TB drives — slave ready/stall

    //-------------------------------------------------------------------------
    // Helper functions: per-master field accessors
    //-------------------------------------------------------------------------

    // Retrieve the HADDR of a specific master
    function automatic logic [A-1:0] get_haddr(input int unsigned master_id);
        return m_HADDR[master_id*A +: A];
    endfunction

    // Retrieve the HWDATA of a specific master
    function automatic logic [D-1:0] get_hwdata(input int unsigned master_id);
        return m_HWDATA[master_id*D +: D];
    endfunction

    // set all fields for a specific master
    task set_master(
        input int unsigned master_id,
        input logic        hsel,
        input logic        hwrite,
        input logic [1:0]  htrans,
        input logic [2:0]  hsize,
        input logic [3:0]  hprot,
        input logic [A-1:0] haddr,
        input logic [D-1:0] hwdata
    );
    begin
        m_HSEL  [master_id]         = hsel;
        m_HWRITE[master_id]         = hwrite;
        m_HTRANS[master_id*2 +: 2]  = htrans;
        m_HSIZE [master_id*3 +: 3]  = hsize;
        m_HPROT [master_id*4 +: 4]  = hprot;
        m_HADDR [master_id*A +: A]  = haddr;
        m_HWDATA[master_id*D +: D]  = hwdata;
    end
    endtask : set_master

    // Deassert all signals for a specific master (HTRANS=IDLE)
    task idle_master(input int unsigned master_id);
    begin
        m_HSEL  [master_id]         = 1'b0;
        m_HWRITE[master_id]         = 1'b0;
        m_HTRANS[master_id*2 +: 2]  = 2'b00;
        m_HSIZE [master_id*3 +: 3]  = 3'b010;
        m_HPROT [master_id*4 +: 4]  = 4'b0011;
        m_HADDR [master_id*A +: A]  = '0;
        m_HWDATA[master_id*D +: D]  = '0;
    end
    endtask : idle_master

    // Initialize all masters and slave-response to safe quiescent values
    task initialize;
        integer i;
    begin
        rst_n     = 1'b0;
        s_HRDATA = '0;
        s_HREADY = 1'b1;
        for (i = 0; i < N; i++) begin
            idle_master(i);
        end
    end
    endtask : initialize

endinterface : ahb_arbiter_interface
