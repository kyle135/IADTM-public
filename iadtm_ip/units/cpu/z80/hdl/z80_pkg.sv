//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_pkg.sv
//  Module:      z80_pkg
//  Description:
//      Shared Z80 state, execution, and register-select encodings used by the
//      top-level integration shell and helper submodules.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
package z80_pkg;

    //-----------------------------------------------------------------------------------
    //  Type definitions
    //-----------------------------------------------------------------------------------
    typedef logic [3:0] z80_state_t;
    typedef logic [4:0] z80_exec_t;
    typedef logic [2:0] z80_reg_sel_t;

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam z80_state_t S_FETCH     = 4'd0;
    localparam z80_state_t S_PREFIX    = 4'd1;
    localparam z80_state_t S_DECODE    = 4'd2;
    localparam z80_state_t S_EXEC      = 4'd3;
    localparam z80_state_t S_MEM_RD    = 4'd4;
    localparam z80_state_t S_MEM_WR    = 4'd5;
    localparam z80_state_t S_IO_RD     = 4'd6;
    localparam z80_state_t S_IO_WR     = 4'd7;
    localparam z80_state_t S_HALT      = 4'd8;
    localparam z80_state_t S_OP_FETCH1 = 4'd9;
    localparam z80_state_t S_OP_FETCH2 = 4'd10;

    localparam z80_exec_t X_NOP            = 5'd0;
    localparam z80_exec_t X_HALT           = 5'd1;
    localparam z80_exec_t X_LD_R_R         = 5'd2;
    localparam z80_exec_t X_LD_R_IMM8      = 5'd3;
    localparam z80_exec_t X_ADD_A_R        = 5'd4;
    localparam z80_exec_t X_SUB_R          = 5'd5;
    localparam z80_exec_t X_AND_R          = 5'd6;
    localparam z80_exec_t X_XOR_R          = 5'd7;
    localparam z80_exec_t X_OR_R           = 5'd8;
    localparam z80_exec_t X_CP_R           = 5'd9;
    localparam z80_exec_t X_INC_R          = 5'd10;
    localparam z80_exec_t X_DEC_R          = 5'd11;
    localparam z80_exec_t X_JP             = 5'd12;
    localparam z80_exec_t X_JR             = 5'd13;
    localparam z80_exec_t X_LD_A_MEM_HL    = 5'd14;
    localparam z80_exec_t X_LD_MEM_HL_A    = 5'd15;
    localparam z80_exec_t X_ADD_A_IMM8     = 5'd16;
    localparam z80_exec_t X_SUB_IMM8       = 5'd17;
    localparam z80_exec_t X_AND_IMM8       = 5'd18;
    localparam z80_exec_t X_XOR_IMM8       = 5'd19;
    localparam z80_exec_t X_OR_IMM8        = 5'd20;
    localparam z80_exec_t X_CP_IMM8        = 5'd21;
    localparam z80_exec_t X_LD_MEM_HL_IMM8 = 5'd22;
    localparam z80_exec_t X_JP_CC          = 5'd23;
    localparam z80_exec_t X_JR_CC          = 5'd24;
    localparam z80_exec_t X_LD_R_MEM_HL    = 5'd25;
    localparam z80_exec_t X_INC_MEM_HL     = 5'd26;
    localparam z80_exec_t X_DEC_MEM_HL     = 5'd27;
    localparam z80_exec_t X_LD_A_MEM_NN    = 5'd28;
    localparam z80_exec_t X_LD_MEM_NN_A    = 5'd29;
    localparam z80_exec_t X_JP_HL          = 5'd30;
    localparam z80_exec_t X_DJNZ           = 5'd31;

    localparam z80_reg_sel_t REG_B  = 3'd0;
    localparam z80_reg_sel_t REG_C  = 3'd1;
    localparam z80_reg_sel_t REG_D  = 3'd2;
    localparam z80_reg_sel_t REG_E  = 3'd3;
    localparam z80_reg_sel_t REG_H  = 3'd4;
    localparam z80_reg_sel_t REG_L  = 3'd5;
    localparam z80_reg_sel_t REG_HL = 3'd6;
    localparam z80_reg_sel_t REG_A  = 3'd7;

endpackage : z80_pkg
`default_nettype wire
