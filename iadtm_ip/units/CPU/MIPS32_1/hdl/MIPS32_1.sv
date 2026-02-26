//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International 
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     MIPS32_1
// Description:     Top-Level for MIPS 32-bit CPU
// Dependencies:
//---------------------------------------------------------------------------------------
`default_nettype none 
module MIPS32_1
#(  //---------------------------------//------------------------------------------------
    // Parameter(s)                    // Description(s)
    //---------------------------------//------------------------------------------------
    parameter int       A = 32,        // Bit-Width of Address bus
    parameter int       D = 32,        // Bit-Width of Data busses
    parameter int       I = 16,        // Bit-Width of Immediate field
    parameter int       T = 26,        // Bit-Width of Target field
    parameter int       R = 32,        // General Purpose Register Count (removable param)
    parameter int       O = $clog2(R)  // Register Address bus width in bits.
)  (//---------------------------------//------------------------------------------------
    // Global Signals                  // Description(s)
    //---------------------------------//------------------------------------------------
    input  wire         clk,           // Core Clock
    input  wire         rstn,          // Asynchronous Reset, Synchronous Set (Active-Low)
    // --------------------------------//------------------------------------------------
    // AHB-Lite Instruction Interface  // Descriptions(s)
    // --------------------------------//------------------------------------------------
    output wire         i_HSEL,        // AHB Select
    output wire         i_HWRITE,      // AHB Write Enable
    output wire [  1:0] i_HTRANS,      // AHB Transfer Type
    output wire [  2:0] i_HSIZE,       // AHB Burst Size
    output wire [  3:0] i_HPROT,       // AHB Protection
    output wire [A-1:0] i_HADDR,       // AHB Address
    output wire [D-1:0] i_HWDATA,      // AHB Write Data
    input  wire [D-1:0] i_HRDATA,      // AHB Read Data
    input  wire         i_HREADY,      // AHB Ready
    //---------------------------------//------------------------------------------------
    // AHB-Lite Data Memory Interface  // Description(s)
    //---------------------------------//------------------------------------------------
    output wire         d_HSEL,        // AHB Select
    output wire         d_HWRITE,      // AHB Write Enable
    output wire [  1:0] d_HTRANS,      // AHB Transfer Type
    output wire [  2:0] d_HSIZE,       // AHB Burst Size
    output wire [  3:0] d_HPROT,       // AHB Protection
    output wire [A-1:0] d_HADDR,       // AHB Address
    output wire [D-1:0] d_HWDATA,      // AHB Write Data
    input  wire [D-1:0] d_HRDATA,      // AHB Read Data
    input  wire         d_HREADY       // AHB Ready
);

    //-----------------------------------------------------------------------------------
    // Local net declarations
    //-----------------------------------------------------------------------------------
    // Pipeline Control                //------------------------------------------------
    wire          if_Stall;            // Instruction Fetch Pipeline Stall
    wire          if_Flush;            // Instruction Fetch Pipeline Flush
    wire          rd_Stall;            // Register Data Phase Stall
    wire          rd_Flush;            // Register Data Phase Flush
    wire          ex_Stall;            // EX Stage Stall (driven by hazard/memory logic)
    wire          ex_Flush;            // EX Stage Flush (driven by hazard/branch logic)
    // Instruction Memory              //------------------------------------------------
    wire          if_InstructionValid; // Instruction Valid
    wire [D-1:0]  if_Instruction;      // Instruction
    // Program Counter                 //------------------------------------------------
    wire [ A-1:0] if_ProgramCounter;   // Program Counter
    // Instruction Decoder             //------------------------------------------------
    wire [D-1:0] id_Instruction;       // Instruction
    wire         id_InstructionValid;  // Instruction Valid
    wire [O-1:0] id_a_adr;             // GPR A Address
    wire [O-1:0] id_b_adr;             // GPR B Address
    wire [O-1:0] id_c_adr;             // GPR C Address
    wire [I-1:0] id_Immediate;         // Immediate Value
    wire [A-1:0] id_ProgramCounter;    // Program Counter
    wire         id_Zero;              // Zero Flag
    wire         id_Jump;              // Jump Flag
    wire [T-1:0] id_Target;            // Target address for jumps
    wire         id_Branch;            // Branch Flag      
    //---------------------------------//------------------------------------------------
    // Current                         // Description(s)
    //---------------------------------//------------------------------------------------
    wire [D-1:0] rd_Instruction;       // Instruction
    wire         rd_InstructionValid;  // Instruction Valid
    wire [O-1:0] rd_a_adr;             // GPR A Address
    wire [O-1:0] rd_b_adr;             // GPR B Address
    wire [O-1:0] rd_c_adr;             // GPR C Address
    wire [I-1:0] rd_Immediate;         // Immediate Value
    wire [A-1:0] rd_ProgramCounter;    // Program Counter
    wire         rd_Zero;              // Zero Flag
    wire         rd_Jump;              // Jump Flag
    wire [T-1:0] rd_Target;            // Target address for jumps
    wire         rd_Branch;            // Branch Flag      
    wire [D-1:0] rd_a_dat;             // First ALU operand
    wire [D-1:0] rd_b_dat;             // Second ALU Operand
    wire [D-1:0] rd_c_dat;             // Third ALU Operand
    wire [D-1:0] rd_h_dat;             // Register Hi
    wire [D-1:0] rd_l_dat;             // Register Lo
    // Execute Stage                   //------------------------------------------------
    wire [O-1:0] ex_c_adr;             // GPR c register write back address.
    wire [D-1:0] ex_c_dat;             // GPR c register write back data.
    wire         ex_c_val;             // GPR c register write back enable.
    wire [D-1:0] ex_h_dat;             // GPR h register write back data.
    wire         ex_h_val;             // GPR h register write back enable.
    wire [D-1:0] ex_l_dat;             // GPR l register write back data
    wire         ex_l_val;             // GPR l register write back enable
    wire         ex_o_val;             // GPR OverFlow flag
    wire         ex_z_val;             // GPR Zero flag
    // Memory Stage                    //------------------------------------------------
    wire [  5:0] MemoryOpCode;         // Instruction opcode for memory unit
    wire [A-1:0] MemoryAddress;        // Memory Address
    wire [D-1:0] MemoryWriteData;      // Memory Write Data (GPR[rt])
    wire [D-1:0] MemoryRegData;        // Current register value for LWL/LWR merge
    wire         MemoryRead;           // Memory Read Enable
    wire         MemoryWrite;          // Memory Write Enable
    wire [D-1:0] MemoryReadData;       // Memory Read Data
    wire         MemoryStall;          // Memory Stall Signal
    wire         MemoryAlignFault;     // Alignment exception
    wire         MemorySCFail;         // Store-Conditional failure
    // Write Back Stage                //------------------------------------------------
    wire [O-1:0] wb_c_adr;             // Next GPR C Register Address
    wire [D-1:0] wb_c_dat;             // Next GPR C Register Data
    wire         wb_c_val;             // Next GPR C Register Write Enable
    wire [  3:0] wb_c_sel;             // Byte Selects for register writes.
    wire [D-1:0] wb_h_dat;             // Special Purpose Register Hi Data
    wire         wb_h_val;             // Special Purpose Register Hi Valid
    wire [D-1:0] wb_l_dat;             // Special Purpose Register Lo Data
    wire         wb_l_val;             // Special Purpose Register Lo Valid

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // TODO: Memory interface — currently stubbed; requires ALU load/store support.
    //       Once the ALU emits ex_MemoryAddress (base+offset), ex_MemoryWriteData
    //       (GPR[rt]), and ex_MemoryRead/Write, connect them here.
    assign MemoryOpCode    = 6'b0;             // Needs: rd_Instruction[`OP_LOC] piped through EX
    assign MemoryAddress   = {A{1'b0}};        // Needs: ALU output (base + sign_ext(offset))
    assign MemoryWriteData = {D{1'b0}};        // Needs: GPR[rt] piped through EX
    assign MemoryRegData   = {D{1'b0}};        // Needs: GPR[rt] for LWL/LWR merge
    assign MemoryRead      = 1'b0;             // Needs: decoded from opcode in EX stage
    assign MemoryWrite     = 1'b0;             // Needs: decoded from opcode in EX stage

    // TODO: WriteBack bypass — ALU results feed directly to register file until
    //       a proper WriteBack stage (with MemToReg mux) is implemented.
    assign wb_c_adr = ex_c_adr;
    assign wb_c_dat = ex_c_dat;
    assign wb_c_val = ex_c_val;
    assign wb_c_sel = 4'hF;
    assign wb_h_dat = ex_h_dat;
    assign wb_h_val = ex_h_val;
    assign wb_l_dat = ex_l_dat;
    assign wb_l_val = ex_l_val;

    // TODO: EX stage stall/flush — currently stubbed; implement hazard detection
    assign ex_Stall = 1'b0;
    assign ex_Flush = 1'b0;

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------
    InstructionMemory
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Description(s)
        //------------------------------------------//-----------------------------------
        .A                  ( A                  ), // Address width in bits
        .D                  ( D                  )) // Data width in bits
    u_InstructionMemory                             //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, Size & Description(s) 
        //------------------------------------------//-----------------------------------
        .clk                ( clk                ), // [I][1] Core Clock
        .rstn               ( rstn               ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //------------------------------------------//-----------------------------------
        // Pipeline Control                         // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .Stall              ( if_Stall           ), // [I][1] Stall the IF/ID Pipeline Register
        .Flush              ( if_Flush           ), // [I][1] Flush the IF/ID Pipeline Register
        .ProgramCounter     ( if_ProgramCounter  ), // [I][A] Instruction Address
        //------------------------------------------//-----------------------------------
        // AHB-Lite Instruction Interface           // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .HSEL               ( i_HSEL             ), // [O][1] AHB Select
        .HWRITE             ( i_HWRITE           ), // [O][1] AHB Write Enable
        .HTRANS             ( i_HTRANS           ), // [O][2] AHB Transfer Type
        .HSIZE              ( i_HSIZE            ), // [O][3] AHB Burst Size
        .HPROT              ( i_HPROT            ), // [O][4] AHB Protection
        .HADDR              ( i_HADDR            ), // [O][A] AHB Address
        .HWDATA             ( i_HWDATA           ), // [O][D] AHB Write Data
        .HRDATA             ( i_HRDATA           ), // [I][D] AHB Read Data
        .HREADY             ( i_HREADY           ), // [I][1] AHB Ready
        //------------------------------------------//-----------------------------------
        // Outputs                                  // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .InstructionValid   ( if_InstructionValid), // [O][1] Instruction Valid
        .Instruction        ( if_Instruction     ));// [O][D] Instruction

    ProgramCounter
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Description(s)
        //------------------------------------------//-----------------------------------
        .A                  ( A                  )) // Address width in bits
    u_ProgramCounter                                //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .clk                ( clk                ), // [I][1] Core Clock
        .rstn               ( rstn               ), // [I][1] Asynchronous Reset, Active-Low
        //------------------------------------------//-----------------------------------
        // Control Signals                          // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .Instruction        ( rd_Instruction     ), // [I][A] RD-stage instruction (branch offset / jump target)
        .Zero               ( 1'b0              ), // [I][1] TODO: add branch comparator (rs==rt result)
        .Jump               ( rd_Jump            ), // [I][1] Jump Instruction Flag
        .Branch             ( rd_Branch          ), // [I][1] Branch Instruction Flag
        .JumpTarget         ( rd_a_dat           ), // [I][A] Register-based jump target (JR/JALR: GPR[rs])
        //------------------------------------------//-----------------------------------
        // Outputs                                  // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .ProgramCounter     ( if_ProgramCounter  ));// [O][A] Program Counter

    InstructionDecoder
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Description(s)
        //------------------------------------------//-----------------------------------
        .D                  ( D                  ), // Data path width in bits
        .A                  ( A                  ), // Address width in bits
        .I                  ( I                  ), // Immediate field width in bits
        .T                  ( T                  ), // Target field width in bits
        .R                  ( R                  ), // Number of GPR registers
        .O                  ( O                  )) // GPR address width in bits
    u_InstructionDecoder                            //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, Size & Description(s) 
        //------------------------------------------//-----------------------------------
        .clk                ( clk                ), // [I][1] Core Clock
        .rstn               ( rstn               ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //------------------------------------------//-----------------------------------
        // Pipeline Control                         // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .if_Stall           ( if_Stall           ), // [O][1] Stall the IF/ID Pipeline Register
        .if_Flush           ( if_Flush           ), // [O][1] Flush the IF/ID Pipeline Register
        .rd_Stall           ( rd_Stall           ), // [I][1] Stall the ID/RD Pipeline Register
        .rd_Flush           ( rd_Flush           ), // [I][1] Flush the ID/RD Pipeline Register
        //------------------------------------------//-----------------------------------
        // Inputs                                   // Direction, Size & Description(s) 
        //------------------------------------------//-----------------------------------
        .if_Instruction     ( if_Instruction     ), // [I][D] Instruction
        .if_InstructionValid( if_InstructionValid), // [I][1] Instruction Valid
        .if_ProgramCounter  ( if_ProgramCounter  ), // [I][A] Program Counter
        //------------------------------------------//-----------------------------------
        // Decoded Instruction Outputs              // Direction, Size & Description(s) 
        //------------------------------------------//-----------------------------------
        .id_Instruction     ( id_Instruction     ), // [O][D] Instruction
        .id_InstructionValid( id_InstructionValid), // [O][1] Instruction Valid
        .id_a_adr           ( id_a_adr           ), // [O][O] GPR A Address
        .id_b_adr           ( id_b_adr           ), // [O][O] GPR B Address
        .id_c_adr           ( id_c_adr           ), // [O][O] GPR C Address
        .id_Immediate       ( id_Immediate       ), // [O][I] Immediate Value
        .id_ProgramCounter  ( id_ProgramCounter  ), // [O][A] Program Counter
        .id_Zero            ( id_Zero            ), // [O][1] Zero Flag
        .id_Jump            ( id_Jump            ), // [O][1] Jump Flag
        .id_Target          ( id_Target          ), // [O][T] Target address for jumps
        .id_Branch          ( id_Branch          ));// [O][1] Branch Flag        

    Registers
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Description(s)
        //------------------------------------------//-----------------------------------
        .D                  ( D                  ), // Data path width in bits
        .A                  ( A                  ), // Address width in bits
        .I                  ( I                  ), // Immediate field width in bits
        .T                  ( T                  ), // Target field width in bits
        .R                  ( R                  ), // Number of GPR registers
        .O                  ( O                  )) // GPR address width in bits
    u_Registers                                     //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .clk                ( clk                ), // [I][1] Core Clock
        .rstn               ( rstn               ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //------------------------------------------//-----------------------------------
        // Pipeline Control                         // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .id_Stall           ( rd_Stall           ), // [O][1] Stall output to upstream (ID stage)
        .id_Flush           ( rd_Flush           ), // [O][1] Flush output to upstream (ID stage)
        .rd_Stall           ( ex_Stall           ), // [I][1] Stall from downstream (EX stage)
        .rd_Flush           ( ex_Flush           ), // [I][1] Flush from downstream (EX stage)
        //------------------------------------------//-----------------------------------
        // Decoded Instruction Inputs               // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .id_Instruction     ( id_Instruction     ), // [I][D] Instruction
        .id_InstructionValid( id_InstructionValid), // [I][1] Instruction Valid
        .id_a_adr           ( id_a_adr           ), // [I][O] GPR A Address
        .id_b_adr           ( id_b_adr           ), // [I][O] GPR B Address
        .id_c_adr           ( id_c_adr           ), // [I][O] GPR C Address
        .id_Immediate       ( id_Immediate       ), // [I][I] Immediate Value
        .id_ProgramCounter  ( id_ProgramCounter  ), // [I][A] Program Counter
        .id_Zero            ( id_Zero            ), // [I][1] Zero Flag
        .id_Jump            ( id_Jump            ), // [I][1] Jump Flag
        .id_Target          ( id_Target          ), // [I][T] Target address for jumps
        .id_Branch          ( id_Branch          ), // [I][1] Branch Flag        
        //------------------------------------------//-----------------------------------
        // Decoded Instruction Outputs              // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .rd_Instruction     ( rd_Instruction     ), // [O][D] Instruction
        .rd_InstructionValid( rd_InstructionValid), // [O][1] Instruction Valid
        .rd_Immediate       ( rd_Immediate       ), // [O][I] Immediate Value
        .rd_ProgramCounter  ( rd_ProgramCounter  ), // [O][A] Program Counter
        .rd_Zero            ( rd_Zero            ), // [O][1] Zero Flag
        .rd_Jump            ( rd_Jump            ), // [O][1] Jump Flag
        .rd_Target          ( rd_Target          ), // [O][T] Target address for jumps
        .rd_Branch          ( rd_Branch          ), // [O][1] Branch Flag                
        //------------------------------------------//------------------------------------------
        // Registers for Execute Stage              // Direction, Size & Description(s)
        //------------------------------------------//------------------------------------------
        .rd_a_adr           ( rd_a_adr           ), // [O][O] GPR A Address
        .rd_a_dat           ( rd_a_dat           ), // [O][D] First ALU operand
        .rd_b_adr           ( rd_b_adr           ), // [O][O] GPR B Address
        .rd_b_dat           ( rd_b_dat           ), // [O][D] Second ALU Operand
        .rd_c_adr           ( rd_c_adr           ), // [O][O] GPR C Address
        .rd_c_dat           ( rd_c_dat           ), // [O][D] Third ALU Operand
        .rd_h_dat           ( rd_h_dat           ), // [O][D] Register Hi
        .rd_l_dat           ( rd_l_dat           ), // [O][D] Register Lo
        //------------------------------------------//-----------------------------------
        // Registers for Write Back Stage           // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .wb_c_adr           ( wb_c_adr           ), // [I][O] Next GPR C Register Address
        .wb_c_dat           ( wb_c_dat           ), // [I][D] Next GPR C Register Data
        .wb_c_val           ( wb_c_val           ), // [I][1] Next GPR C Register Write Enable
        .wb_c_sel           ( wb_c_sel           ), // [I][4] Byte Selects for register writes.
        .wb_h_dat           ( wb_h_dat           ), // [I][D] General Purpose Register Hi Data
        .wb_h_val           ( wb_h_val           ), // [I][1] General Purpose Register Hi Valid
        .wb_l_dat           ( wb_l_dat           ), // [I][D] General Purpose Register Lo Data
        .wb_l_val           ( wb_l_val           ));// [I][1] General Purpose Register Lo Valid

    ALU
    #(  //------------------------------------------//-----------------------------------
        // Parameters                               // Description(s)
        //------------------------------------------//-----------------------------------
        .D                  ( D                  ), // Data path width in bits
        .A                  ( A                  ), // Address width in bits
        .I                  ( I                  ), // Immediate field width in bits
        .T                  ( T                  ), // Target field width in bits
        .R                  ( R                  ), // Number of GPR registers
        .O                  ( O                  )) // GPR address width in bits
    u_ALU                                           //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, Size & Description(s) 
        //------------------------------------------//-----------------------------------
        .clk                ( clk                ), // [I][1] Core Clock
        .rstn               ( rstn               ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //------------------------------------------//-----------------------------------
        // Decoded Instruction Inputs               // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .rd_Instruction     ( rd_Instruction     ), // [I][D] Instruction
        .rd_InstructionValid( rd_InstructionValid), // [I][1] Instruction Valid
        .rd_Immediate       ( rd_Immediate       ), // [I][I] Immediate Value
        .rd_ProgramCounter  ( rd_ProgramCounter  ), // [I][A] Program Counter
        .rd_Zero            ( rd_Zero            ), // [I][1] Zero Flag
        .rd_Jump            ( rd_Jump            ), // [I][1] Jump Flag
        .rd_Target          ( rd_Target          ), // [I][T] Target address for jumps
        .rd_Branch          ( rd_Branch          ), // [I][1] Branch Flag        
        //------------------------------------------//------------------------------------------
        // Registers for Execute Stage              // Direction, Size & Description(s)
        //------------------------------------------//------------------------------------------        
        .rd_a_adr           ( rd_a_adr           ), // [I][O] GPR A Address
        .rd_a_dat           ( rd_a_dat           ), // [I][D] Source register data
        .rd_b_adr           ( rd_b_adr           ), // [I][O] GPR B Address
        .rd_b_dat           ( rd_b_dat           ), // [I][D] Source register data
        .rd_c_adr           ( rd_c_adr           ), // [I][O] GPR C Address
        .rd_c_dat           ( rd_c_dat           ), // [I][D] Destination register data
        .rd_h_dat           ( rd_h_dat           ), // [I][D] General Purpose Register high data
        .rd_l_dat           ( rd_l_dat           ), // [I][D] General Purpose Register low data
        //------------------------------------------//-----------------------------------
        // Write Interface for GPR                  // Direction, Size & Description(s) 
        //------------------------------------------//-----------------------------------
        .ex_c_adr           ( ex_c_adr           ), // [O][O] Register write back address for GPR c
        .ex_c_dat           ( ex_c_dat           ), // [O][D] Register write back data for GPR c
        .ex_c_val           ( ex_c_val           ), // [O][1] Register write back is valid for GPR c
        .ex_h_dat           ( ex_h_dat           ), // [O][D] Register write back data for General Purpose Register high data
        .ex_h_val           ( ex_h_val           ), // [O][1] Register write back is valid for General Purpose Register high data
        .ex_l_dat           ( ex_l_dat           ), // [O][D] Register write back data for General Purpose Register low data
        .ex_l_val           ( ex_l_val           ), // [O][1] Register write back is valid for General Purpose Register low data
        .ex_o_val           ( ex_o_val           ), // [O][1] OverFlow
        .ex_z_val           ( ex_z_val           ));// [O][1] Zero

    DataMemory
    #(  //------------------------------------------//-----------------------------------
        // Parameter(s)                             // Description(s)
        //------------------------------------------//-----------------------------------
        .A                  ( A                  ), // Address width in bits
        .D                  ( D                  )) // Data path width in bits
    u_DataMemory                                    //-----------------------------------
    (   //------------------------------------------//-----------------------------------
        // Global Signals                           // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .clk                ( clk                ), // [I][1] Core Clock
        .rstn               ( rstn               ), // [I][1] Asynchronous Reset, Synchronous Set (Active-Low)
        //------------------------------------------//-----------------------------------
        // CPU Pipeline Interface                   // Direction, Size & Description(s)
        //------------------------------------------//-----------------------------------
        .MemoryOpCode       ( MemoryOpCode       ), // [I][6] Instruction opcode
        .MemoryAddress      ( MemoryAddress      ), // [I][A] Memory Address
        .MemoryWriteData    ( MemoryWriteData    ), // [I][D] Store data (GPR[rt])
        .MemoryRegData      ( MemoryRegData      ), // [I][D] Current register for LWL/LWR
        .MemoryRead         ( MemoryRead         ), // [I][1] Memory Read Enable
        .MemoryWrite        ( MemoryWrite        ), // [I][1] Memory Write Enable
        .MemoryReadData     ( MemoryReadData     ), // [O][D] Loaded data (extended/merged)
        .MemoryStall        ( MemoryStall        ), // [O][1] Pipeline Stall
        .MemoryAlignFault   ( MemoryAlignFault   ), // [O][1] Alignment Exception
        .MemorySCFail       ( MemorySCFail       ), // [O][1] Store-Conditional Failure
        // -----------------------------------------//-----------------------------------
        // AHB-Lite Memory Interface                // Direction, Size & Description(s)
        // -----------------------------------------//-----------------------------------
        .HSEL               ( d_HSEL             ), // [O][1] Select
        .HWRITE             ( d_HWRITE           ), // [O][1] Write Enable
        .HTRANS             ( d_HTRANS           ), // [O][2] Transfer Type
        .HSIZE              ( d_HSIZE            ), // [O][3] Burst Size
        .HPROT              ( d_HPROT            ), // [O][4] Protection
        .HADDR              ( d_HADDR            ), // [O][A] Address
        .HWDATA             ( d_HWDATA           ), // [O][D] Write Data
        .HRDATA             ( d_HRDATA           ), // [I][D] Read Data
        .HREADY             ( d_HREADY           ));// [I][1] Ready

    // TODO: Instantiate WriteBack stage here.
    //       WriteBack selects between ALU result (ex_c_dat) and memory read data
    //       (MemoryReadData) based on instruction type, then drives wb_* signals.
    //       Currently bypassed via direct assign in combinational logic section above.

endmodule : MIPS32_1
`default_nettype wire
