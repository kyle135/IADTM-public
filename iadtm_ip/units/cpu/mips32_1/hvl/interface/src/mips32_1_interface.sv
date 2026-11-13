//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_interface
// Description:  UVM Interface for mips32_1 top-level verification.
//               Mirrors all top-level DUT ports (AHB-Lite instruction and
//               data bus interfaces).
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
interface mips32_1_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D = 32,           // Data path width in bits
    parameter integer A = 32            // Address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       i_clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Global
    //-------------------------------------------------------------------------
    logic         i_rst_n;                 // Active-Low Reset
    logic [  5:0] hw_irq;                 // Hardware interrupt inputs to DUT

    //-------------------------------------------------------------------------
    // AHB-Lite instruction Interface (CPU is master, TB is slave)
    //-------------------------------------------------------------------------
    logic         i_HSEL;               // AHB Select          (DUT output)
    logic         i_HWRITE;             // AHB Write Enable    (DUT output)
    logic [  1:0] i_HTRANS;             // AHB Transfer Type   (DUT output)
    logic [  2:0] i_HSIZE;              // AHB Burst Size      (DUT output)
    logic [  3:0] i_HPROT;              // AHB Protection      (DUT output)
    logic [A-1:0] i_HADDR;              // AHB Address         (DUT output)
    logic [D-1:0] i_HWDATA;             // AHB Write Data      (DUT output)
    logic [D-1:0] i_HRDATA;             // AHB Read Data       (TB drives)
    logic         i_HREADY;             // AHB Ready           (TB drives)

    //-------------------------------------------------------------------------
    // AHB-Lite Data Memory Interface (CPU is master, TB is slave)
    //-------------------------------------------------------------------------
    logic         d_HSEL;               // AHB Select          (DUT output)
    logic         d_HWRITE;             // AHB Write Enable    (DUT output)
    logic [  1:0] d_HTRANS;             // AHB Transfer Type   (DUT output)
    logic [  2:0] d_HSIZE;              // AHB Burst Size      (DUT output)
    logic [  3:0] d_HPROT;              // AHB Protection      (DUT output)
    logic [A-1:0] d_HADDR;              // AHB Address         (DUT output)
    logic [D-1:0] d_HWDATA;             // AHB Write Data      (DUT output)
    logic [D-1:0] d_HRDATA;             // AHB Read Data       (TB drives)
    logic         d_HREADY;             // AHB Ready           (TB drives)

    //-------------------------------------------------------------------------
    // Architectural Writeback Observation (DUT output mirrored by TB)
    //-------------------------------------------------------------------------
    logic [  4:0] wb_c_adr;             // GPR write address
    logic [D-1:0] wb_c_dat;             // GPR write data
    logic         wb_c_val;             // GPR write enable

    //-------------------------------------------------------------------------
    // Commit and exception observation (TB registers these from DUT internals at
    // each clock edge; they describe the cycle that edge ended)
    //-------------------------------------------------------------------------
    logic         commit_valid;         // An instruction left EX without an exception
    logic [A-1:0] commit_pc;            // Its virtual PC
    logic [D-1:0] commit_instr;         // Its instruction word
    logic         commit_wb_val;        // It wrote a GPR (not $0) in that cycle
    logic [  4:0] commit_wb_adr;        //   which one
    logic [D-1:0] commit_wb_dat;        //   with this value
    logic         exc_valid;            // An exception was taken (not ERET)
    logic         eret_valid;           // An ERET returned to EPC
    logic [  4:0] exc_code;             // Cause.ExcCode
    logic [A-1:0] exc_epc;              // EPC written
    logic         exc_bd;               // Cause.BD written
    logic         exc_bad_vaddr_we;     // BadVAddr written
    logic [A-1:0] exc_bad_vaddr;        // BadVAddr value

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------

    // Drive AHB slave responses (instruction + data memory)
    task drive_imem_response;
    input logic [D-1:0] i_data;
    input logic         i_ready;
    begin
        i_HRDATA = i_data;
        i_HREADY = i_ready;
    end
    endtask : drive_imem_response

    task drive_dmem_response;
    input logic [D-1:0] d_data;
    input logic         d_ready;
    begin
        d_HRDATA = d_data;
        d_HREADY = d_ready;
    end
    endtask : drive_dmem_response

    // Capture instruction bus master outputs
    task capture_imem_request;
    output logic         o_HSEL;
    output logic         o_HWRITE;
    output logic [  1:0] o_HTRANS;
    output logic [  2:0] o_HSIZE;
    output logic [  3:0] o_HPROT;
    output logic [A-1:0] o_HADDR;
    output logic [D-1:0] o_HWDATA;
    begin
        #1ns;
        o_HSEL   = i_HSEL;
        o_HWRITE = i_HWRITE;
        o_HTRANS = i_HTRANS;
        o_HSIZE  = i_HSIZE;
        o_HPROT  = i_HPROT;
        o_HADDR  = i_HADDR;
        o_HWDATA = i_HWDATA;
    end
    endtask : capture_imem_request

    // Capture data bus master outputs
    task capture_dmem_request;
    output logic         o_HSEL;
    output logic         o_HWRITE;
    output logic [  1:0] o_HTRANS;
    output logic [  2:0] o_HSIZE;
    output logic [  3:0] o_HPROT;
    output logic [A-1:0] o_HADDR;
    output logic [D-1:0] o_HWDATA;
    begin
        #1ns;
        o_HSEL   = d_HSEL;
        o_HWRITE = d_HWRITE;
        o_HTRANS = d_HTRANS;
        o_HSIZE  = d_HSIZE;
        o_HPROT  = d_HPROT;
        o_HADDR  = d_HADDR;
        o_HWDATA = d_HWDATA;
    end
    endtask : capture_dmem_request

endinterface : mips32_1_interface
