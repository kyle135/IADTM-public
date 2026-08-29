//---------------------------------------------------------------------------------------
// File Name: ps1_cpu_coprocessor_2.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
// Project:   PS1 FPGA
// Description: PS1 Geometry Transformation Engine (GTE / COP2)
//      Fixed-point vector/matrix math coprocessor used to accelerate 3D
//      rotation/translation/projection, lighting, and colour calculations
//      (matrix/vector multiply-add, perspective transform, outer product,
//      interpolation, depth cueing, Z averaging for the ordering table).
//      Exposes the same 32-entry data and control register files that
//      MFC2/MTC2/CFC2/CTC2/LWC2/SWC2 address, plus a command port for COP2
//      opcodes (the GTE's own fixed-point instruction set, e.g. RTPS,
//      NCLIP, AVSZ3...). Intended to be instantiated alongside ps1_cpu and
//      wired to its COP2 port at the ps1 top level (see ps1.sv).
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cpu_coprocessor_2
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // CPU clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // COP2 register interface (from ps1_cpu)         //-----------------------------------
    //----------------------------------//-----------------------------------------------
    input  wire  [ 4:0] i_reg_adr,      // Register index (0-31)
    input  wire         i_cn,           // 0 = data register file, 1 = control register file
    input  wire         i_wr,           // Register write strobe (MTC2/CTC2/LWC2 write)
    input  wire         i_rd,           // Register read strobe (MFC2/CFC2/SWC2 read)
    input  wire  [31:0] i_wdat,         // Write data
    output logic [31:0] o_rdat,         // Read data
    //----------------------------------//-----------------------------------------------
    // COP2 command interface           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [24:0] i_cmd,          // GTE command opcode field (COP2 imm25)
    input  wire         i_cmd_valid,    // Command issue strobe
    output wire          o_busy         // GTE executing a command
);

endmodule : ps1_cpu_coprocessor_2
`default_nettype wire
