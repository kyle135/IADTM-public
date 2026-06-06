//---------------------------------------------------------------------------------------
// Licensing:       It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed under
//                  Creative Commons Attribution 4.0 International 
//
// Company:         It's All Digital To Me
// Engineer:        Kyle D. Gilsdorf
// Module Name:     mips32_1_hdl_pkg
// Description:
// References:
//---------------------------------------------------------------------------------------
package mips32_1_hdl_pkg;
    //-----------------------------------------------------------------------------------
    // Register Addresses
    //-----------------------------------------------------------------------------------
    // o registers $at (1), $k0 (26), and $k1 (27) are reserved for the assembler and operating system
    //   and should not be used by user programs or compilers.
    // o registers $a0-$a3 (4-7) are used to pass the first four arguments to routines (renaming
    //   arguments are passed on the stack). registers $v0 and $v1 (2, 3) are used to return values from
    //   functions.
    // o registers  $t0-$t9 (8-15, 24, 25) are caller-saved registers that are used to hold temporary
    //   quantities that need not be preserved across calls.
    // o
    typedef enum bit [4:0] {
        //          // .---------------.--------.-------------------------------------------------.
        //          // | Register Name | Number |                     Usage                       |
        //          // :---------------+--------+-------------------------------------------------:
        R00 = 5'd0, // |     $zero     |    0   | constant 0                                      |
        R01 = 5'd1, // |      $at      |    1   | reserved for assembler                          |
        R02 = 5'd2, // |      $v0      |    2   | expression evaluation and results of a function |
        R03 = 5'd3, // |      $v1      |    3   | expression evaluation and results of a function |
        R04 = 5'd4, // |      $a0      |    4   | argument 1                                      |
        R05 = 5'd5, // |      $a1      |    5   | argument 2                                      |
        R06 = 5'd6, // |      $a2      |    6   | argument 3                                      |
        R07 = 5'd7, // |      $a3      |    7   | argument 4                                      |
        R08 = 5'd8, // |      $t0      |    8   | temporary (not preserved across call)           |
        R09 = 5'd9, // |      $t1      |    9   | temporary (not preserved across call)           |
        R10 = 5'd10,// |      $t2      |   10   | temporary (not preserved across call)           |
        R11 = 5'd11,// |      $t3      |   11   | temporary (not preserved across call)           |
        R12 = 5'd12,// |      $t4      |   12   | temporary (not preserved across call)           |
        R13 = 5'd13,// |      $t5      |   13   | temporary (not preserved across call)           |
        R14 = 5'd14,// |      $t6      |   14   | temporary (not preserved across call)           |
        R15 = 5'd15,// |      $t7      |   15   | temporary (not preserved across call)           |
        R16 = 5'd16,// |      $s0      |   16   | saved temporary (preserved across call)         |
        R17 = 5'd17,// |      $s1      |   17   | saved temporary (preserved across call)         |
        R18 = 5'd18,// |      $s2      |   18   | saved temporary (preserved across call)         |
        R19 = 5'd19,// |      $s3      |   19   | saved temporary (preserved across call)         |
        R20 = 5'd20,// |      $s4      |   20   | saved temporary (preserved across call)         |
        R21 = 5'd21,// |      $s5      |   21   | saved temporary (preserved across call)         |
        R22 = 5'd22,// |      $s6      |   22   | saved temporary (preserved across call)         |
        R23 = 5'd23,// |      $s7      |   23   | saved temporary (preserved across call)         |
        R24 = 5'd24,// |      $t8      |   24   | temporary (not preserved across call)           |
        R25 = 5'd25,// |      $t9      |   25   | temporary (not preserved across call)           |
        R26 = 5'd26,// |      $k0      |   26   | reserved for OS kernel                          |
        R27 = 5'd27,// |      $k1      |   27   | reserved for OS kernel                          |
        R28 = 5'd28,// |      $gp      |   28   | pointer to global area                          |
        R29 = 5'd29,// |      $sp      |   29   | stack pointer                                   |
        R30 = 5'd30,// |      $fp      |   30   | frame pointer                                   |
        R31 = 5'd31 // |      $ra      |   31   | return address (used by function call)          |
    //                 '---------------'--------'-------------------------------------------------'
    } MIPSRegisterAddress_t;

    //-------------------------------------------------------------------------
    // instructions
    //-------------------------------------------------------------------------
    // RANDOM DATA WEIGHTS 
    `define DATA_ALL_ZERO 10
    `define DATA_SIGNED_POSITIVE 40
	`define DATA_SIGNED_NEGATIVE 40

    `define INSTR_SZ_LOC  31:00
    `define PC_SZ_LOC     31:00
    
    `define BGE_LOC       20:16
    // R-Type instructions
    // .---------.-------.-------.-------.-------.----------.
    // |Opcode(6)|   a   |   b   |   c   | shamt | funct(6) |
    // | [31-26] |[25-21]|[20-16]|[15-11]|[10: 6]| [ 5: 0]  |
    // '---------'-------'-------'-------'-------'----------'
    parameter int OpCodeLoc = 26; // Op code field location (LSB) in bits
    parameter int OpCodeSiz = 6; // Op code field width in bits
    `define OP_LOC        31:26

    parameter int A_Loc = 21; // Register a field location (LSB) in bits
    parameter int A_Siz = 5; // Register a field width in bits
    `define A_LOC         25:21

    parameter int B_Loc = 16; // Register b field location (LSB) in bits
    parameter int B_Siz = 5; // Register b field width in bits
    `define B_LOC         20:16
    parameter int C_Loc = 11; // Register c field location (LSB) in bits
    parameter int C_Siz = 5; // Register c field width in bits
    `define C_LOC         15:11
    parameter int ShiftAmountLoc = 6; // Shift amount field location (LSB) in bits
    parameter int ShiftAmountSiz = 5; // Shift amount field width in bits
    `define SHAMT_LOC     10: 6
    parameter int FunctionCodeLoc = 0; // Function code field location (LSB) in bits
    parameter int FunctionCodeSiz = 6; // Function code field width in bits
    `define FUNC_LOC       5: 0

    // I-Type instructions (Transfer, branch, immediate)
    // .---------.-------.-------.--------------------------.
    // |Opcode(6)| R1(5) | R2(5) |       Immediate          |
    // | [31-26] |[25-21]|[20-16]|        [15:00]           |
    // '---------'-------'-------'--------------------------'
    `define IMMEDIATE_LOC 15: 0
    parameter int ImmediateLoc = 0; // Immediate field location (LSB) in bits
    parameter int ImmediateSiz = 16; // Immediate field width in bits
    // J-Type instructions (jump)
    // .---------.------------------------------------------.
    // |Opcode(6)|                 Target                   |
    // | [31-26] |                 [25-00]                  |
    // '---------'------------------------------------------'
    `define TARGET_LOC    25: 0
    parameter int TargetLoc = 0; // Target field location (LSB) in bits
    parameter int TargetSiz = 26; // Target field width in bits



    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    parameter int  Op = 6;               // Op code width in bits
    parameter int  Fu = 6;               // Function code width in bits
    parameter int  Iu = 16;              // Immediate field width in bits
    parameter int  Su = 5;               // Shift amount width in bits
    parameter int  Lu = 26;              // jump address width in bits


    parameter SPECIAL_OP  = 6'b000000;
    parameter SPECIAL2_OP = 6'b011100;
    parameter SPECIAL3_OP = 6'b011111;
    parameter BSHFL_FUNC  = 6'b100000;


    parameter DOUBLEWORD  = 3'd7;    // 8 bytes (64 bits)
    parameter SEPTIBYTE   = 3'd6;    // 7 bytes (56 bits)
    parameter SEXTIBYTE   = 3'd5;    // 6 bytes (48 bits)
    parameter QUINTIBYTE  = 3'd4;    // 5 bytes (40 bits)
    parameter WORD        = 3'd3;    // 4 bytes (32 bits)
    parameter TRIPLEBYTE  = 3'd2;    // 3 bytes (24 bits)
    parameter HALFWORD    = 3'd1;    // 2 bytes (16 bits)
    parameter BYTE        = 3'd0;    // 1 byte (8 bits)

    //--------------------------------------------------------------------------------*/---------------------------------//-.---.-----------------------.
    // CPU Arithmetic instructions Op Codes                                           */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
