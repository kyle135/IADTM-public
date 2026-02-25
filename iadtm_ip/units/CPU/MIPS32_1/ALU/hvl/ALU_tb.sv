//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`timescale 1ns / 1ps
module ALU_tb
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter integer D = 32,               // Data path width in bits
    parameter integer A = 32,               // Address width in bits
    parameter integer I = 16,               // Immediate field width in bits
    parameter integer T = 26,               // Target field width in bits
    parameter integer R = 32,               // Number of GPR Registers
    parameter integer O = $clog2(R)         // GPR Address width in bits
);
    import uvm_pkg::*;
    import MIPS32_1_hdl_pkg::*;
    import ALU_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Local TestBench Signals
    //-------------------------------------------------------------------------
    bit clk  = 1'b1;

    //-----------------------------------------------------------------------------------
    // UVM Test Bench Components
    //-----------------------------------------------------------------------------------
    ALU_Config    alu_cfg;                  // The ALU Configuration Object.
    ALU_Interface #(                        // Interface to connect DUT to UVM test
        .D(D), .A(A), .I(I), .T(T), .R(R), .O(O)
    ) alu_intf(clk);

    //-----------------------------------------------------------------------------------
    // Module Instantiation
    //-----------------------------------------------------------------------------------
    ALU
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Description(s)
        //-----------------------------------------//------------------------------------
        .D              ( D                ),      // Data path width in bits
        .A              ( A                ),      // Address width in bits
        .I              ( I                ),      // Immediate field width in bits
        .T              ( T                ),      // Target field width in bits
        .R              ( R                ),      // Number of GPR Registers
        .O              ( O                ))      // GPR Address width in bits
    u_ALU                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Description(s) 
        //-----------------------------------------//------------------------------------
        .clk                ( alu_intf.clk             ), // [I][1]   Core Clock
        .rstn               ( alu_intf.rstn            ), // [I][1]   Active-Low Reset
        //-----------------------------------------//------------------------------------
        // Instruction Decode                      // Direction, Size & Description(s)
        //-----------------------------------------//------------------------------------
        .rd_Instruction     ( alu_intf.rd_Instruction     ), // [I][D]   Instruction
        .rd_InstructionValid( alu_intf.rd_InstructionValid ), // [I][1]   Instruction Valid
        .rd_a_adr           ( alu_intf.rd_a_adr           ), // [I][O]   GPR A Address
        .rd_b_adr           ( alu_intf.rd_b_adr           ), // [I][O]   GPR B Address
        .rd_c_adr           ( alu_intf.rd_c_adr           ), // [I][O]   GPR Write Address
        .rd_Immediate       ( alu_intf.rd_Immediate       ), // [I][I]   Immediate value
        .rd_ProgramCounter  ( alu_intf.rd_ProgramCounter  ), // [I][A]   Program Counter
        .rd_Zero            ( alu_intf.rd_Zero            ), // [I][1]   Instruction is zero
        .rd_Jump            ( alu_intf.rd_Jump            ), // [I][1]   Jump instruction
        .rd_Target          ( alu_intf.rd_Target          ), // [I][T]   Target address
        .rd_Branch          ( alu_intf.rd_Branch          ), // [I][1]   Branch instruction
        //-----------------------------------------//------------------------------------
        // Register Data                           // Direction, Size & Description(s)
        //-----------------------------------------//------------------------------------
        .rd_a_dat           ( alu_intf.rd_a_dat           ), // [I][D]   GPR a read data
        .rd_b_dat           ( alu_intf.rd_b_dat           ), // [I][D]   GPR b read data
        .rd_c_dat           ( alu_intf.rd_c_dat           ), // [I][D]   GPR c read data
        .rd_h_dat           ( alu_intf.rd_h_dat           ), // [I][D]   SPR h read data
        .rd_l_dat           ( alu_intf.rd_l_dat           ), // [I][D]   SPR l read data
        //-----------------------------------------//------------------------------------
        // ALU Outputs                             // Direction, Size & Description(s) 
        //-----------------------------------------//------------------------------------
        .ex_c_adr           ( alu_intf.ex_c_adr           ), // [O][O]   GPR c write address
        .ex_c_dat           ( alu_intf.ex_c_dat           ), // [O][D]   GPR c write data
        .ex_c_val           ( alu_intf.ex_c_val           ), // [O][1]   GPR c write enable
        .ex_h_dat           ( alu_intf.ex_h_dat           ), // [O][D]   SPR h write data
        .ex_h_val           ( alu_intf.ex_h_val           ), // [O][1]   SPR h write enable
        .ex_l_dat           ( alu_intf.ex_l_dat           ), // [O][D]   SPR l write data
        .ex_l_val           ( alu_intf.ex_l_val           ), // [O][1]   SPR l write enable
        .ex_o_val           ( alu_intf.ex_o_val           ), // [O][1]   Overflow flag
        .ex_z_val           ( alu_intf.ex_z_val           ));// [O][1]   Zero flag

    //-----------------------------------------------------------------------------------
    // UVM Test Start
    //-----------------------------------------------------------------------------------
    initial forever  #5ns clk <= ~clk;
    initial begin
        // Reset the ALU
        alu_intf.rstn = 1'b0;
        #10ns;
        alu_intf.rstn = 1'b1;
    end

    initial begin
        // VCD Dumping                      //-------------------------------------------
        $dumpfile("ALU.vcd");               // VCD file name
        $dumpvars(0, ALU_tb);               // Dump all variables in ALU_tb
        $dumpon;                            // Turn on dumping
        // Initial Signals                  //-------------------------------------------
        clk = 1'b1;                         // Initialize clock
        // Create UVM Components            //
        alu_cfg = new ("alu_cfg");          // Create the configuration object
        uvm_config_db#(virtual ALU_Interface)::set(uvm_root::get( ), "*", "alu_intf", alu_intf );
        uvm_config_db#(ALU_Config)::set(uvm_root::get( ), "*", "alu_cfg", alu_cfg );
        // Start the test                   //-------------------------------------------
        run_test("ALU_Test");               // Start the ALU test

        #100ns;
        $finish();
    end

endmodule : ALU_tb
