//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80.sv
//  Module:      z80
//  Description:
//      Minimal synthesizable top-level shell for a Z80-compatible CPU core.
//      This exposes the external bus and control pins so the internal fetch,
//      decode, execute, and bus-sequencing blocks can be wired in incrementally.
//
//  Date:        2026-06-15
//---------------------------------------------------------------------------------------
`default_nettype none
import z80_pkg::*;
module z80
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter integer A = 16,                   // Address bus width in bits
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock
    input  wire          i_rstn,                // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // External control inputs                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_wait_n,              // Active-low wait request
    input  wire          i_int_n,               // Active-low maskable interrupt request
    input  wire          i_nmi_n,               // Active-low non-maskable interrupt request
    input  wire          i_busrq_n,             // Active-low bus request
    //------------------------------------------//---------------------------------------
    // External data bus                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire  [D-1:0] i_dat,                 // Read data bus
    output logic [D-1:0] o_dat,                 // Write data bus
    output logic [A-1:0] o_adr,                 // Address bus
    //------------------------------------------//---------------------------------------
    // External control outputs                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic         o_m1_n,                // Machine cycle 1 (active-low)
    output logic         o_mreq_n,              // Memory request (active-low)
    output logic         o_iorq_n,              // I/O request (active-low)
    output logic         o_rd_n,                // Read strobe (active-low)
    output logic         o_wr_n,                // Write strobe (active-low)
    output logic         o_rfsh_n,              // Refresh strobe (active-low)
    output logic         o_halt_n,              // HALT status (active-low)
    output logic         o_busak_n              // Bus acknowledge (active-low)
);

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------

    z80_state_t  r_state_q;                     // Current control state
    z80_state_t  r_state_next;                  // Next control state
    logic [A-1:0] r_pc_q;                       // Program counter
    logic [A-1:0] r_pc_next;                    // Next program counter value
    logic [D-1:0] r_ir_q;                       // Latched opcode
    logic [D-1:0] r_ir_next;                    // Next opcode value
    logic [D-1:0] r_prefix_q;                   // Latched prefix byte
    logic [D-1:0] r_prefix_next;                // Next prefix byte value
    logic [D-1:0] w_a_q;
    logic [D-1:0] w_f_q;
    logic [D-1:0] w_b_q;
    logic [D-1:0] w_c_q;
    logic [D-1:0] w_d_q;
    logic [D-1:0] w_e_q;
    logic [D-1:0] w_h_q;
    logic [D-1:0] w_l_q;
    logic [D-1:0] w_i_q;
    logic [D-1:0] w_r_q;
    logic [A-1:0] w_sp_q;
    logic         w_iff1_q;
    logic         w_iff2_q;
    logic [1:0]   w_im_q;
    logic [D-1:0] r_op_lo_q;
    logic [D-1:0] r_op_hi_q;
    logic [D-1:0] r_mem_wr_data_q;
    z80_exec_t    r_exec_q;
    z80_exec_t    r_exec_next;
    logic [2:0]   r_dst_sel_q;
    logic [2:0]   r_src_sel_q;
    logic [1:0]   r_op_bytes_q;
    z80_rrpair_sel_t r_rrpair_sel_q;      // 16-bit register pair selector
    logic [2:0]   r_dst_sel_next;
    logic [2:0]   r_src_sel_next;
    logic [1:0]   r_op_bytes_next;
    z80_rrpair_sel_t r_rrpair_sel_next;    // Next register pair selector
    logic         w_wait_stall;                 // Wait-state request (active when low)
    logic         w_int_request;                // Maskable interrupt request
    logic         w_nmi_request;                // Non-maskable interrupt request
    logic         w_busrq_request;              // Bus request request
    logic [7:0]   w_src_val;
    logic [7:0]   w_alu_src;
    logic [7:0]   w_alu_dst;
    logic [7:0]   w_dst_val;
    logic [15:0]  w_hl;
    z80_exec_t    w_dec_exec;
    logic [2:0]   w_dec_dst_sel;
    logic [2:0]   w_dec_src_sel;
    logic [1:0]   w_dec_op_bytes;
    z80_rrpair_sel_t w_dec_rrpair_sel;     // Decoded register pair selector
    logic [3:0]   w_dec_next_state;
    logic [3:0]   w_ctrl_state_next;
    z80_exec_t    w_ctrl_exec_next;
    logic [7:0]   w_ctrl_ir_next;
    logic [7:0]   w_ctrl_prefix_next;
    logic [15:0]  w_ctrl_pc_next;
    logic [2:0]   w_ctrl_dst_sel_next;
    logic [2:0]   w_ctrl_src_sel_next;
    logic [1:0]   w_ctrl_op_bytes_next;
    z80_rrpair_sel_t w_ctrl_rrpair_sel_next; // Control unit register pair selector
    logic [7:0]   w_bus_dat;
    logic [15:0]  w_bus_adr;
    logic         w_bus_m1_n;
    logic         w_bus_mreq_n;
    logic         w_bus_iorq_n;
    logic         w_bus_rd_n;
    logic         w_bus_wr_n;
    logic         w_bus_rfsh_n;
    logic         w_bus_halt_n;
    logic         w_bus_busak_n;
    logic [7:0]   w_alu_result;
    logic [15:0]  w_alu_result_16;        // 16-bit ALU result
    logic [7:0]   w_alu_flags;
    logic         w_alu_write_a;
    logic         w_alu_write_flags;
    logic         w_alu_write_16;         // 16-bit result valid flag
    logic [15:0]  w_rr_pair;              // Currently selected 16-bit register pair
    logic [15:0]  w_push_data;            // 16-bit data to push on stack (rr pair or return PC)
    logic         w_rf_we_reg2;           // Second register write enable (for 16-bit pair low byte)
    logic [2:0]   w_rf_we_sel2;
    logic [7:0]   w_rf_we_data2;
    logic         w_pc_we;
    logic [15:0]  w_pc_exec_next;
    logic         w_rf_we_reg;
    logic [2:0]   w_rf_we_sel;
    logic [7:0]   w_rf_we_data;
    logic         w_rf_we_a;
    logic [7:0]   w_rf_a_data;
    logic         w_rf_we_f;
    logic [7:0]   w_rf_f_data;
    logic         w_rf_we_i;
    logic [7:0]   w_rf_i_data;
    logic         w_rf_we_r;
    logic [7:0]   w_rf_r_data;
    logic         w_rf_we_sp;
    logic [15:0]  w_rf_sp_data;
    logic         w_rf_we_iff1;
    logic         w_rf_iff1_data;
    logic         w_rf_we_iff2;
    logic         w_rf_iff2_data;
    logic         w_rf_we_im;
    logic [1:0]   w_rf_im_data;

    assign w_wait_stall  = ~i_wait_n;
    assign w_int_request = ~i_int_n;
    assign w_nmi_request = ~i_nmi_n;
    assign w_busrq_request = ~i_busrq_n;
    assign w_hl = {w_h_q, w_l_q};
    // Select current 16-bit register pair for ALU operations
    assign w_rr_pair = (r_rrpair_sel_q == RRPAIR_BC) ? {w_b_q, w_c_q} :
                       (r_rrpair_sel_q == RRPAIR_DE) ? {w_d_q, w_e_q} :
                       (r_rrpair_sel_q == RRPAIR_HL) ? w_hl :
                       w_sp_q;  // RRPAIR_SP
        // For CB BIT/SET/RES: src_sel encodes the bit position (0-7), not a register index
        assign w_alu_src = ((r_exec_q == X_BIT) || (r_exec_q == X_SET) || (r_exec_q == X_RES)) ?
                                             {5'b0, r_src_sel_q} :
                                             (((r_exec_q == X_ADD_A_R) || (r_exec_q == X_SUB_R) ||
                                                 (r_exec_q == X_AND_R) || (r_exec_q == X_XOR_R) ||
                                                 (r_exec_q == X_OR_R) || (r_exec_q == X_CP_R)) &&
                                                (r_src_sel_q == 3'd6) && (r_state_q == S_MEM_RD)) ? i_dat :
                                             ((r_exec_q == X_ADD_A_IMM8) || (r_exec_q == X_SUB_IMM8) ||
                                                (r_exec_q == X_AND_IMM8) || (r_exec_q == X_XOR_IMM8) ||
                                                (r_exec_q == X_OR_IMM8) || (r_exec_q == X_CP_IMM8)) ?
                                                r_op_lo_q : w_src_val;
        // Data to push: return address for CALL; {A,F} for PUSH AF (rrpair=11); register pair otherwise
        assign w_push_data = (r_exec_q == X_CALL)         ? r_pc_q         :
                                                 (r_rrpair_sel_q == RRPAIR_SP) ? {w_a_q, w_f_q} :
                                                 w_rr_pair;
    assign w_alu_dst = (((r_exec_q == X_INC_MEM_HL) || (r_exec_q == X_DEC_MEM_HL)) &&
                        (r_state_q == S_MEM_RD)) ? i_dat : w_dst_val;

    z80_instruction_decode u_instruction_decode (
        .i_opcode     ( r_ir_q           ),
        .i_prefix     ( r_prefix_q       ),
        .o_exec       ( w_dec_exec       ),
        .o_dst_sel    ( w_dec_dst_sel    ),
        .o_src_sel    ( w_dec_src_sel    ),
        .o_op_bytes   ( w_dec_op_bytes   ),
        .o_next_state ( w_dec_next_state ),
        .o_rrpair_sel ( w_dec_rrpair_sel )
    );

    z80_register_file u_register_file (
        .i_clk       ( i_clk          ),
        .i_rstn      ( i_rstn         ),
        .i_read_sel_a( r_src_sel_q    ),
        .i_read_sel_b( r_dst_sel_q    ),
        .o_read_a    ( w_src_val      ),
        .o_read_b    ( w_dst_val      ),
        .i_we_reg    ( w_rf_we_reg    ),
        .i_we_sel    ( w_rf_we_sel    ),
        .i_we_data   ( w_rf_we_data   ),
        .i_we_a      ( w_rf_we_a      ),
        .i_a_data    ( w_rf_a_data    ),
        .i_we_f      ( w_rf_we_f      ),
        .i_f_data    ( w_rf_f_data    ),
        .i_we_i      ( w_rf_we_i      ),
        .i_i_data    ( w_rf_i_data    ),
        .i_we_r      ( w_rf_we_r      ),
        .i_r_data    ( w_rf_r_data    ),
        .i_we_sp     ( w_rf_we_sp     ),
        .i_sp_data   ( w_rf_sp_data   ),
        .i_we_iff1   ( w_rf_we_iff1   ),
        .i_iff1_data ( w_rf_iff1_data ),
        .i_we_iff2   ( w_rf_we_iff2   ),
        .i_iff2_data ( w_rf_iff2_data ),
        .i_we_im     ( w_rf_we_im     ),
        .i_im_data   ( w_rf_im_data   ),
        .i_we_reg2   ( w_rf_we_reg2   ),
        .i_we_sel2   ( w_rf_we_sel2   ),
        .i_we_data2  ( w_rf_we_data2  ),
        .o_a         ( w_a_q          ),
        .o_f         ( w_f_q          ),
        .o_b         ( w_b_q          ),
        .o_c         ( w_c_q          ),
        .o_d         ( w_d_q          ),
        .o_e         ( w_e_q          ),
        .o_h         ( w_h_q          ),
        .o_l         ( w_l_q          ),
        .o_i         ( w_i_q          ),
        .o_r         ( w_r_q          ),
        .o_sp        ( w_sp_q         ),
        .o_iff1      ( w_iff1_q       ),
        .o_iff2      ( w_iff2_q       ),
        .o_im        ( w_im_q         )
    );

    z80_control_unit u_control_unit (
        .i_state         ( r_state_q           ),
        .i_exec          ( r_exec_q            ),
        .i_ir            ( r_ir_q              ),
        .i_prefix        ( r_prefix_q          ),
        .i_pc            ( r_pc_q              ),
        .i_dat           ( i_dat               ),
        .i_dst_sel       ( r_dst_sel_q         ),
        .i_src_sel       ( r_src_sel_q         ),
        .i_op_bytes      ( r_op_bytes_q        ),
        .i_wait_stall    ( w_wait_stall        ),
        .i_busrq_request ( w_busrq_request     ),
        .i_int_request   ( w_int_request       ),
        .i_nmi_request   ( w_nmi_request       ),
        .i_dec_exec      ( w_dec_exec          ),
        .i_dec_dst_sel   ( w_dec_dst_sel       ),
        .i_dec_src_sel   ( w_dec_src_sel       ),
        .i_dec_op_bytes  ( w_dec_op_bytes      ),
        .i_dec_next_state( w_dec_next_state    ),
        .o_state_next    ( w_ctrl_state_next   ),
        .o_exec_next     ( w_ctrl_exec_next    ),
        .o_ir_next       ( w_ctrl_ir_next      ),
        .o_prefix_next   ( w_ctrl_prefix_next  ),
        .o_pc_next       ( w_ctrl_pc_next      ),
        .o_dst_sel_next  ( w_ctrl_dst_sel_next ),
        .o_src_sel_next  ( w_ctrl_src_sel_next ),
        .o_op_bytes_next ( w_ctrl_op_bytes_next)
    );

    z80_bus_interface u_bus_interface (
        .i_state         ( r_state_q       ),
        .i_exec          ( r_exec_q        ),
        .i_src_sel       ( r_src_sel_q     ),
        .i_pc            ( r_pc_q          ),
        .i_hl            ( w_hl            ),
        .i_src_val       ( w_src_val       ),
        .i_op_lo         ( r_op_lo_q       ),
        .i_op_hi         ( r_op_hi_q       ),
        .i_mem_wr_data   ( r_mem_wr_data_q ),
        .i_dat           ( i_dat           ),
        .i_busrq_request ( w_busrq_request ),
        .i_sp            ( w_sp_q          ),
        .i_push_data     ( w_push_data     ),
        .o_dat           ( w_bus_dat       ),
        .o_adr           ( w_bus_adr       ),
        .o_m1_n          ( w_bus_m1_n      ),
        .o_mreq_n        ( w_bus_mreq_n    ),
        .o_iorq_n        ( w_bus_iorq_n    ),
        .o_rd_n          ( w_bus_rd_n      ),
        .o_wr_n          ( w_bus_wr_n      ),
        .o_rfsh_n        ( w_bus_rfsh_n    ),
        .o_halt_n        ( w_bus_halt_n    ),
        .o_busak_n       ( w_bus_busak_n   )
    );

    z80_alu u_alu (
        .i_exec        ( r_exec_q          ),
        .i_a           ( w_a_q             ),
        .i_src         ( w_alu_src         ),
        .i_dst         ( w_alu_dst         ),
        .i_f           ( w_f_q             ),
        .i_hl          ( w_hl              ),
        .i_rr          ( w_rr_pair         ),
        .o_result      ( w_alu_result      ),
        .o_result_16   ( w_alu_result_16   ),
        .o_flags       ( w_alu_flags       ),
        .o_write_a     ( w_alu_write_a     ),
        .o_write_flags ( w_alu_write_flags ),
        .o_write_16    ( w_alu_write_16    )
    );

    z80_pc_control u_pc_control (
        .i_exec    ( r_exec_q      ),
        .i_ir      ( r_ir_q        ),
        .i_hl      ( w_hl          ),
        .i_b       ( w_b_q         ),
        .i_f       ( w_f_q         ),
        .i_pc      ( r_pc_q        ),
        .i_op_lo   ( r_op_lo_q     ),
        .i_op_hi   ( r_op_hi_q     ),
        .o_pc_we   ( w_pc_we       ),
        .o_pc_next ( w_pc_exec_next)
    );

    z80_writeback_unit u_writeback_unit (
        .i_state         ( r_state_q         ),
        .i_exec          ( r_exec_q          ),
        .i_dst_sel       ( r_dst_sel_q       ),
        .i_src_sel       ( r_src_sel_q       ),
        .i_rrpair_sel    ( r_rrpair_sel_q    ),
        .i_src_val       ( w_src_val         ),
        .i_op_lo         ( r_op_lo_q         ),
        .i_op_hi         ( r_op_hi_q         ),
        .i_alu_result    ( w_alu_result      ),
        .i_alu_result_16 ( w_alu_result_16   ),
        .i_alu_flags     ( w_alu_flags       ),
        .i_alu_write_a   ( w_alu_write_a     ),
        .i_alu_write_flags( w_alu_write_flags),
        .i_alu_write_16  ( w_alu_write_16    ),
        .i_wait_stall    ( w_wait_stall      ),
        .i_dat           ( i_dat             ),
        .i_a_q           ( w_a_q             ),
        .i_f_q           ( w_f_q             ),
        .i_i_q           ( w_i_q             ),
        .i_r_q           ( w_r_q             ),
        .i_sp_q          ( w_sp_q            ),
        .i_iff1_q        ( w_iff1_q          ),
        .i_iff2_q        ( w_iff2_q          ),
        .i_im_q          ( w_im_q            ),
        .o_rf_we_reg     ( w_rf_we_reg       ),
        .o_rf_we_sel     ( w_rf_we_sel       ),
        .o_rf_we_data    ( w_rf_we_data      ),
        .o_rf_we_a       ( w_rf_we_a         ),
        .o_rf_a_data     ( w_rf_a_data       ),
        .o_rf_we_f       ( w_rf_we_f         ),
        .o_rf_f_data     ( w_rf_f_data       ),
        .o_rf_we_i       ( w_rf_we_i         ),
        .o_rf_i_data     ( w_rf_i_data       ),
        .o_rf_we_r       ( w_rf_we_r         ),
        .o_rf_r_data     ( w_rf_r_data       ),
        .o_rf_we_sp      ( w_rf_we_sp        ),
        .o_rf_sp_data    ( w_rf_sp_data      ),
        .o_rf_we_iff1    ( w_rf_we_iff1      ),
        .o_rf_iff1_data  ( w_rf_iff1_data    ),
        .o_rf_we_iff2    ( w_rf_we_iff2      ),
        .o_rf_iff2_data  ( w_rf_iff2_data    ),
        .o_rf_we_im      ( w_rf_we_im        ),
        .o_rf_im_data    ( w_rf_im_data      ),
        .o_rf_we_reg2    ( w_rf_we_reg2      ),
        .o_rf_we_sel2    ( w_rf_we_sel2      ),
        .o_rf_we_data2   ( w_rf_we_data2     )
    );

    always @* begin : Z80_CONTROL
        r_state_next = w_ctrl_state_next;
        r_pc_next = w_ctrl_pc_next;
        r_ir_next = w_ctrl_ir_next;
        r_prefix_next = w_ctrl_prefix_next;
        r_exec_next = w_ctrl_exec_next;
        r_dst_sel_next = w_ctrl_dst_sel_next;
        r_src_sel_next = w_ctrl_src_sel_next;
        r_op_bytes_next = w_ctrl_op_bytes_next;
        // rrpair_sel is decoded combinationally from the opcode; latch it when
        // transitioning through S_DECODE (where all other decoded fields are latched).
        // On all other states preserve the current value.
        r_rrpair_sel_next = (r_state_q == S_DECODE) ? w_dec_rrpair_sel : r_rrpair_sel_q;

        o_dat = w_bus_dat;
        o_adr = w_bus_adr;
        o_m1_n = w_bus_m1_n;
        o_mreq_n = w_bus_mreq_n;
        o_iorq_n = w_bus_iorq_n;
        o_rd_n = w_bus_rd_n;
        o_wr_n = w_bus_wr_n;
        o_rfsh_n = w_bus_rfsh_n;
        o_halt_n = w_bus_halt_n;
        o_busak_n = w_bus_busak_n;

    end

    always_ff @(posedge i_clk, negedge i_rstn) begin : Z80_TOP_LEVEL
        if (!i_rstn) begin
            r_state_q <= S_FETCH;
            r_pc_q <= '0;
            r_ir_q <= '0;
            r_prefix_q <= '0;
            r_op_lo_q <= '0;
            r_op_hi_q <= '0;
            r_mem_wr_data_q <= '0;
            r_exec_q <= X_NOP;
            r_dst_sel_q <= 3'd0;
            r_src_sel_q <= 3'd0;
            r_op_bytes_q <= 2'd0;
            r_rrpair_sel_q <= RRPAIR_BC;
        end else begin
            r_state_q <= r_state_next;
            r_pc_q <= r_pc_next;
            r_ir_q <= r_ir_next;
            r_prefix_q <= r_prefix_next;
            r_exec_q <= r_exec_next;
            r_dst_sel_q <= r_dst_sel_next;
            r_src_sel_q <= r_src_sel_next;
            r_op_bytes_q <= r_op_bytes_next;
            r_rrpair_sel_q <= r_rrpair_sel_next;

            if ((r_state_q == S_OP_FETCH1) && !w_wait_stall)
                r_op_lo_q <= i_dat;

            if ((r_state_q == S_OP_FETCH2) && !w_wait_stall)
                r_op_hi_q <= i_dat;

            // Stack pop: latch low byte (at SP) during first read cycle
            if ((r_state_q == S_STACK_RD1) && !w_wait_stall)
                r_op_lo_q <= i_dat;

            if ((r_state_q == S_MEM_RD) && !w_wait_stall &&
                ((r_exec_q == X_INC_MEM_HL) || (r_exec_q == X_DEC_MEM_HL)))
                r_mem_wr_data_q <= w_alu_result;

            if (r_state_q == S_EXEC) begin
                unique case (r_exec_q)
                    X_NOP: begin
                    end

                    X_HALT: begin
                    end

                    X_LD_R_R: begin
                    end

                    X_LD_R_IMM8: begin
                    end

                    X_ADD_A_R, X_SUB_R, X_AND_R, X_XOR_R, X_OR_R: begin
                    end

                    X_CP_R: begin
                    end

                    X_INC_R, X_DEC_R: begin
                    end

                    X_JP, X_JR, X_JP_CC, X_JR_CC, X_JP_HL, X_DJNZ: begin
                        if (w_pc_we)
                            r_pc_q <= w_pc_exec_next;
                    end

                    default: begin
                    end
                endcase
            end

            // CALL: after both stack writes, jump PC to call target {op_hi, op_lo}
            if ((r_state_q == S_STACK_WR2) && !w_wait_stall && (r_exec_q == X_CALL))
                r_pc_q <= {r_op_hi_q, r_op_lo_q};

            // RET: after both stack reads, restore PC from {high_byte_on_bus, latched_low_byte}
            if ((r_state_q == S_STACK_RD2) && !w_wait_stall && (r_exec_q == X_RET))
                r_pc_q <= {i_dat, r_op_lo_q};
        end
    end : Z80_TOP_LEVEL

endmodule : z80
`default_nettype wire