/**/parameter ADD_OP    = SPECIAL_OP; /* add Word (overflow)                          */ parameter ADD_FUNC     = 6'h20; // | R | add   c, a, b         |
/**/parameter ADDI_OP   = 6'h08;      /* add Immediate Word                           */                                 // | I | addi  c, a, immediate |
/**/parameter ADDIU_OP  = 6'h09;      /* add Immediate Unsigned Word                  */                                 // | I | addiu b, a, immediate |
/**/parameter ADDU_OP   = SPECIAL_OP; /* add Unsigned Word                            */ parameter ADDU_FUNC    = 6'h21; // | R | addu  c, a, b         |
    parameter CLO_OP    = SPECIAL2_OP;/* Count Leading Ones in Word                   */ parameter CLO_FUNC     = 6'h21; // | R | clo   c, a            |
    parameter CLZ_OP    = SPECIAL2_OP;/* Count Leading zeros in Word                  */ parameter CLZ_FUNC     = 6'h20; // | R | clz   c, a            |
    parameter DIV_OP    = SPECIAL_OP; /* divide (with overflow)                       */ parameter DIV_FUNC     = 6'h1A; // | R | div   a, b            |   
    parameter DIVU_OP   = SPECIAL_OP; /* divide Unsigned Word                         */ parameter DIVU_FUNC    = 6'h1B; // | R | divu  a, b            |
    parameter MADD_OP   = SPECIAL2_OP;/* multiply and add Word to Hi, Lo              */ parameter MADD_FUNC    = 6'h00; // | R | madd  a, b            |
    parameter MADDU_OP  = SPECIAL2_OP;/* multiply and add Unsigned Word to Hi, Lo     */ parameter MADDU_FUNC   = 6'h01; // | R | maddu a, b            |
    parameter MSUB_OP   = SPECIAL2_OP;/* multiply and Subtract Word to Hi, Lo         */ parameter MSUB_FUNC    = 6'h04; // | R | msub  a, b            |
    parameter MSUBU_OP  = SPECIAL2_OP;/* multiply and Subtract Unsigned Word to Hi, Lo*/ parameter MSUBU_FUNC   = 6'h05; // | R | msubu a, b            |
    parameter MUL_OP    = SPECIAL2_OP;/* multiply Word to GPR                         */ parameter MUL_FUNC     = 6'h02; // | R | mul   c, a, b         |
    parameter MULT_OP   = SPECIAL_OP; /* multiply Word                                */ parameter MULT_FUNC    = 6'h18; // | R | mult  a, b            |
    parameter MULTU_OP  = SPECIAL_OP; /* multiply Unsigned Word                       */ parameter MULTU_FUNC   = 6'h19; // | R | multu a, b            |
