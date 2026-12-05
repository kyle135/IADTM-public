//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mos_6502.sv
//  Module:      mos_6502
//  Description:
//      Minimal baseline top-level structural skeleton for a MOS 6502-compatible
//      CPU core. This isolates fetch/decode/load/store behavior from vector,
//      branch, and bus-protocol scaffolding while baseline execution is being
//      stabilized.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width in bits
    parameter integer D = 8,                    // Data bus width in bits
    parameter bit     DECIMAL_ENABLE = 1'b1,    // 1=MOS 6502 BCD ADC/SBC, 0=NES 2A03 binary ADC/SBC
    parameter bit     RW_DURING_STALL = 1'b0    // 1: o_rd_wr_n reads 0 through a stalled write cycle
                                                //    (0: it reads 1 until i_ready_n releases the core)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock (phi2)
    input  wire          i_rst_n,                // Active-low asynchronous reset
    input  wire          i_phi1,                // Phase one clock (unused in baseline)
    input  wire          i_m2_ext,              // External M2 phase gate
    //------------------------------------------//---------------------------------------
    // External interrupts                      // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_irq_n,               // Active-low IRQ input
    input  wire          i_nmi_n,               // Active-low NMI input
    //------------------------------------------//---------------------------------------
    // Bus protocol signals                     // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_ready_n,             // Active-low wait-state request
    input  wire          i_so_n,                // Active-low overflow-set input (SO)
    //------------------------------------------//---------------------------------------
    // External data bus                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_dat,                 // Read data bus
    output logic [D-1:0] o_dat,                 // Write data bus
    output logic [A-1:0] o_adr,                 // Address bus
    output logic         o_rd_wr_n,             // Read/write pin (active-low write)
    output logic         o_sync,                // Sync signal (opcode fetch)
    output logic         o_phi2_stopped         // Clock stopped (wait-state)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [3:0] CLS_STA = 4'd3;      // Instruction class: STA
    localparam logic [3:0] CLS_STX = 4'd4;      // Instruction class: STX
    localparam logic [3:0] CLS_STY = 4'd5;      // Instruction class: STY

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Program counter and instruction register //---------------------------------------
    logic [A-1:0] w_pc_q;                       // Program counter
    logic         w_pc_inc;                     // Program counter increment signal from control unit
    logic         w_pc_load;                    // Program counter load signal from control unit
    // Instruction register and decoder outputs //---------------------------------------
    logic [D-1:0] w_ir_opcode;                  // Latched opcode from instruction register
    logic         w_ir_valid;                   // Instruction register valid flag (high when IR holds a valid opcode)
    logic         w_ir_load;                    // Instruction register load signal from control unit
    // Decoder outputs                          //---------------------------------------
    logic [  3:0] w_dec_alu_op;                 // Decoded ALU operation
    logic [  2:0] w_dec_addr_mode;              // Decoded addressing mode
    logic [  3:0] w_dec_instr_class;            // Decoded instruction class
    logic [  2:0] w_dec_reg_dest;               // Decoded register destination (0=accumulator, 1=X, 2=Y, 3=stack pointer)
    logic         w_dec_is_write;               // Write instruction flag
    logic         w_dec_is_rmw;                 // Read-modify-write instruction flag
    logic         w_dec_is_branch;              // Branch instruction flag
    logic         w_dec_is_jump;                // Jump instruction flag
    logic         w_dec_is_indirect_jump;       // Indirect jump instruction flag (JMP (ind))
    // Store instruction detection              //---------------------------------------
    logic         w_dec_is_sta;                 // Store accumulator instruction flag
    logic         w_dec_is_stx;                 // Store X register instruction flag
    logic         w_dec_is_sty;                 // Store Y register instruction flag  
    // Control unit outputs                     //---------------------------------------
    logic         w_ctrl_mem_read;              // Memory read strobe from control unit
    logic         w_ctrl_mem_write;             // Memory write strobe from control unit
    logic         w_ctrl_we_a;                  // Write-enable accumulator from control unit
    logic         w_ctrl_we_x;                  // Write-enable X register from control unit
    logic         w_ctrl_we_y;                  // Write-enable Y register from control unit
    logic         w_ctrl_we_sp;                 // Write-enable stack pointer from control unit
    logic         w_ctrl_we_p;                  // Write-enable status register from control unit
    logic         w_ctrl_op_lo_load;            // Load operand low byte signal from control unit
    logic         w_ctrl_op_hi_load;            // Load operand high byte signal from control unit
    logic         w_ctrl_ind_lo_load;           // Load indirect low byte signal from control unit
    logic         w_ctrl_ind_hi_load;           // Load indirect high byte signal from control unit
    logic [3:0]   w_ctrl_alu_op;                // ALU operation select from control unit
    logic [2:0]   w_ctrl_addr_mode;             // Addressing mode select from control unit
    logic [4:0]   w_ctrl_state;                 // Control FSM state from control unit
    logic         w_ctrl_reset_vector_active;   // High while control unit fetches reset vector
    logic         w_ctrl_interrupt_accept;      // Interrupt accepted at fetch boundary
    logic         w_ctrl_nmi_vector_active;     // NMI vector selection during service
    // Register file outputs                    //---------------------------------------
    logic [D-1:0] w_reg_a_q;                    // Accumulator register
    logic [D-1:0] w_reg_x_q;                    // X register
    logic [D-1:0] w_reg_y_q;                    // Y register
    logic [D-1:0] w_reg_sp_q;                   // Stack pointer register
    logic [D-1:0] w_reg_p_q;                    // Status register (P)
    // Internal signals for ALU                 //---------------------------------------
    logic [D-1:0] w_alu_y;                      // ALU result
    logic         w_alu_n;                      // ALU negative flag
    logic         w_alu_z;                      // ALU zero flag
    logic         w_alu_c;                      // ALU carry flag
    logic         w_alu_v;                      // ALU overflow flag
    logic         w_is_clc;                     // CLC instruction flag
    logic         w_is_sec;                     // SEC instruction flag
    logic         w_is_clv;                     // CLV instruction flag
    logic         w_is_cli;                     // CLI instruction flag
    logic         w_is_sei;                     // SEI instruction flag
    logic         w_is_cld;                     // CLD instruction flag
    logic         w_is_sed;                     // SED instruction flag
    logic         w_is_status_ctl;              // Any flag-control instruction flag
    // Other internal signals                   //---------------------------------------
    logic [A-1:0] w_eff_addr;                   // Base effective address from address unit
    logic [A-1:0] w_eff_addr_preliminary;       // Indexed address before carry correction
    logic [A-1:0] w_eff_addr_final;             // Indexed final address from address unit
    logic         w_page_cross;                 // Indexed access crosses a page
    logic [D-1:0] w_bus_rdata;                  // Latched read data from bus
    logic         w_is_jsr;                     // JSR instruction flag
    logic         w_is_rts;                     // RTS instruction flag
    logic         w_is_brk;                     // BRK instruction flag
    logic         w_is_rti;                     // RTI instruction flag
    logic         w_irq_pending;                // IRQ pending flag
    logic         w_nmi_pending;                // NMI pending flag
    logic [D-1:0] w_reg_a_d;                    // Data to write to accumulator (from ALU or bus for PLA)
    logic [A-1:0] w_pc_stack_base;              // PC value for stack push (JSR/BRK)
    logic         r_hw_interrupt;               // IRQ/NMI service in progress (P pushed with B clear)
    logic [D-1:0] w_p_next;                     // Next P value from status register
    logic         w_we_p;                       // P write-enable from status register
    // Operand latch outputs                     //---------------------------------------
    logic [D-1:0] w_op_lo;                      // Latched operand low byte
    logic [D-1:0] w_op_hi;                      // Latched operand high byte
    logic [D-1:0] w_ind_lo;                     // Latched indirect low byte
    logic [D-1:0] w_ind_hi;                     // Latched indirect high byte
    logic [D-1:0] w_rmw_q;                      // Latched RMW ALU result
    logic         w_unused_phi1;                // Unused phi1 signal
    logic         w_unused;                      // Sink for driven-but-unread nets
    logic         w_is_pha;                     // PHA instruction flag
    logic         w_is_pla;                     // PLA instruction flag
    logic         w_is_php;                     // PHP instruction flag
    logic         w_is_plp;                     // PLP instruction flag
    logic         w_is_tax;                     // TAX instruction flag
    logic         w_is_txa;                     // TXA instruction flag
    logic         w_is_tay;                     // TAY instruction flag
    logic         w_is_tya;                     // TYA instruction flag
    logic         w_is_tsx;                     // TSX instruction flag
    logic         w_is_txs;                     // TXS instruction flag
    logic         w_is_inx;                     // INX instruction flag
    logic         w_is_iny;                     // INY instruction flag
    logic         w_is_dex;                     // DEX instruction flag
    logic         w_is_dey;                     // DEY instruction flag
    logic [D-1:0] w_flag_source;                // N/V/Z source mux (bus or ALU)
    logic [D-1:0] w_sp_next;                    // Next SP value
    logic [A-1:0] w_branch_target;              // Branch target address
    logic         w_branch_taken;               // Branch taken flag
    logic         w_abs_x_mode;                 // Absolute,X addressing flag
    logic         w_abs_y_mode;                 // Absolute,Y addressing flag
    logic         w_izx_mode;                   // IZX addressing flag
    logic         w_izy_mode;                   // IZY addressing flag

    //---------------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //---------------------------------------------------------------------------------------
    // Store instruction flags now come directly from decoder
    assign w_flag_source  = (w_is_pla || w_is_plp) ? w_bus_rdata : w_alu_y;
    assign w_reg_a_d      = (w_is_pla || w_is_plp) ? w_bus_rdata : w_alu_y;
    // JSR pushes its return address - 1, in its own push states only: an interrupt taken
    // right after a JSR still has the JSR opcode in the instruction register and must
    // push the subroutine's first address unchanged.
    assign w_pc_stack_base = ((w_ctrl_state == 5'd7) || (w_ctrl_state == 5'd8))
                           ? (w_pc_q - A'(16'd1))
                           : w_pc_q;
    assign w_sp_next      = w_is_txs ? w_alu_y
                          : (((w_ctrl_state == 5'd5) && (w_is_pha || w_is_pla || w_is_php || w_is_plp)) ||
                             w_ctrl_state == 5'd7  || w_ctrl_state == 5'd8  ||
                             w_ctrl_state == 5'd13 || w_ctrl_state == 5'd14 ||
                             w_ctrl_state == 5'd15 || w_ctrl_state == 5'd10 ||
                             w_ctrl_state == 5'd11 || w_ctrl_state == 5'd19 ||
                             w_ctrl_state == 5'd20 || w_ctrl_state == 5'd21)
                            ? (((w_ctrl_state == 5'd5) && (w_is_pla || w_is_plp)) ||
                               w_ctrl_state == 5'd10 || w_ctrl_state == 5'd11 ||
                               w_ctrl_state == 5'd19 || w_ctrl_state == 5'd20 ||
                               w_ctrl_state == 5'd21)
                               ? (w_reg_sp_q + D'(8'd1))
                               : (w_reg_sp_q - D'(8'd1))
                            : w_reg_sp_q;
    assign o_sync         = w_ir_load;
    assign o_phi2_stopped = ~i_ready_n;
    assign w_unused_phi1  = i_phi1;
    // Sink driven-but-unread nets to silence UNUSED lint (no functional effect)
    assign w_unused       = &{1'b0, w_alu_n, w_eff_addr, w_is_jsr, w_is_brk,
                              w_is_rti, w_flag_source, w_dec_is_sta};

    //---------------------------------------------------------------------------------------
    // Operand latch module instantiation
    //---------------------------------------------------------------------------------------
    mos_6502_operand_latch
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_operand_latch                                     //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Clocks and resets                            // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low asynchronous reset
        //----------------------------------------------//-------------------------------
        // Control strobes                              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_op_lo_load       ( w_ctrl_op_lo_load      ), // [1] Load operand low byte
        .i_op_hi_load       ( w_ctrl_op_hi_load      ), // [1] Load operand high byte
        .i_ind_lo_load      ( w_ctrl_ind_lo_load     ), // [1] Load indirect low byte
        .i_ind_hi_load      ( w_ctrl_ind_hi_load     ), // [1] Load indirect high byte
        //----------------------------------------------//-------------------------------
        // Data inputs                                  // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_bus_rdata        ( w_bus_rdata            ), // [D] Bus read data
        .i_alu_y            ( w_alu_y                ), // [D] ALU result (for RMW)
        .i_ctrl_state       ( w_ctrl_state           ), // [5] Control FSM state
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_op_lo            ( w_op_lo                ), // [D] Operand low byte
        .o_op_hi            ( w_op_hi                ), // [D] Operand high byte
        .o_ind_lo           ( w_ind_lo               ), // [D] Indirect low byte
        .o_ind_hi           ( w_ind_hi               ), // [D] Indirect high byte
        .o_rmw_q            ( w_rmw_q                )); // [D] RMW result

    //---------------------------------------------------------------------------------------
    // Module instances
    //---------------------------------------------------------------------------------------
    mos_6502_program_counter
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .A                  ( A                      )) // Address bus width in bits
    u_program_counter                                   //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low asynchronous reset
        .i_inc              ( w_pc_inc               ), // [1] Increment program counter
        .i_load             ( w_pc_load              ), // [1] Load program counter
        .i_ctrl_state       ( w_ctrl_state           ), // [5] Control FSM state
        .i_is_jump          ( w_dec_is_jump          ), // [1] Jump instruction
        .i_is_branch        ( w_dec_is_branch        ), // [1] Branch instruction
        .i_is_rts           ( w_is_rts               ), // [1] RTS instruction
        .i_branch_taken     ( w_branch_taken         ), // [1] Branch taken flag
        .i_branch_target    ( w_branch_target        ), // [A] Branch target address
        .i_eff_addr_final   ( w_eff_addr_final       ), // [A] Indexed effective address
        .i_pc_return        ( {w_op_hi, w_op_lo} ), // [A] Return address from stack (RTS/RTI)
        .i_op_lo            ( w_op_lo                ), // [D] Operand low byte
        .i_op_hi            ( w_op_hi                ), // [D] Operand high byte
        .i_ind_lo           ( w_ind_lo               ), // [D] Indirect low byte
        .i_ind_hi           ( w_ind_hi               ), // [D] Indirect high byte
        .i_next_pc          ( A'(16'd0)              ), // [A] Not used (for compatibility)
        .i_read_data        ( w_bus_rdata            ), // [8] Data bus byte (JMP, BRK PC loads)
        .o_pc               ( w_pc_q                 )); // [A] Current program counter

    mos_6502_instruction_register
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_instruction_register                              //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low asynchronous reset
        .i_load             ( w_ir_load              ), // [1] Load instruction register
        .i_data             ( w_bus_rdata            ), // [D] Fetched opcode data
        .o_opcode           ( w_ir_opcode            ), // [D] Latched opcode
        .o_ir_valid         ( w_ir_valid             ));// [1] Instruction register valid

    mos_6502_decoder
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_decoder                                           //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Ports                                        // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_opcode           ( w_ir_opcode            ), // [D] Opcode to decode
        .o_alu_op           ( w_dec_alu_op           ), // [4] Decoded ALU operation
        .o_addr_mode        ( w_dec_addr_mode        ), // [3] Decoded addressing mode
        .o_instr_class      ( w_dec_instr_class      ), // [4] Decoded instruction class
        .o_reg_dest         ( w_dec_reg_dest         ), // [3] Decoded register destination
        .o_is_write         ( w_dec_is_write         ), // [1] Store instruction flag
        .o_is_rmw           ( w_dec_is_rmw           ), // [1] Read-modify-write flag
        .o_is_branch        ( w_dec_is_branch        ), // [1] Branch instruction flag
        .o_is_jump          ( w_dec_is_jump          ), // [1] Jump instruction flag
        .o_is_indirect_jump ( w_dec_is_indirect_jump ), // [1] Indirect jump flag
        .o_is_pha           ( w_is_pha               ), // [1] PHA instruction
        .o_is_pla           ( w_is_pla               ), // [1] PLA instruction
        .o_is_php           ( w_is_php               ), // [1] PHP instruction
        .o_is_plp           ( w_is_plp               ), // [1] PLP instruction
        .o_is_tax           ( w_is_tax               ), // [1] TAX instruction
        .o_is_txa           ( w_is_txa               ), // [1] TXA instruction
        .o_is_tay           ( w_is_tay               ), // [1] TAY instruction
        .o_is_tya           ( w_is_tya               ), // [1] TYA instruction
        .o_is_tsx           ( w_is_tsx               ), // [1] TSX instruction
        .o_is_txs           ( w_is_txs               ), // [1] TXS instruction
        .o_is_inx           ( w_is_inx               ), // [1] INX instruction
        .o_is_iny           ( w_is_iny               ), // [1] INY instruction
        .o_is_dex           ( w_is_dex               ), // [1] DEX instruction
        .o_is_dey           ( w_is_dey               ), // [1] DEY instruction
        .o_is_jsr           ( w_is_jsr               ), // [1] JSR instruction
        .o_is_rts           ( w_is_rts               ), // [1] RTS instruction
        .o_is_brk           ( w_is_brk               ), // [1] BRK instruction
        .o_is_rti           ( w_is_rti               ), // [1] RTI instruction
        .o_abs_x_mode       ( w_abs_x_mode           ), // [1] Absolute,X addressing
        .o_abs_y_mode       ( w_abs_y_mode           ), // [1] Absolute,Y addressing
        .o_izx_mode         ( w_izx_mode             ), // [1] Indexed Indirect mode
        .o_izy_mode         ( w_izy_mode             ), // [1] Indirect Indexed mode
        .o_is_clc           ( w_is_clc               ), // [1] CLC instruction
        .o_is_sec           ( w_is_sec               ), // [1] SEC instruction
        .o_is_clv           ( w_is_clv               ), // [1] CLV instruction
        .o_is_cli           ( w_is_cli               ), // [1] CLI instruction
        .o_is_sei           ( w_is_sei               ), // [1] SEI instruction
        .o_is_cld           ( w_is_cld               ), // [1] CLD instruction
        .o_is_sed           ( w_is_sed               ), // [1] SED instruction
        .o_is_status_ctl    ( w_is_status_ctl        ), // [1] Any flag control instruction
        .o_is_sta           ( w_dec_is_sta           ), // [1] STA store accumulator
        .o_is_stx           ( w_dec_is_stx           ), // [1] STX store X
        .o_is_sty           ( w_dec_is_sty           ));// [1] STY store Y

    mos_6502_control_unit #(.RW_DURING_STALL(RW_DURING_STALL)) u_control_unit
    (   //----------------------------------------------//-------------------------------
        // Ports                                        // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low asynchronous reset
        .i_m2               ( i_m2_ext               ), // [1] External M2 phase gate
        .i_ready_n          ( i_ready_n              ), // [1] Active-low wait-state request
        .i_ir_valid         ( w_ir_valid             ), // [1] Instruction register valid
        .i_irq_pending      ( w_irq_pending          ), // [1] IRQ pending
        .i_nmi_pending      ( w_nmi_pending          ), // [1] NMI pending
        .i_opcode           ( w_ir_opcode            ), // [D] Current opcode
        .i_is_branch        ( w_dec_is_branch        ), // [1] Branch instruction flag
        .i_branch_taken     ( w_branch_taken         ), // [1] Branch condition true
        .i_branch_page_cross( w_branch_target[15:8] != w_pc_q[15:8] ), // [1] Branch page crossing
        .i_is_jump          ( w_dec_is_jump          ), // [1] Jump instruction flag
        .i_is_store         ( w_dec_is_write         ), // [1] Store instruction flag
        .i_is_rmw           ( w_dec_is_rmw           ), // [1] Read-modify-write flag
        .i_abs_indexed      ( w_abs_x_mode || w_abs_y_mode ), // [1] Absolute indexed mode
        .i_izy_mode         ( w_izy_mode             ), // [1] Indirect indexed mode
        .i_page_cross       ( w_page_cross           ), // [1] Indexed page crossing
        .i_dec_alu_op       ( w_dec_alu_op           ), // [4] Decoded ALU operation
        .i_addr_mode        ( w_dec_addr_mode        ), // [3] Decoded addressing mode
        .i_reg_dest         ( w_dec_reg_dest         ), // [3] Decoded register destination
        .o_pc_inc           ( w_pc_inc               ), // [1] Increment program counter
        .o_pc_load          ( w_pc_load              ), // [1] Load program counter
        .o_ir_load          ( w_ir_load              ), // [1] Load instruction register
        .o_mem_read         ( w_ctrl_mem_read        ), // [1] Memory read strobe
        .o_mem_write        ( w_ctrl_mem_write       ), // [1] Memory write strobe
        .o_we_a             ( w_ctrl_we_a            ), // [1] Write-enable accumulator
        .o_we_x             ( w_ctrl_we_x            ), // [1] Write-enable X register
        .o_we_y             ( w_ctrl_we_y            ), // [1] Write-enable Y register
        .o_we_sp            ( w_ctrl_we_sp           ), // [1] Write-enable stack pointer
        .o_we_p             ( w_ctrl_we_p            ), // [1] Write-enable status register
        .o_op_lo_load       ( w_ctrl_op_lo_load      ), // [1] Load operand low byte
        .o_op_hi_load       ( w_ctrl_op_hi_load      ), // [1] Load operand high byte
        .o_ind_lo_load      ( w_ctrl_ind_lo_load     ), // [1] Load indirect low byte
        .o_ind_hi_load      ( w_ctrl_ind_hi_load     ), // [1] Load indirect high byte
        .o_reset_vector_active( w_ctrl_reset_vector_active ), // [1] Reset vector mode
        .o_interrupt_accept( w_ctrl_interrupt_accept ), // [1] Interrupt accept pulse
        .o_nmi_vector_active( w_ctrl_nmi_vector_active ), // [1] NMI vector mode
        .o_alu_op           ( w_ctrl_alu_op          ), // [4] ALU operation select
        .o_addr_mode        ( w_ctrl_addr_mode       ), // [3] Addressing mode select
        .o_state            ( w_ctrl_state           ));// [5] Control FSM state

    mos_6502_register_file
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_register_file                                     //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low asynchronous reset
        //----------------------------------------------//-------------------------------
        // Control Signals                              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_we_a             ( w_ctrl_we_a            ), // [1] Write-enable accumulator
        .i_we_x             ( w_ctrl_we_x            ), // [1] Write-enable X register
        .i_we_y             ( w_ctrl_we_y            ), // [1] Write-enable Y register
        .i_we_sp            ( w_ctrl_we_sp           ), // [1] Write-enable stack pointer
        .i_we_p             ( w_we_p                 ), // [1] Write-enable status register
        //----------------------------------------------//-------------------------------
        // Data Signals                                 // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_a                ( w_reg_a_d              ), // [D] Accumulator write data
        .i_x                ( w_alu_y                ), // [D] X register write data
        .i_y                ( w_alu_y                ), // [D] Y register write data
        .i_sp               ( w_sp_next              ), // [D] Stack pointer write data
        .i_p                ( w_p_next               ), // [D] Status register write data
        //----------------------------------------------//-------------------------------
        // Output Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_a                ( w_reg_a_q              ), // [D] Accumulator value
        .o_x                ( w_reg_x_q              ), // [D] X register value
        .o_y                ( w_reg_y_q              ), // [D] Y register value
        .o_sp               ( w_reg_sp_q             ), // [D] Stack pointer value
        .o_p                ( w_reg_p_q              ));// [D] Status register value

    mos_6502_alu
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_alu                                               //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Operand mux control                          // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_ctrl_state       ( w_ctrl_state           ), // [5] Control FSM state
        .i_dec_is_branch    ( w_dec_is_branch        ), // [1] Branch instruction flag
        .i_dec_reg_dest     ( w_dec_reg_dest         ), // [3] Decoded register destination
        .i_is_tax           ( w_is_tax               ), // [1] TAX instruction
        .i_is_tay           ( w_is_tay               ), // [1] TAY instruction
        .i_is_txa           ( w_is_txa               ), // [1] TXA instruction
        .i_is_tya           ( w_is_tya               ), // [1] TYA instruction
        .i_is_tsx           ( w_is_tsx               ), // [1] TSX instruction
        .i_is_txs           ( w_is_txs               ), // [1] TXS instruction
        .i_is_inx           ( w_is_inx               ), // [1] INX instruction
        .i_is_iny           ( w_is_iny               ), // [1] INY instruction
        .i_is_dex           ( w_is_dex               ), // [1] DEX instruction
        .i_is_dey           ( w_is_dey               ), // [1] DEY instruction
        //----------------------------------------------//-------------------------------
        // Register values                              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_reg_a            ( w_reg_a_q              ), // [D] Accumulator
        .i_reg_x            ( w_reg_x_q              ), // [D] X register
        .i_reg_y            ( w_reg_y_q              ), // [D] Y register
        .i_reg_sp           ( w_reg_sp_q             ), // [D] Stack pointer
        .i_op_lo            ( w_op_lo                ), // [D] Latched operand low byte
        .i_bus_rdata        ( w_bus_rdata            ), // [D] Latched bus read data
        //----------------------------------------------//-------------------------------
        // ALU control                                  // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_carry            ( w_reg_p_q[0]           ), // [1] Carry flag input
        .i_decimal          ( DECIMAL_ENABLE ? w_reg_p_q[3] : 1'b0 ), // [1] Decimal mode flag input
        .i_op               ( w_ctrl_alu_op          ), // [4] ALU operation select
        //----------------------------------------------//-------------------------------
        // Result and flags                             // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_y                ( w_alu_y                ), // [D] ALU result
        .o_n                ( w_alu_n                ), // [1] Negative flag
        .o_z                ( w_alu_z                ), // [1] Zero flag
        .o_c                ( w_alu_c                ), // [1] Carry flag
        .o_v                ( w_alu_v                ));// [1] Overflow flag

    mos_6502_address_unit
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .A                  ( A                      ), // Address bus width in bits
        .D                  ( D                      )) // Data bus width in bits
    u_address_unit                                      //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Base address inputs                          // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_pc               ( w_pc_q                 ), // [A] Program counter value
        .i_a                ( w_reg_a_q              ), // [D] Accumulator value
        .i_x                ( w_reg_x_q              ), // [D] X register value
        .i_y                ( w_reg_y_q              ), // [D] Y register value
        .i_sp               ( w_reg_sp_q             ), // [D] Stack pointer value
        .i_addr_mode        ( w_ctrl_addr_mode       ), // [3] Control addressing mode
        .i_op_lo            ( w_op_lo                ), // [D] Operand low byte
        .i_op_hi            ( w_op_hi                ), // [D] Operand high byte
        //----------------------------------------------//-------------------------------
        // Indexed final address inputs                 // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_ctrl_state       ( w_ctrl_state           ), // [5] Control FSM state
        .i_dec_addr_mode    ( w_dec_addr_mode        ), // [3] Decoded addressing mode
        .i_abs_x_mode       ( w_abs_x_mode           ), // [1] Absolute,X mode flag
        .i_abs_y_mode       ( w_abs_y_mode           ), // [1] Absolute,Y mode flag
        .i_izx_mode         ( w_izx_mode             ), // [1] IZX mode flag
        .i_izy_mode         ( w_izy_mode             ), // [1] IZY mode flag
        .i_ind_lo           ( w_ind_lo               ), // [D] Indirect pointer low byte
        .i_ind_hi           ( w_ind_hi               ), // [D] Indirect pointer high byte
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_addr             ( w_eff_addr             ), // [A] Base effective address
        .o_eff_addr_preliminary( w_eff_addr_preliminary ), // [A] Uncorrected indexed address
        .o_eff_addr_final   ( w_eff_addr_final       ), // [A] Indexed final address
        .o_page_cross       ( w_page_cross           ));// [1] Indexed page crossing

    mos_6502_branch_resolver
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .A                  ( A                      ), // Address bus width in bits
        .D                  ( D                      )) // Data bus width in bits
    u_branch_resolver                                   //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Ports                                        // Direction, width, description
        //----------------------------------------------//-------------------------------
        .i_pc               ( w_pc_q                 ), // [A] Program counter value
        .i_opcode           ( w_ir_opcode            ), // [D] Current opcode
        .i_op_lo            ( w_op_lo                ), // [D] Operand low byte
        .i_op_hi            ( w_op_hi                ), // [D] Operand high byte
        .i_ind_lo           ( w_ind_lo               ), // [D] Indirect low byte
        .i_ind_hi           ( w_ind_hi               ), // [D] Indirect high byte
        .i_instr_class      ( w_dec_instr_class      ), // [4] Decoded instruction class
        .i_addr_mode        ( w_dec_addr_mode        ), // [3] Decoded addressing mode
        .i_p                ( w_reg_p_q              ), // [D] Status register value
        .i_is_jump          ( w_dec_is_jump          ), // [1] Jump instruction flag
        .i_is_indirect_jump ( w_dec_is_indirect_jump ), // [1] Indirect jump flag
        .i_is_branch        ( w_dec_is_branch        ), // [1] Branch instruction flag
        .o_target_pc        ( w_branch_target        ), // [A] Branch/jump target address
        .o_is_branch_taken  ( w_branch_taken         ), // [1] Branch taken flag
        /* verilator lint_off PINCONNECTEMPTY */
        .o_is_jump          (                        ));// [1] Jump flag (unconnected)
        /* verilator lint_on PINCONNECTEMPTY */

    mos_6502_interrupt_unit u_interrupt_unit
    (   //----------------------------------------------//-------------------------------
        // Global Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low asynchronous reset
        //----------------------------------------------//-------------------------------
        // Control Signals                              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_irq_n            ( i_irq_n                ), // [1] Active-low IRQ input
        .i_nmi_n            ( i_nmi_n                ), // [1] Active-low NMI input
        .i_irq_enable       ( ~w_reg_p_q[2]          ), // [1] IRQ enable (I flag clear)
        .i_accept           ( w_ctrl_interrupt_accept ), // [1] Clear accepted NMI
        //----------------------------------------------//-------------------------------
        // Output Signals                               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_irq_pending      ( w_irq_pending          ), // [1] IRQ pending
        .o_nmi_pending      ( w_nmi_pending          ));// [1] NMI pending

    mos_6502_bus_interface
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .A                  ( A                      ), // Address bus width in bits
        .D                  ( D                      )) // Data bus width in bits
    u_bus_interface                                     //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Control and decode                           // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_ctrl_state       ( w_ctrl_state           ), // [5] Control FSM state
        .i_reset_vector_active( w_ctrl_reset_vector_active ), // [1] Reset vector mode
        .i_nmi_vector_active( w_ctrl_nmi_vector_active ), // [1] Select NMI vector
        .i_hardware_interrupt( w_ctrl_nmi_vector_active || w_ctrl_interrupt_accept ||
                               r_hw_interrupt         ), // [1] B flag clear
        .i_is_pha           ( w_is_pha               ), // [1] PHA instruction
        .i_is_php           ( w_is_php               ), // [1] PHP instruction
        .i_is_pla           ( w_is_pla               ), // [1] PLA instruction
        .i_is_plp           ( w_is_plp               ), // [1] PLP instruction
        .i_dec_is_stx       ( w_dec_is_stx           ), // [1] STX instruction
        .i_dec_is_sty       ( w_dec_is_sty           ), // [1] STY instruction
        .i_izx_mode         ( w_izx_mode             ), // [1] IZX addressing mode
        //----------------------------------------------//-------------------------------
        // Register values                              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_reg_a            ( w_reg_a_q              ), // [D] Accumulator
        .i_reg_x            ( w_reg_x_q              ), // [D] X register
        .i_reg_y            ( w_reg_y_q              ), // [D] Y register
        .i_reg_sp           ( w_reg_sp_q             ), // [D] Stack pointer
        .i_reg_p            ( w_reg_p_q              ), // [D] Processor status
        //----------------------------------------------//-------------------------------
        // Operand and address inputs                   // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_op_lo            ( w_op_lo                ), // [D] Latched operand low byte
        .i_op_hi            ( w_op_hi                ), // [D] Latched operand high byte
        .i_eff_addr_preliminary( w_eff_addr_preliminary ), // [A] Uncorrected indexed address
        .i_eff_addr_final   ( w_eff_addr_final       ), // [A] Indexed effective address
        .i_pc_stack_base    ( w_pc_stack_base        ), // [A] PC for stack push
        .i_rmw_q            ( w_rmw_q                ), // [D] Latched RMW result
        //----------------------------------------------//-------------------------------
        // Memory strobes and external bus              // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_mem_read         ( w_ctrl_mem_read        ), // [1] Memory read strobe
        .i_mem_write        ( w_ctrl_mem_write       ), // [1] Memory write strobe
        .i_read_data        ( i_dat                  ), // [D] External read data bus
        .o_addr             ( o_adr                  ), // [A] External address bus
        .o_write_data       ( o_dat                  ), // [D] External write data bus
        .o_rd_wr_n          ( o_rd_wr_n              ), // [1] Read/write pin (low=write)
        .o_data_to_cpu      ( w_bus_rdata            ));// [D] Read data to core

    mos_6502_status_register
    #(  //----------------------------------------------//-------------------------------
        // Parameters                                   // Descriptions
        //----------------------------------------------//-------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_status_register                                   //-------------------------------
    (   //----------------------------------------------//-------------------------------
        // Clocks and resets                            // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_clk              ( i_clk                  ), // [1] System clock
        .i_rst_n             ( i_rst_n                 ), // [1] Active-low reset
        .i_so_n             ( i_so_n                 ), // [1] SO input
        //----------------------------------------------//-------------------------------
        // Current state and ALU results               // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_reg_p            ( w_reg_p_q              ), // [D] Current P register
        .i_alu_y            ( w_alu_y                ), // [D] ALU result
        .i_alu_z            ( w_alu_z                ), // [1] ALU zero flag
        .i_alu_c            ( w_alu_c                ), // [1] ALU carry flag
        .i_alu_v            ( w_alu_v                ), // [1] ALU overflow flag
        .i_bus_rdata        ( w_bus_rdata            ), // [D] Bus read data
        //----------------------------------------------//-------------------------------
        // Instruction decode                           // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_instr_class      ( w_dec_instr_class      ), // [4] Decoded instruction class
        .i_is_pla           ( w_is_pla               ), // [1] PLA instruction
        .i_is_plp           ( w_is_plp               ), // [1] PLP instruction
        .i_is_clc           ( w_is_clc               ), // [1] CLC instruction
        .i_is_sec           ( w_is_sec               ), // [1] SEC instruction
        .i_is_clv           ( w_is_clv               ), // [1] CLV instruction
        .i_is_cli           ( w_is_cli               ), // [1] CLI instruction
        .i_is_sei           ( w_is_sei               ), // [1] SEI instruction
        .i_is_cld           ( w_is_cld               ), // [1] CLD instruction
        .i_is_sed           ( w_is_sed               ), // [1] SED instruction
        .i_is_status_ctl    ( w_is_status_ctl        ), // [1] Flag-ctrl instruction
        //----------------------------------------------//-------------------------------
        // Control unit                                 // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .i_ctrl_state       ( w_ctrl_state           ), // [5] Control FSM state
        .i_ctrl_we_p        ( w_ctrl_we_p            ), // [1] Control unit P write-enable
        //----------------------------------------------//-------------------------------
        // Outputs                                      // Size & Descriptions
        //----------------------------------------------//-------------------------------
        .o_p_next           ( w_p_next               ), // [D] Next P value
        .o_we_p             ( w_we_p                 ));// [1] P write-enable

    // An IRQ or NMI pushes P with B clear, BRK with B set. The accept pulse
    // lasts one cycle and the push comes four cycles later, so hold the
    // service type until the vector load (S_BRK_LOAD); NMI also has
    // w_ctrl_nmi_vector_active, IRQ had nothing and pushed B set.
    always_ff @(posedge i_clk, negedge i_rst_n) begin : HW_INTERRUPT_REG
        if (!i_rst_n)
            r_hw_interrupt <= 1'b0;
        else if (w_ctrl_interrupt_accept)
            r_hw_interrupt <= 1'b1;
        else if (w_ctrl_state == 5'd18)
            r_hw_interrupt <= 1'b0;
    end : HW_INTERRUPT_REG

endmodule : mos_6502
`default_nettype wire
