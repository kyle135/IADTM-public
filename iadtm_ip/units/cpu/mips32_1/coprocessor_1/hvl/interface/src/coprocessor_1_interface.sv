//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_interface
// Description:  UVM Interface for coprocessor_1 verification.
//---------------------------------------------------------------------------
`timescale 1ns/1ns
interface coprocessor_1_interface
#(  //----------------------------------//-----------------------------------------
    // Parameters                       // Description(s)
    //----------------------------------//-----------------------------------------
    parameter integer D = 32,           // Data width in bits
    parameter integer O = 5             // Address width in bits
)  (//----------------------------------//-----------------------------------------
    input  wire       i_clk               // Core Clock
);

    //-------------------------------------------------------------------------
    // Local Variables
    //-------------------------------------------------------------------------
    logic         i_rst_n;
    // FPR interface inputs
    logic         cp1_en;
    logic         cp1_we;
    logic [O-1:0] cp1_addr;
    logic [D-1:0] cp1_wdata;
    // FPR interface outputs
    logic [D-1:0] cp1_rdata;
    logic         cp1_ready;
    logic         cp1_usable;
    // Control-register interface inputs
    logic         cp1_ctrl_we;
    logic [O-1:0] cp1_ctrl_addr;
    logic [D-1:0] cp1_ctrl_wdata;
    // Control-register interface outputs
    logic [D-1:0] cp1_ctrl_rdata;

    //-------------------------------------------------------------------------
    // Interface Tasks
    //-------------------------------------------------------------------------
    task drive_inputs;
    input logic         i_cp1_en;
    input logic         i_cp1_we;
    input logic [O-1:0] i_cp1_addr;
    input logic [D-1:0] i_cp1_wdata;
    input logic         i_cp1_ctrl_we;
    input logic [O-1:0] i_cp1_ctrl_addr;
    input logic [D-1:0] i_cp1_ctrl_wdata;
    begin
        cp1_en        = i_cp1_en;
        cp1_we        = i_cp1_we;
        cp1_addr      = i_cp1_addr;
        cp1_wdata     = i_cp1_wdata;
        cp1_ctrl_we   = i_cp1_ctrl_we;
        cp1_ctrl_addr = i_cp1_ctrl_addr;
        cp1_ctrl_wdata = i_cp1_ctrl_wdata;
    end
    endtask : drive_inputs

    task capture_inputs;
    output logic         o_cp1_en;
    output logic         o_cp1_we;
    output logic [O-1:0] o_cp1_addr;
    output logic [D-1:0] o_cp1_wdata;
    output logic         o_cp1_ctrl_we;
    output logic [O-1:0] o_cp1_ctrl_addr;
    output logic [D-1:0] o_cp1_ctrl_wdata;
    begin
        #1ns;
        o_cp1_en        = cp1_en;
        o_cp1_we        = cp1_we;
        o_cp1_addr      = cp1_addr;
        o_cp1_wdata     = cp1_wdata;
        o_cp1_ctrl_we   = cp1_ctrl_we;
        o_cp1_ctrl_addr = cp1_ctrl_addr;
        o_cp1_ctrl_wdata = cp1_ctrl_wdata;
    end
    endtask : capture_inputs

    task capture_outputs;
    output logic [D-1:0] o_cp1_rdata;
    output logic         o_cp1_ready;
    output logic         o_cp1_usable;
    output logic [D-1:0] o_cp1_ctrl_rdata;
    begin
        #1ns;
        o_cp1_rdata      = cp1_rdata;
        o_cp1_ready      = cp1_ready;
        o_cp1_usable     = cp1_usable;
        o_cp1_ctrl_rdata = cp1_ctrl_rdata;
    end
    endtask : capture_outputs

endinterface : coprocessor_1_interface
