//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  MIPS32_1_tb
// Description:  UVM Testbench for MIPS32_1 top-level CPU verification.
//               Instantiates the DUT and connects:
//                 - MIPS32_1_Interface (active — AHB bus stimulus & monitoring)
//                 - ALU_Interface (passive — observe ALU internals)
//                 - ProgramCounter_Interface (passive — observe PC internals)
//                 - InstructionDecoder_Interface (passive — observe ID internals)
//                 - Registers_Interface (passive — observe register file internals)
//               All sub-module interfaces are connected via continuous assignments
//               to the DUT's internal signals using hierarchical references.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
module MIPS32_1_tb;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import MIPS32_1_hdl_pkg::*;
    import MIPS32_1_hvl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;
    localparam int I = 16;
    localparam int T = 26;
    localparam int R = 32;
    localparam int O = $clog2(R);

    //-------------------------------------------------------------------------
    // Clock Generation
    //-------------------------------------------------------------------------
    bit clk;
    initial forever #5 clk = ~clk;

    //=========================================================================
    // Interface Instantiations
    //=========================================================================

    //-------------------------------------------------------------------------
    // Top-level MIPS32_1 Interface (ACTIVE — drives AHB slave responses)
    //-------------------------------------------------------------------------
    MIPS32_1_Interface #(
        .D ( D ),
        .A ( A )
    ) mips_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // ALU Passive Interface (observes ALU input/output signals)
    //-------------------------------------------------------------------------
    ALU_Interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) alu_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // ProgramCounter Passive Interface (observes PC signals)
    //-------------------------------------------------------------------------
    ProgramCounter_Interface #(
        .A ( A )
    ) pc_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // InstructionDecoder Passive Interface (observes ID pipeline signals)
    //-------------------------------------------------------------------------
    InstructionDecoder_Interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) idec_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // Registers Passive Interface (observes register file signals)
    //-------------------------------------------------------------------------
    Registers_Interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) reg_intf (
        .clk ( clk )
    );

    //=========================================================================
    // DUT Instantiation
    //=========================================================================
    MIPS32_1
    #(  .A ( A ),
        .D ( D ),
        .I ( I ),
        .R ( R ),
        .O ( O )
    ) u_DUT (
        //---------------------------------------------------------------------
        // Global Signals
        //---------------------------------------------------------------------
        .clk                ( clk                   ),
        .rstn               ( mips_intf.rstn        ),
        //---------------------------------------------------------------------
        // AHB-Lite Instruction Interface
        //---------------------------------------------------------------------
        .i_HSEL             ( mips_intf.i_HSEL      ),
        .i_HWRITE           ( mips_intf.i_HWRITE    ),
        .i_HTRANS           ( mips_intf.i_HTRANS    ),
        .i_HSIZE            ( mips_intf.i_HSIZE     ),
        .i_HPROT            ( mips_intf.i_HPROT     ),
        .i_HADDR            ( mips_intf.i_HADDR     ),
        .i_HWDATA           ( mips_intf.i_HWDATA    ),
        .i_HRDATA           ( mips_intf.i_HRDATA    ),
        .i_HREADY           ( mips_intf.i_HREADY    ),
        //---------------------------------------------------------------------
        // AHB-Lite Data Memory Interface
        //---------------------------------------------------------------------
        .d_HSEL             ( mips_intf.d_HSEL      ),
        .d_HWRITE           ( mips_intf.d_HWRITE    ),
        .d_HTRANS           ( mips_intf.d_HTRANS    ),
        .d_HSIZE            ( mips_intf.d_HSIZE     ),
        .d_HPROT            ( mips_intf.d_HPROT     ),
        .d_HADDR            ( mips_intf.d_HADDR     ),
        .d_HWDATA           ( mips_intf.d_HWDATA    ),
        .d_HRDATA           ( mips_intf.d_HRDATA    ),
        .d_HREADY           ( mips_intf.d_HREADY    )
    );

    //=========================================================================
    // Passive Interface Connections — ALU
    // Connects ALU_Interface signals to DUT internal ALU signals via
    // hierarchical references. Only the Monitor reads these (passive mode).
    //=========================================================================
    assign alu_intf.rstn                = mips_intf.rstn;
    // ALU Inputs (from RD stage → ALU)
    assign alu_intf.rd_Instruction      = u_DUT.rd_Instruction;
    assign alu_intf.rd_InstructionValid = u_DUT.rd_InstructionValid;
    assign alu_intf.rd_a_adr            = u_DUT.rd_a_adr;
    assign alu_intf.rd_b_adr            = u_DUT.rd_b_adr;
    assign alu_intf.rd_c_adr            = u_DUT.rd_c_adr;
    assign alu_intf.rd_Immediate        = u_DUT.rd_Immediate;
    assign alu_intf.rd_ProgramCounter   = u_DUT.rd_ProgramCounter;
    assign alu_intf.rd_Zero             = u_DUT.rd_Zero;
    assign alu_intf.rd_Jump             = u_DUT.rd_Jump;
    assign alu_intf.rd_Target           = u_DUT.rd_Target;
    assign alu_intf.rd_Branch           = u_DUT.rd_Branch;
    assign alu_intf.rd_a_dat            = u_DUT.rd_a_dat;
    assign alu_intf.rd_b_dat            = u_DUT.rd_b_dat;
    assign alu_intf.rd_c_dat            = u_DUT.rd_c_dat;
    assign alu_intf.rd_h_dat            = u_DUT.rd_h_dat;
    assign alu_intf.rd_l_dat            = u_DUT.rd_l_dat;
    // ALU Outputs (EX stage results)
    assign alu_intf.ex_c_adr            = u_DUT.ex_c_adr;
    assign alu_intf.ex_c_dat            = u_DUT.ex_c_dat;
    assign alu_intf.ex_c_val            = u_DUT.ex_c_val;
    assign alu_intf.ex_h_dat            = u_DUT.ex_h_dat;
    assign alu_intf.ex_h_val            = u_DUT.ex_h_val;
    assign alu_intf.ex_l_dat            = u_DUT.ex_l_dat;
    assign alu_intf.ex_l_val            = u_DUT.ex_l_val;
    assign alu_intf.ex_o_val            = u_DUT.ex_o_val;
    assign alu_intf.ex_z_val            = u_DUT.ex_z_val;

    //=========================================================================
    // Passive Interface Connections — ProgramCounter
    // Connects ProgramCounter_Interface signals to DUT internal PC signals.
    //=========================================================================
    assign pc_intf.rstn                 = mips_intf.rstn;
    // PC Inputs (control signals from RD stage)
    assign pc_intf.Instruction          = u_DUT.rd_Instruction;
    assign pc_intf.Zero                 = 1'b0;  // Matches DUT stub (TODO: branch comparator)
    assign pc_intf.Jump                 = u_DUT.rd_Jump;
    assign pc_intf.Branch               = u_DUT.rd_Branch;
    assign pc_intf.JumpTarget           = u_DUT.rd_a_dat;  // GPR[rs] for JR/JALR
    // PC Output
    assign pc_intf.ProgramCounter       = u_DUT.if_ProgramCounter;

    //=========================================================================
    // Passive Interface Connections — InstructionDecoder
    // Connects InstructionDecoder_Interface to DUT internal ID pipeline signals.
    //=========================================================================
    assign idec_intf.rstn               = mips_intf.rstn;
    // Pipeline Control
    assign idec_intf.if_Stall           = u_DUT.if_Stall;
    assign idec_intf.if_Flush           = u_DUT.if_Flush;
    assign idec_intf.rd_Stall           = u_DUT.rd_Stall;
    assign idec_intf.rd_Flush           = u_DUT.rd_Flush;
    // IF Stage Inputs
    assign idec_intf.if_Instruction     = u_DUT.if_Instruction;
    assign idec_intf.if_InstructionValid= u_DUT.if_InstructionValid;
    assign idec_intf.if_ProgramCounter  = u_DUT.if_ProgramCounter;
    // ID Stage Decoded Outputs
    assign idec_intf.id_Instruction     = u_DUT.id_Instruction;
    assign idec_intf.id_InstructionValid= u_DUT.id_InstructionValid;
    assign idec_intf.id_a_adr           = u_DUT.id_a_adr;
    assign idec_intf.id_b_adr           = u_DUT.id_b_adr;
    assign idec_intf.id_c_adr           = u_DUT.id_c_adr;
    assign idec_intf.id_Immediate       = u_DUT.id_Immediate;
    assign idec_intf.id_ProgramCounter  = u_DUT.id_ProgramCounter;
    assign idec_intf.id_Zero            = u_DUT.id_Zero;
    assign idec_intf.id_Jump            = u_DUT.id_Jump;
    assign idec_intf.id_Target          = u_DUT.id_Target;
    assign idec_intf.id_Branch          = u_DUT.id_Branch;

    //=========================================================================
    // Passive Interface Connections — Registers
    // Connects Registers_Interface to DUT internal register file signals.
    //=========================================================================
    assign reg_intf.rstn                = mips_intf.rstn;
    // Pipeline Control (Registers outputs: id_Stall/id_Flush → DUT: rd_Stall/rd_Flush)
    assign reg_intf.id_Stall            = u_DUT.rd_Stall;
    assign reg_intf.id_Flush            = u_DUT.rd_Flush;
    // Pipeline Control (Registers inputs: rd_Stall/rd_Flush ← DUT: ex_Stall/ex_Flush)
    assign reg_intf.rd_Stall            = u_DUT.ex_Stall;
    assign reg_intf.rd_Flush            = u_DUT.ex_Flush;
    // Decoded Instruction Inputs (from InstructionDecoder → Registers)
    assign reg_intf.id_Instruction      = u_DUT.id_Instruction;
    assign reg_intf.id_InstructionValid = u_DUT.id_InstructionValid;
    assign reg_intf.id_a_adr            = u_DUT.id_a_adr;
    assign reg_intf.id_b_adr            = u_DUT.id_b_adr;
    assign reg_intf.id_c_adr            = u_DUT.id_c_adr;
    assign reg_intf.id_Immediate        = u_DUT.id_Immediate;
    assign reg_intf.id_ProgramCounter   = u_DUT.id_ProgramCounter;
    assign reg_intf.id_Zero             = u_DUT.id_Zero;
    assign reg_intf.id_Jump             = u_DUT.id_Jump;
    assign reg_intf.id_Target           = u_DUT.id_Target;
    assign reg_intf.id_Branch           = u_DUT.id_Branch;
    // Pipeline Register Outputs (Registers → RD stage)
    assign reg_intf.rd_Instruction      = u_DUT.rd_Instruction;
    assign reg_intf.rd_InstructionValid = u_DUT.rd_InstructionValid;
    assign reg_intf.rd_a_adr            = u_DUT.rd_a_adr;
    assign reg_intf.rd_b_adr            = u_DUT.rd_b_adr;
    assign reg_intf.rd_c_adr            = u_DUT.rd_c_adr;
    assign reg_intf.rd_Immediate        = u_DUT.rd_Immediate;
    assign reg_intf.rd_ProgramCounter   = u_DUT.rd_ProgramCounter;
    assign reg_intf.rd_Zero             = u_DUT.rd_Zero;
    assign reg_intf.rd_Jump             = u_DUT.rd_Jump;
    assign reg_intf.rd_Target           = u_DUT.rd_Target;
    assign reg_intf.rd_Branch           = u_DUT.rd_Branch;
    // Register Read Data Outputs
    assign reg_intf.rd_a_dat            = u_DUT.rd_a_dat;
    assign reg_intf.rd_b_dat            = u_DUT.rd_b_dat;
    assign reg_intf.rd_c_dat            = u_DUT.rd_c_dat;
    assign reg_intf.rd_h_dat            = u_DUT.rd_h_dat;
    assign reg_intf.rd_l_dat            = u_DUT.rd_l_dat;
    // Write-Back Inputs (EX/WB stage → Registers)
    assign reg_intf.wb_c_adr            = u_DUT.wb_c_adr;
    assign reg_intf.wb_c_dat            = u_DUT.wb_c_dat;
    assign reg_intf.wb_c_val            = u_DUT.wb_c_val;
    assign reg_intf.wb_c_sel            = u_DUT.wb_c_sel;
    assign reg_intf.wb_h_dat            = u_DUT.wb_h_dat;
    assign reg_intf.wb_h_val            = u_DUT.wb_h_val;
    assign reg_intf.wb_l_dat            = u_DUT.wb_l_dat;
    assign reg_intf.wb_l_val            = u_DUT.wb_l_val;

    //=========================================================================
    // Reset Generation
    //=========================================================================
    initial begin
        mips_intf.rstn = 1'b0;
        repeat(20) @(posedge clk);
        mips_intf.rstn = 1'b1;
    end

    //=========================================================================
    // UVM Configuration and Test Launch
    //=========================================================================
    initial begin : UVM_LAUNCH
        //---------------------------------------------------------------------
        // Waveform Dump
        //---------------------------------------------------------------------
        $dumpfile("MIPS32_1.vcd");
        $dumpvars(0, MIPS32_1_tb);
        $dumpon;

        //---------------------------------------------------------------------
        // Set Virtual Interfaces in config_db
        //---------------------------------------------------------------------
        // Top-level active interface
        uvm_config_db#(virtual MIPS32_1_Interface)::set(
            null, "*", "mips_intf", mips_intf);
        // Passive sub-module interfaces
        uvm_config_db#(virtual ALU_Interface)::set(
            null, "*", "alu_intf", alu_intf);
        uvm_config_db#(virtual ProgramCounter_Interface)::set(
            null, "*", "pc_intf", pc_intf);
        uvm_config_db#(virtual InstructionDecoder_Interface)::set(
            null, "*", "id_intf", idec_intf);
        uvm_config_db#(virtual Registers_Interface)::set(
            null, "*", "reg_intf", reg_intf);

        //---------------------------------------------------------------------
        // Launch UVM Test
        //---------------------------------------------------------------------
        run_test("MIPS32_1_Test");
    end : UVM_LAUNCH

endmodule : MIPS32_1_tb

