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
        // Type definitions
        //-----------------------------------------------------------------------------------
        typedef enum logic [3:0] {
            S_FETCH = 4'd0,
            S_PREFIX = 4'd1,
            S_DECODE = 4'd2,
            S_EXEC = 4'd3,
            S_MEM_RD = 4'd4,
            S_MEM_WR = 4'd5,
            S_IO_RD = 4'd6,
            S_IO_WR = 4'd7,
            S_HALT = 4'd8,
            S_OP_FETCH1 = 4'd9,
            S_OP_FETCH2 = 4'd10
        } state_t;

        typedef enum logic [4:0] {
            X_NOP = 5'd0,
            X_HALT = 5'd1,
            X_LD_R_R = 5'd2,
            X_LD_R_IMM8 = 5'd3,
            X_ADD_A_R = 5'd4,
            X_SUB_R = 5'd5,
            X_AND_R = 5'd6,
            X_XOR_R = 5'd7,
            X_OR_R = 5'd8,
            X_CP_R = 5'd9,
            X_INC_R = 5'd10,
            X_DEC_R = 5'd11,
            X_JP = 5'd12,
            X_JR = 5'd13,
            X_LD_A_MEM_HL = 5'd14,
            X_LD_MEM_HL_A = 5'd15,
            X_ADD_A_IMM8 = 5'd16,
            X_SUB_IMM8 = 5'd17,
            X_AND_IMM8 = 5'd18,
            X_XOR_IMM8 = 5'd19,
            X_OR_IMM8 = 5'd20,
            X_CP_IMM8 = 5'd21,
            X_LD_MEM_HL_IMM8 = 5'd22
        } exec_t;

        //-----------------------------------------------------------------------------------
        // Local nets
    //-----------------------------------------------------------------------------------

    state_t      r_state_q;                     // Current control state
    state_t      r_state_next;                  // Next control state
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
    exec_t        r_exec_q;
    exec_t        r_exec_next;
    logic [2:0]   r_dst_sel_q;
    logic [2:0]   r_src_sel_q;
    logic [1:0]   r_op_bytes_q;
    logic [2:0]   r_dst_sel_next;
    logic [2:0]   r_src_sel_next;
    logic [1:0]   r_op_bytes_next;
    logic         w_wait_stall;                 // Wait-state request (active when low)
    logic         w_int_request;                // Maskable interrupt request
    logic         w_nmi_request;                // Non-maskable interrupt request
    logic         w_busrq_request;              // Bus request request
    logic         w_is_prefix_opcode;
    logic         w_is_mem_rd_opcode;
    logic         w_is_mem_wr_opcode;
    logic         w_is_io_rd_opcode;
    logic         w_is_io_wr_opcode;
    logic         w_is_reg_alu_opcode;
    logic         w_is_block_op_opcode;
    logic         w_is_stack_op_opcode;
    logic         w_is_branch_op_opcode;
    logic         w_is_indexed_prefix;
    logic         w_is_cb_prefixed;
    logic         w_is_ed_prefixed;
    logic [7:0]   w_src_val;
    logic [7:0]   w_alu_src;
    logic [7:0]   w_dst_val;
    logic [15:0]  w_hl;
    logic [4:0]   w_dec_exec;
    logic [2:0]   w_dec_dst_sel;
    logic [2:0]   w_dec_src_sel;
    logic [1:0]   w_dec_op_bytes;
    logic [3:0]   w_dec_next_state;
    logic [3:0]   w_ctrl_state_next;
    logic [4:0]   w_ctrl_exec_next;
    logic [7:0]   w_ctrl_ir_next;
    logic [7:0]   w_ctrl_prefix_next;
    logic [15:0]  w_ctrl_pc_next;
    logic [2:0]   w_ctrl_dst_sel_next;
    logic [2:0]   w_ctrl_src_sel_next;
    logic [1:0]   w_ctrl_op_bytes_next;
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
    logic [7:0]   w_alu_flags;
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

    function automatic logic f_parity_even(input logic [7:0] value);
        f_parity_even = ~^value;
    endfunction

    assign w_wait_stall  = ~i_wait_n;
    assign w_int_request = ~i_int_n;
    assign w_nmi_request = ~i_nmi_n;
    assign w_busrq_request = ~i_busrq_n;
    assign w_is_prefix_opcode = (r_ir_q == 8'hDD) || (r_ir_q == 8'hFD) ||
                                (r_ir_q == 8'hED) || (r_ir_q == 8'hCB);
    assign w_is_cb_prefixed = (r_prefix_q == 8'hCB);
    assign w_is_ed_prefixed = (r_prefix_q == 8'hED);
    assign w_is_indexed_prefix = (r_prefix_q == 8'hDD) || (r_prefix_q == 8'hFD);
    assign w_is_mem_rd_opcode = (r_ir_q == 8'h3A) || (r_ir_q == 8'h2A) ||
                                (r_ir_q == 8'h7E) || (r_ir_q == 8'h46) ||
                                (r_ir_q == 8'h4E) || (r_ir_q == 8'h56) ||
                                (r_ir_q == 8'h5E) || (r_ir_q == 8'h66) ||
                                (r_ir_q == 8'h6E) || (r_ir_q == 8'h7C) ||
                                (r_ir_q == 8'h7D);
    assign w_is_mem_wr_opcode = (r_ir_q == 8'h32) || (r_ir_q == 8'h22) ||
                                (r_ir_q == 8'h70) || (r_ir_q == 8'h71) ||
                                (r_ir_q == 8'h72) || (r_ir_q == 8'h73) ||
                                (r_ir_q == 8'h74) || (r_ir_q == 8'h75) ||
                                (r_ir_q == 8'h77);
    assign w_is_io_rd_opcode = (r_ir_q == 8'hDB) ||
                               (w_is_ed_prefixed && (r_ir_q == 8'hA2 || r_ir_q == 8'hB2));
    assign w_is_io_wr_opcode = (r_ir_q == 8'hD3) ||
                               (w_is_ed_prefixed && (r_ir_q == 8'h92 || r_ir_q == 8'h93));
    assign w_is_reg_alu_opcode = (r_ir_q[7:6] == 2'b10) || (r_ir_q == 8'h04) ||
                                 (r_ir_q == 8'h0C) || (r_ir_q == 8'h14) ||
                                 (r_ir_q == 8'h1C) || (r_ir_q == 8'h24) ||
                                 (r_ir_q == 8'h2C) || (r_ir_q == 8'h34) ||
                                 (r_ir_q == 8'h3C);
    assign w_is_block_op_opcode = w_is_ed_prefixed &&
                                 ((r_ir_q == 8'hA0) || (r_ir_q == 8'hA1) ||
                                  (r_ir_q == 8'hA8) || (r_ir_q == 8'hA9) ||
                                  (r_ir_q == 8'hB0) || (r_ir_q == 8'hB1) ||
                                  (r_ir_q == 8'hB8) || (r_ir_q == 8'hB9));
    assign w_is_stack_op_opcode = (r_ir_q == 8'hC1) || (r_ir_q == 8'hD1) ||
                                 (r_ir_q == 8'hE1) || (r_ir_q == 8'hF1) ||
                                 (r_ir_q == 8'hC5) || (r_ir_q == 8'hD5) ||
                                 (r_ir_q == 8'hE5) || (r_ir_q == 8'hF5);
    assign w_is_branch_op_opcode = (r_ir_q == 8'h18) || (r_ir_q == 8'h20) ||
                                  (r_ir_q == 8'h28) || (r_ir_q == 8'h30) ||
                                  (r_ir_q == 8'h38) || (r_ir_q == 8'h10) ||
                                  (r_ir_q == 8'hC3) || (r_ir_q == 8'hC2) ||
                                  (r_ir_q == 8'hCA) || (r_ir_q == 8'hD2) ||
                                  (r_ir_q == 8'hDA) || (r_ir_q == 8'hE2) ||
                                  (r_ir_q == 8'hEA) || (r_ir_q == 8'hF2) ||
                                  (r_ir_q == 8'hFA);
    assign w_hl = {w_h_q, w_l_q};
    assign w_alu_src = ((r_exec_q == X_ADD_A_IMM8) || (r_exec_q == X_SUB_IMM8) ||
                        (r_exec_q == X_AND_IMM8) || (r_exec_q == X_XOR_IMM8) ||
                        (r_exec_q == X_OR_IMM8) || (r_exec_q == X_CP_IMM8)) ?
                        r_op_lo_q : w_src_val;

    z80_instruction_decode u_instruction_decode (
        .i_opcode     ( r_ir_q          ),
        .i_prefix     ( r_prefix_q      ),
        .o_exec       ( w_dec_exec      ),
        .o_dst_sel    ( w_dec_dst_sel   ),
        .o_src_sel    ( w_dec_src_sel   ),
        .o_op_bytes   ( w_dec_op_bytes  ),
        .o_next_state ( w_dec_next_state)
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
        .i_pc            ( r_pc_q          ),
        .i_hl            ( w_hl            ),
        .i_a             ( w_a_q           ),
        .i_op_lo         ( r_op_lo_q       ),
        .i_dat           ( i_dat           ),
        .i_busrq_request ( w_busrq_request ),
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
        .i_exec   ( r_exec_q     ),
        .i_a      ( w_a_q        ),
        .i_src    ( w_alu_src    ),
        .i_dst    ( w_dst_val    ),
        .i_f      ( w_f_q        ),
        .o_result ( w_alu_result ),
        .o_flags  ( w_alu_flags  )
    );

    z80_pc_control u_pc_control (
        .i_exec    ( r_exec_q      ),
        .i_pc      ( r_pc_q        ),
        .i_op_lo   ( r_op_lo_q     ),
        .i_op_hi   ( r_op_hi_q     ),
        .o_pc_we   ( w_pc_we       ),
        .o_pc_next ( w_pc_exec_next)
    );

    always @* begin : Z80_CONTROL
        r_state_next = S_FETCH;
        unique case (w_ctrl_state_next)
            4'd0: r_state_next = S_FETCH;
            4'd1: r_state_next = S_PREFIX;
            4'd2: r_state_next = S_DECODE;
            4'd3: r_state_next = S_EXEC;
            4'd4: r_state_next = S_MEM_RD;
            4'd5: r_state_next = S_MEM_WR;
            4'd6: r_state_next = S_IO_RD;
            4'd7: r_state_next = S_IO_WR;
            4'd8: r_state_next = S_HALT;
            4'd9: r_state_next = S_OP_FETCH1;
            4'd10: r_state_next = S_OP_FETCH2;
            default: r_state_next = S_FETCH;
        endcase
        r_pc_next = w_ctrl_pc_next;
        r_ir_next = w_ctrl_ir_next;
        r_prefix_next = w_ctrl_prefix_next;
        r_exec_next = X_NOP;
        unique case (w_ctrl_exec_next)
            5'd0:  r_exec_next = X_NOP;
            5'd1:  r_exec_next = X_HALT;
            5'd2:  r_exec_next = X_LD_R_R;
            5'd3:  r_exec_next = X_LD_R_IMM8;
            5'd4:  r_exec_next = X_ADD_A_R;
            5'd5:  r_exec_next = X_SUB_R;
            5'd6:  r_exec_next = X_AND_R;
            5'd7:  r_exec_next = X_XOR_R;
            5'd8:  r_exec_next = X_OR_R;
            5'd9:  r_exec_next = X_CP_R;
            5'd10: r_exec_next = X_INC_R;
            5'd11: r_exec_next = X_DEC_R;
            5'd12: r_exec_next = X_JP;
            5'd13: r_exec_next = X_JR;
            5'd14: r_exec_next = X_LD_A_MEM_HL;
            5'd15: r_exec_next = X_LD_MEM_HL_A;
            5'd16: r_exec_next = X_ADD_A_IMM8;
            5'd17: r_exec_next = X_SUB_IMM8;
            5'd18: r_exec_next = X_AND_IMM8;
            5'd19: r_exec_next = X_XOR_IMM8;
            5'd20: r_exec_next = X_OR_IMM8;
            5'd21: r_exec_next = X_CP_IMM8;
            5'd22: r_exec_next = X_LD_MEM_HL_IMM8;
            default: r_exec_next = X_NOP;
        endcase
        r_dst_sel_next = w_ctrl_dst_sel_next;
        r_src_sel_next = w_ctrl_src_sel_next;
        r_op_bytes_next = w_ctrl_op_bytes_next;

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

        w_rf_we_reg = 1'b0;
        w_rf_we_sel = 3'd0;
        w_rf_we_data = 8'h00;
        w_rf_we_a = 1'b0;
        w_rf_a_data = w_a_q;
        w_rf_we_f = 1'b0;
        w_rf_f_data = w_f_q;
        w_rf_we_i = 1'b0;
        w_rf_i_data = w_i_q;
        w_rf_we_r = 1'b1;
        w_rf_r_data = w_r_q + 8'd1;
        w_rf_we_sp = 1'b0;
        w_rf_sp_data = w_sp_q;
        w_rf_we_iff1 = 1'b0;
        w_rf_iff1_data = w_iff1_q;
        w_rf_we_iff2 = 1'b0;
        w_rf_iff2_data = w_iff2_q;
        w_rf_we_im = 1'b0;
        w_rf_im_data = w_im_q;

        if ((r_state_q == S_MEM_RD) && !w_wait_stall && (r_exec_q == X_LD_A_MEM_HL)) begin
            w_rf_we_a = 1'b1;
            w_rf_a_data = i_dat;
        end

        if (r_state_q == S_EXEC) begin
            unique case (r_exec_q)
                X_LD_R_R: begin
                    w_rf_we_reg = 1'b1;
                    w_rf_we_sel = r_dst_sel_q;
                    w_rf_we_data = w_src_val;
                end

                X_LD_R_IMM8: begin
                    w_rf_we_reg = 1'b1;
                    w_rf_we_sel = r_dst_sel_q;
                    w_rf_we_data = r_op_lo_q;
                end

                X_ADD_A_R, X_SUB_R, X_AND_R, X_XOR_R, X_OR_R: begin
                    w_rf_we_a = 1'b1;
                    w_rf_a_data = w_alu_result;
                    w_rf_we_f = 1'b1;
                    w_rf_f_data = w_alu_flags;
                end

                X_ADD_A_IMM8, X_SUB_IMM8, X_AND_IMM8, X_XOR_IMM8, X_OR_IMM8: begin
                    w_rf_we_a = 1'b1;
                    w_rf_a_data = w_alu_result;
                    w_rf_we_f = 1'b1;
                    w_rf_f_data = w_alu_flags;
                end

                X_CP_R: begin
                    w_rf_we_f = 1'b1;
                    w_rf_f_data = w_alu_flags;
                end

                X_CP_IMM8: begin
                    w_rf_we_f = 1'b1;
                    w_rf_f_data = w_alu_flags;
                end

                X_INC_R, X_DEC_R: begin
                    w_rf_we_reg = 1'b1;
                    w_rf_we_sel = r_dst_sel_q;
                    w_rf_we_data = w_alu_result;
                    w_rf_we_f = 1'b1;
                    w_rf_f_data = w_alu_flags;
                end

                default: begin
                end
            endcase
        end
    end

    always_ff @(posedge i_clk, negedge i_rstn) begin : Z80_TOP_LEVEL
        if (!i_rstn) begin
            r_state_q <= S_FETCH;
            r_pc_q <= '0;
            r_ir_q <= '0;
            r_prefix_q <= '0;
            r_op_lo_q <= '0;
            r_op_hi_q <= '0;
            r_exec_q <= X_NOP;
            r_dst_sel_q <= 3'd0;
            r_src_sel_q <= 3'd0;
            r_op_bytes_q <= 2'd0;
        end else begin
            r_state_q <= r_state_next;
            r_pc_q <= r_pc_next;
            r_ir_q <= r_ir_next;
            r_prefix_q <= r_prefix_next;
            r_exec_q <= r_exec_next;
            r_dst_sel_q <= r_dst_sel_next;
            r_src_sel_q <= r_src_sel_next;
            r_op_bytes_q <= r_op_bytes_next;

            if ((r_state_q == S_OP_FETCH1) && !w_wait_stall)
                r_op_lo_q <= i_dat;

            if ((r_state_q == S_OP_FETCH2) && !w_wait_stall)
                r_op_hi_q <= i_dat;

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

                    X_JP, X_JR: begin
                        if (w_pc_we)
                            r_pc_q <= w_pc_exec_next;
                    end

                    default: begin
                    end
                endcase
            end
        end
    end : Z80_TOP_LEVEL

endmodule : z80
`default_nettype wire