/**/parameter SLT_OP    = SPECIAL_OP; /* Set less than                                */ parameter SLT_FUNC     = 6'h2A; // | R | slt                   |
/**/parameter SLTI_OP   = 6'h0A;      /* Set On Less Than Immediate                   */                                 // | I | slti   b, a, immediate|
/**/parameter SLTIU_OP  = 6'h0B;      /* Set On Less Than Immediate Unsigned          */                                 // | I | sltiu  b, a, immediate|
/**/parameter SLTU_OP   = SPECIAL_OP; /* Set On Less Than Unsigned                    */ parameter SLTU_FUNC    = 6'h2B; // | R | sltu                  |
/**/parameter SUB_OP    = SPECIAL_OP; /* Subtract (with overflow)                     */ parameter SUB_FUNC     = 6'h22; // | R | sub                   |
/**/parameter SUBU_OP   = SPECIAL_OP; /* Subtract Unsigned Word                       */ parameter SUBU_FUNC    = 6'h23; // | R | subu                  |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU branch and jump instruction Op Codes                                       */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    parameter B_OP      = 6'h04;      /* Unconditional branch                         */                                 // | I | b     immediate       |
    parameter BAL_OP    = 6'h01;      /* branch and Link                              */                                 // | I | bal   a, immediate    |
    parameter BEQ_OP    = 6'h04;      /* branch on Equal                              */                                 // | I | beq   a, b, immediate |
    parameter BGEZ_OP   = 6'h01;      /* branch on greater than or equal to zero      */ parameter BGEZ_FUNC    = 6'h01; // | I | bgez  a, immediate    |
    parameter BGEZAL_OP = 6'h01;      /* branch on greater than equal zero and link   */ parameter BGEZAL_FUNC  = 6'h11; // |   |                       |
    parameter BGTZ_OP   = 6'h07;      /* branch on greater than zero                  */ parameter BGTZ_FUNC    = 6'h00; // |   |                       |
    parameter BLEZ_OP   = 6'h06;      /* branch on less than equal zero               */ parameter BLEZ_FUNC    = 6'h00; // |   |                       |
    parameter BLTZ_OP   = 6'h01;      /*                                              */ parameter BLTZ_FUNC    = 6'h00; // |   |                       |
    parameter BLTZAL_OP = 6'h01;      /*                                              */ parameter BLTZAL_FUNC  = 6'h10; // |   |                       |
    parameter BNE_OP    = 6'h05;      /* branch on not equal                          */                                 // | I | bne                   |
    parameter J_OP      = 6'h02;      /* jump                                         */                                 // | J | j                     |
    parameter JAL_OP    = 6'h03;      /* jump and Link                                */                                 // | J | jal                   |
    parameter JALR_OP   = SPECIAL_OP; /* jump and Link register                       */ parameter JALR_FUNC    = 6'h09; // |   |                       |
    parameter JR_OP     = SPECIAL_OP; /* jump Register                                */ parameter JR_FUNC      = 6'h08; // | R | jr                    |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU instruction Control instruction Op Codes                                   */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    parameter NOP       = 6'h??;      /* No Operation                                 */                                 // |   |                       |
    parameter SSNOP     = 6'h??;      /* Superscalar No Operation                     */                                 // |   |                       |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU Load, Store, and Memory Control instruction Op Codes                       */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    parameter LB_OP     = 6'h20;      /* Load Byte                                    */                                 // |   |                       |
    parameter LBU_OP    = 6'h24;      /* Load unsigned byte                           */                                 // | I | lbu                   |
    parameter LH_OP     = 6'h21;      /* Load Halfword                                */                                 // |   |                       |
    parameter LHU_OP    = 6'h25;      /* Load unsigned halfword                       */                                 // | I | lhu                   |
    parameter LL_OP     = 6'h30;      /* Load Linked                                  */                                 // | I | ll                    |
    parameter LUI_OP    = 6'h0F;      /* Load Upper Immediate                         */                                 // | I | lui   b, immediate    |
    parameter LW_OP     = 6'h23;      /* Load Word                                    */                                 // | I | lw                    |
    parameter LWL_OP    = 6'h22;      /* Load word left                               */                                 // |   | lwl                   |
    parameter LWR_OP    = 6'h26;      /* Load Word Right                              */                                 // |   |                       |
    parameter SB_OP     = 6'h28;      /* Store Byte                                   */                                 // | I | sb
    parameter SEB_OP    = SPECIAL3_OP;/* Sign-Extend Byte                             */ parameter SEB_FUNC = BSHFL_FUNC;// | R | seb c, b              |
    parameter SEH_OP    = SPECIAL3_OP;/* Sign-Extend Halfword                         */ parameter SEH_FUNC = BSHFL_FUNC;// | R | seh c, b              |
    parameter SC_OP     = 6'h38;      /* Store Conditional Word                       */                                 // | I | sc 
    parameter SD_OP     = SPECIAL_OP; /* Store Double Word                            */                                 // |   | sd
    parameter SH_OP     = 6'h29;      /* Store Halfword                               */                                 // | I | sh b. immediate       |
    parameter SW_OP     = 6'h2b;      /* Store Word                                   */                                 // | I | sw
    parameter SWL_OP    = 6'h2A;      /* Store Word Left                              */                                 // |   | 
    parameter SWR_OP    = 6'h2E;      /* Store Word Right                             */                                 // |   | 
    parameter SYNC_OP   = 6'h??;      /* Synchronize Shared Memory                    */                                 // |   | 
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU Logical instruction Op Codes                                               */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
/**/parameter AND_OP    = SPECIAL_OP; /* AND                                          */ parameter AND_FUNC     = 6'h24; // | R | and
/**/parameter ANDI_OP   = 6'h0C;      /* AND Immediate                                */                                 // | I | andi            
/**/parameter NOR_OP    = SPECIAL_OP; /* Not OR                                       */ parameter NOR_FUNC     = 6'h27; // | R | nor
/**/parameter OR_OP     = SPECIAL_OP; /* OR                                           */ parameter OR_FUNC      = 6'h25; // | R | or
/**/parameter ORI_OP    = 6'h0D;      /* OR immediate                                 */ parameter ORI_FUNC     = 6'h00; // | I | ori
/**/parameter XOR_OP    = 6'h00;      /* Exclusive OR                                 */ parameter XOR_FUNC     = 6'h26; // |   |
/**/parameter XORI_OP   = 6'h0E;      /* Exclusive OR immediate                       */                                 // |   |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU Move instruction                                                           */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    parameter MOVE_OP   = SPECIAL_OP; /* Move                                         */ parameter MOVE_FUNC    = 6'h00; // | R | move
    parameter MFHI_OP   = SPECIAL_OP; /* Move From HI Register                        */ parameter MFHI_FUNC    = 6'h10; // |   | mfhi c
    parameter MFLO_OP   = SPECIAL_OP; /* Move From LO Register                        */ parameter MFLO_FUNC    = 6'h12; // |   | mflo c
    parameter MOVF_OP   = SPECIAL_OP; /* Move Conditional on Floating Point False     */ parameter MOVF_FUNC    = 6'h01; // |   | movf c, a, cc         |
    parameter MOVN_OP   = SPECIAL_OP; /* Move Conditional on Not zero                 */ parameter MOVN_FUNC    = 6'h03; // |   | movn
    parameter MOVT_OP   = SPECIAL_OP; /* Move Conditional on Floating Point True      */ parameter MOVT_FUNC    = 6'h01; // |   | movt c, a, cc
    parameter MOVZ_OP   = SPECIAL_OP; /* Move Conditional on zero                     */ parameter MOVZ_FUNC    = 6'h0A; // |   | movz c, a, b          |
    parameter MTHI_OP   = SPECIAL_OP; /* Move To HI Register                          */ parameter MTHI_FUNC    = 6'h11; // |   |                       |
    parameter MTLO_OP   = SPECIAL_OP; /* Move To LO Register                          */ parameter MTLO_FUNC    = 6'h13; // |   |                       |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU Shift instruction Op Codes                                                 */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    parameter SLL_OP    = 6'h00;      /* Shift Word Left Logical                      */ parameter SLL_FUNC     = 6'h00; // | R | 
    parameter SLLV_OP   = 6'h00;      /* Shift Word Left Logical Variable             */ parameter SLLV_FUNC    = 6'h04; // |   |
    parameter SRA_OP    = 6'h00;      /* Shift Word Right Arithmetic                  */ parameter SRA_FUNC     = 6'h03; // |   |
    parameter SRAV_OP   = 6'h00;      /* Shift Word Right Arithmetic Variable         */ parameter SRAV_FUNC    = 6'h07; // |   |
    parameter SRL_OP    = 6'h00;      /* Shift Word Right Logical                     */ parameter SRL_FUNC     = 6'h02; // | R | srl
    parameter SRLV_OP   = 6'h00;      /* Shift Word Right Logical Variable            */ parameter SRLV_FUNC    = 6'h06; // |   |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:
    // CPU Trap instruction Op Codes                                                  */ Functions                       // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:   
    parameter BREAK_OP  = 6'h00;      /*                                              */ parameter BREAK_FUNC   = 6'h0B; // |   |
    parameter SYSCALL_OP= 6'h00;      /* System Call                                  */ parameter SYSCALL_FUNC = 6'h0C; // |   |
    parameter NOP_OP    = 6'h00;      /*                                              */ parameter NOP_FUNC     = 6'h00; // | R |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:   
    // CoProccessor Functions                                                         */                                 // | T |    Assembly Code      |
    //--------------------------------------------------------------------------------*/---------------------------------//-+---+-----------------------:   
    parameter CFC0_OP    = 6'h10; /* Move Control From Coprocessor 0                  */ parameter CFC0_FUNC    = 0;
    parameter CFC1_OP    = 6'h11; /* Move Control From Coprocessor 1                  */ parameter CFC1_FUNC    = 0;
    parameter CFC2_OP    = 6'h12; /* Move Control From Coprocessor 2                  */ parameter CFC2_FUNC    = 0;
    parameter CFC3_OP    = 6'h13; /* Move Control From Coprocessor 3                  */ parameter CFC3_FUNC    = 0;
    parameter COP0_OP    = 6'h10; /* Coprocessor 0 Operation                          */ parameter COP0_FUNC    = 0;
    parameter COP1_OP    = 6'h11; /* Coprocessor 1 Operation                          */ parameter COP1_FUNC    = 0;
    parameter COP2_OP    = 6'h12; /* Coprocessor 2 Operation                          */ parameter COP2_FUNC    = 0;
    parameter COP3_OP    = 6'h13; /* Coprocessor 3 Operation                          */ parameter COP3_FUNC    = 0;
    parameter CTC0_OP    = 6'h10; /* Move Control to Coprocessor 0                    */ parameter CTC0_FUNC    = 0;
    parameter CTC1_OP    = 6'h11; /* Move Control to Coprocessor 1                    */ parameter CTC1_FUNC    = 0;
    parameter CTC2_OP    = 6'h12; /* Move Control to Coprocessor 2                    */ parameter CTC2_FUNC    = 0;
    parameter CTC3_OP    = 6'h13; /* Move Control to Coprocessor 3                    */ parameter CTC3_FUNC    = 0;
    parameter MTC0_OP    = 6'h10; /* Move to Coprocessor 0                            */ parameter MTC0_FUNC    = 6'h04; 
    parameter MTC1_OP    = 6'h11; /* Move to Coprocessor 1                            */ parameter MTC1_FUNC    = 6'h04;
    parameter MTC2_OP    = 6'h12; /* Move to Coprocessor 2                            */ parameter MTC2_FUNC    = 6'h04;
    parameter MTC3_OP    = 6'h13; /* Move to Coprocessor 3                            */ parameter MTC3_FUNC    = 6'h04;
    parameter SWC0_OP    = 6'h38; /* Store Word From Coprocessor                      */                                
    parameter SWC1_OP    = 6'h39; /* Store Word From Coprocessor                      */                                
    parameter SWC2_OP    = 6'h3A; /* Store Word From Coprocessor                      */                                
    parameter SWC3_OP    = 6'h3B; /* Store Word From Coprocessor                      */                                

    typedef enum logic [Op-1:0] {
        SPECIAL = 6'b000000,    //
        REGIMM  = 6'b000001,    //
        J       = 6'b000010,    // jump 
        JAL     = 6'b000011,    // jump and Link
        BEQ     = 6'b000100,    // Brand on Equal
        BNE     = 6'b000101,    // branch on Not Equal
        BLEZ    = 6'b000110,    // branch on Less Than or Equal to zero
        BGTZ    = 6'b000111,    // branch on Greater Than zero        
        ADDI    = 6'b001000,    //
        ADDIU   = 6'b001001,    //
        SLTI    = 6'b001010,    //
        SLTIU   = 6'b001011,    //
        ANDI    = 6'b001100,    //
        ORI     = 6'b001101,    // Or Immediate
        XORI    = 6'b001110,    // Exclusive OR Immediate
        LUI     = 6'b001111,    // Load Upper Immediate
        COP0    = 6'b010000,    // CoProccessor 0 instruction
        COP1    = 6'b010001,    // CoProcessor 1 instruction
        COP2    = 6'b010010,    // CoProcessor 2 instruction
        BEQL    = 6'b010100,    // branch on Equal Likely
        BNEL    = 6'b010101,    // branch on Not Equal Likely
        BLEZL   = 6'b010110,    // branch on Less Than or Equal to zero Likely
        BGTZL   = 6'b010111,    // branch on Greater Than zero Likely
        SPECIAL2= 6'b011100,    // 
        LDC1    = 6'b110101,    // Load Doubleword to Floating Point
        LB      = 6'b100000,    // Load Byte
        LH      = 6'b100001,    // Load Halfword
        LWL     = 6'b100010,    // Load Word Left
        LWR     = 6'b100110,    // Load Word Right  
        LBU     = 6'b100100,    // Load Byte Unsigned
        LHU     = 6'b100101,    // Load Halfword Unsigned
        SB      = 6'b101000,    // Store Byte
        SH      = 6'b101001,    // Store Halfword
        SWL     = 6'b101010,    // Store Word Left
        SW      = 6'b101011,    // Store Word
        SWR     = 6'b101110,    // Store Word Right
        CACHE   = 6'b101111,    // Cache Operation
        LL      = 6'b110000,    // Load Linked
        LWC1    = 6'b110001,    // Load Word to Coprocessor 1
        LWC2    = 6'b110010,    // Load Word to Coprocessor 2
        PREF    = 6'b110011,    // Prefetch
        SC      = 6'b111000,    // Store Conditional
        SWC1    = 6'b111001,    // Store Word from Coprocessor 1
        SWC2    = 6'b111010,    // Store Word from Coprocessor 2
        SDC1    = 6'b111101,    // Store Doubleword from Coprocessor 1
        SDC2    = 6'b111110     // Store Doubleword from Coprocessor 2
    } Op_t;

    typedef enum logic [Fu-1:0] {  
        NONE   = 6'b000000,     // No Operation     
        // MOVT   = 6'b000001,     // Move Conditional on Floating Point True
        // MOVF   = 6'b000001,     // Move Conditional on Floating Point False
        SRL    = 6'b000010,     // Shift Right Logical
        SRA    = 6'b000011,     // Shift Right Arithmetic
        SLLV   = 6'b000100,     // Shift Left Logical Variable
        SRLV   = 6'b000110,     // Shift Right Logical Variable
        SRAV   = 6'b000111,     // Shift Right Arithmetic Variable
        JR     = 6'b001000,     // jump Register
        JALR   = 6'b001001,     // jump and Link Register
        MOVZ   = 6'b001010,     // Move Conditional on zero
        MOVN   = 6'b001011,     // Move Conditional on Not zero
        MFHI   = 6'b010000,     // Move From HI Register
        MTHI   = 6'b010001,     // Move To HI Register
        MFLO   = 6'b010010,     // Move From LO Register
        MTLO   = 6'b010011,     // Move To LO Register
        SYSCALL= 6'b001100,     // System Call
        MULT   = 6'b011000,     // multiply (Signed)
        MULTU  = 6'b011001,     // multiply (Unsigned)
        DIV    = 6'b011010,     // divide (Signed)
        DIVU   = 6'b011011,     // divide (Unsigned)
        SYNC   = 6'b001111,     // Synchronized Share Memory
        ADD    = 6'b100000,     // add (Signed)
        ADDU   = 6'b100001,     // add (Unsigned)
        SUB    = 6'b100010,     // Subtract (Signed)
        SUBU   = 6'b100011,     // Subtract (Unsigned)
        AND    = 6'b100100,     // And
        OR     = 6'b100101,     // Or
        XOR    = 6'b100110,     // Exclusive OR
        NOR    = 6'b100111,     // Nor
        SLT    = 6'b101010,     // Set on Less Than
        SLTU   = 6'b101011,     // Set on Less Than Unsigned
        TGE    = 6'b110000,     // Trap if Greater or Equal
        TGEU   = 6'b110001,     // Trap if Greater or Equal Unsigned
        TLT    = 6'b110010,     // Trap if Less Than
        TLTU   = 6'b110011,     // Trap if Less Than Unsigned
        TEQ    = 6'b110100,     // Trap if Equal
        TNE    = 6'b110110      // Trap if Not Equal
    }  Func_t;

endpackage : mips32_1_hdl_pkg
