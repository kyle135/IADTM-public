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
    parameter integer D = 8                     // Data bus width in bits
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire          i_clk,                 // System clock (phi2)
    input  wire          i_rstn,                // Active-low asynchronous reset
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

    //---------------------------------------------------------------------------------------
    //  Local parameters
    //---------------------------------------------------------------------------------------
    localparam logic [3:0] CLS_STA = 4'd3;
    localparam logic [3:0] CLS_STX = 4'd4;
    localparam logic [3:0] CLS_STY = 4'd5;

    //---------------------------------------------------------------------------------------
    // Local nets
    //---------------------------------------------------------------------------------------
    logic [A-1:0] w_pc_q;
    logic [A-1:0] w_pc_next;
    logic         w_pc_inc;
    logic         w_pc_load;

    logic [D-1:0] w_ir_opcode;
    logic         w_ir_valid;
    logic         w_ir_load;

    logic [3:0]   w_dec_alu_op;
    logic [2:0]   w_dec_addr_mode;
    logic [3:0]   w_dec_instr_class;
    logic [2:0]   w_dec_reg_dest;
    logic         w_dec_is_write;
    logic         w_dec_is_rmw;
    logic         w_dec_is_branch;
    logic         w_dec_is_jump;
    logic         w_dec_is_indirect_jump;

    // Store instruction detection
    logic         w_dec_is_sta;
    logic         w_dec_is_stx;
    logic         w_dec_is_sty;

    logic         w_ctrl_mem_read;
    logic         w_ctrl_mem_write;
    logic         w_ctrl_we_a;
    logic         w_ctrl_we_x;
    logic         w_ctrl_we_y;
    logic         w_ctrl_we_sp;
    logic         w_ctrl_we_p;
    logic         w_ctrl_op_lo_load;
    logic         w_ctrl_op_hi_load;
    logic         w_ctrl_ind_lo_load;
    logic         w_ctrl_ind_hi_load;
    logic [3:0]   w_ctrl_alu_op;
    logic [2:0]   w_ctrl_addr_mode;
    logic [4:0]   w_ctrl_state;

    logic [D-1:0] w_reg_a_q;
    logic [D-1:0] w_reg_x_q;
    logic [D-1:0] w_reg_y_q;
    logic [D-1:0] w_reg_sp_q;
    logic [D-1:0] w_reg_p_q;

    logic [D-1:0] w_alu_y;
    logic         w_alu_n;
    logic         w_alu_z;
    logic         w_alu_c;
    logic         w_alu_v;
    logic [D-1:0] c_p_next_carry;
    // ALU input A: for implied register ops the source comes from rhs; otherwise use accumulator.
    // CPX uses X; CPY uses Y as the compare source — only when ALU op is CMP (4'h7).
    // For RMW, input A is the memory operand from the bus.
    logic [D-1:0] w_alu_a;
    logic         w_is_clc;
    logic         w_is_sec;
    logic         w_is_clv;
    logic         w_is_cli;
    logic         w_is_sei;
    logic         w_is_cld;
    logic         w_is_sed;
    logic         w_is_status_ctl;

    logic [A-1:0] w_eff_addr;
    logic [D-1:0] w_bus_rdata;
    logic         w_is_jsr;
    logic         w_is_rts;
    logic         w_is_brk;
    logic         w_is_rti;
    logic         w_irq_pending;
    logic         w_nmi_pending;
    logic [D-1:0] w_alu_rhs;
    logic [D-1:0] w_reg_a_d;
    logic [D-1:0] w_bus_wdata;
    logic [A-1:0] w_pc_stack_base;
    logic [A-1:0] w_pc_return;
    logic [D-1:0] w_p_next;
    logic [D-1:0] r_op_lo_q;
    logic [D-1:0] r_op_hi_q;
    logic [D-1:0] r_ind_lo_q;
    logic [D-1:0] r_ind_hi_q;
    logic [D-1:0] r_rmw_q;          // Latched RMW ALU result for S_RMW_WRITE
    logic         w_unused_phi1;
    logic         r_so_n_q;
    logic         w_so_fall;
    logic         w_we_p;
    logic         w_is_pha;
    logic         w_is_pla;
    logic         w_is_php;
    logic         w_is_plp;
    logic         w_is_tax;
    logic         w_is_txa;
    logic         w_is_tay;
    logic         w_is_tya;
    logic         w_is_tsx;
    logic         w_is_txs;
    logic         w_is_inx;
    logic         w_is_iny;
    logic         w_is_dex;
    logic         w_is_dey;
    logic [D-1:0] w_flag_source;
    logic [A-1:0] w_stack_addr;
    logic [A-1:0] w_bus_addr;
    logic [D-1:0] w_sp_next;
    logic [A-1:0] w_branch_target;
    logic         w_branch_taken;
    logic         w_abs_x_mode;
    logic         w_abs_y_mode;
    logic         w_izx_mode;
    logic         w_izy_mode;
    logic         w_use_indexed_eff;
    logic [A-1:0] w_eff_addr_final;

    //---------------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //---------------------------------------------------------------------------------------
    assign w_dec_is_sta = (w_dec_instr_class == CLS_STA);
    assign w_dec_is_stx = (w_dec_instr_class == CLS_STX);
    assign w_dec_is_sty = (w_dec_instr_class == CLS_STY);

    // For RMW instructions (S_RMW_EXECUTE=23) the ALU operand is the bus data just read.
    // For CPX/CPY the compare source is X or Y, not the accumulator.
    assign w_alu_a = (w_ctrl_state == 5'd23)                              ? w_bus_rdata  // RMW: memory operand
                   : (w_is_tax || w_is_tay || w_is_txa || w_is_tya || w_is_tsx ||
                      w_is_inx || w_is_iny || w_is_dex || w_is_dey)       ? w_alu_rhs
                   : (w_ctrl_alu_op == 4'h7 && w_dec_reg_dest == 3'd1)    ? w_reg_x_q   // CPX
                   : (w_ctrl_alu_op == 4'h7 && w_dec_reg_dest == 3'd2)    ? w_reg_y_q   // CPY
                   : w_reg_a_q;
    assign w_alu_rhs      = ((w_ctrl_state == 5'd6) && !w_dec_is_branch) ? w_bus_rdata  // load writeback
                          : (w_ctrl_state == 5'd23)                      ? w_bus_rdata  // RMW execute
                          : (w_is_tax || w_is_tay)                           ? w_reg_a_q
                          : (w_is_txa || w_is_txs || w_is_inx || w_is_dex)  ? w_reg_x_q
                          : (w_is_tya || w_is_iny || w_is_dey)               ? w_reg_y_q
                          : (w_is_tsx)                                        ? w_reg_sp_q
                          : r_op_lo_q;
    assign w_is_pha       = (w_ir_opcode == 8'h48);
    assign w_is_pla       = (w_ir_opcode == 8'h68);
    assign w_is_php       = (w_ir_opcode == 8'h08);
    assign w_is_plp       = (w_ir_opcode == 8'h28);
    assign w_is_tax       = (w_ir_opcode == 8'hAA);
    assign w_is_txa       = (w_ir_opcode == 8'h8A);
    assign w_is_tay       = (w_ir_opcode == 8'hA8);
    assign w_is_tya       = (w_ir_opcode == 8'h98);
    assign w_is_tsx       = (w_ir_opcode == 8'hBA);
    assign w_is_txs       = (w_ir_opcode == 8'h9A);
    assign w_is_inx       = (w_ir_opcode == 8'hE8);
    assign w_is_iny       = (w_ir_opcode == 8'hC8);
    assign w_is_dex       = (w_ir_opcode == 8'hCA);
    assign w_is_dey       = (w_ir_opcode == 8'h88);
    assign w_is_jsr       = (w_ir_opcode == 8'h20);
    assign w_is_rts       = (w_ir_opcode == 8'h60);
    assign w_is_brk       = (w_ir_opcode == 8'h00);
    assign w_is_rti       = (w_ir_opcode == 8'h40);
    assign w_abs_x_mode   = (w_ir_opcode == 8'h1E) || (w_ir_opcode == 8'h3E) || (w_ir_opcode == 8'h5E) ||
                            (w_ir_opcode == 8'h7D) || (w_ir_opcode == 8'h9D) || (w_ir_opcode == 8'hBC) ||
                            (w_ir_opcode == 8'hBD) || (w_ir_opcode == 8'hDD) || (w_ir_opcode == 8'hFE);
    assign w_abs_y_mode   = (w_ir_opcode == 8'h19) || (w_ir_opcode == 8'h39) || (w_ir_opcode == 8'h59) ||
                            (w_ir_opcode == 8'h79) || (w_ir_opcode == 8'h99) || (w_ir_opcode == 8'hB9) ||
                            (w_ir_opcode == 8'hBE) || (w_ir_opcode == 8'hD9) || (w_ir_opcode == 8'hF9);
    assign w_izx_mode     = (w_ir_opcode == 8'h01) || (w_ir_opcode == 8'h21) || (w_ir_opcode == 8'h41) ||
                            (w_ir_opcode == 8'h61) || (w_ir_opcode == 8'h81) || (w_ir_opcode == 8'hA1) ||
                            (w_ir_opcode == 8'hC1) || (w_ir_opcode == 8'hE1);
    assign w_izy_mode     = (w_ir_opcode == 8'h11) || (w_ir_opcode == 8'h31) || (w_ir_opcode == 8'h51) ||
                            (w_ir_opcode == 8'h71) || (w_ir_opcode == 8'h91) || (w_ir_opcode == 8'hB1) ||
                            (w_ir_opcode == 8'hD1) || (w_ir_opcode == 8'hF1);
    // Only apply indexed/indirect final addressing in execute/read/writeback phases;
    // operand-fetch phases must keep using PC-driven addressing.
    assign w_use_indexed_eff = (w_ctrl_state == 5'd5) || (w_ctrl_state == 5'd6) ||
                               (w_ctrl_state == 5'd23) || (w_ctrl_state == 5'd24) ||
                               (w_ctrl_state == 5'd30);
    assign w_eff_addr_final = (w_use_indexed_eff && (w_izx_mode || w_izy_mode)) ? ({r_ind_hi_q, r_ind_lo_q} + (w_izy_mode ? A'(w_reg_y_q) : A'(16'd0)))
                            : (w_use_indexed_eff && (w_dec_addr_mode == 3'd7) && w_abs_x_mode) ? ({r_op_hi_q, r_op_lo_q} + A'(w_reg_x_q))
                            : (w_use_indexed_eff && (w_dec_addr_mode == 3'd7) && w_abs_y_mode) ? ({r_op_hi_q, r_op_lo_q} + A'(w_reg_y_q))
                            : w_eff_addr;
    assign w_flag_source  = (w_is_pla || w_is_plp) ? w_bus_rdata : w_alu_y;
    assign w_reg_a_d      = (w_is_pla || w_is_plp) ? w_bus_rdata : w_alu_y;
    assign w_is_clc       = (w_ir_opcode == 8'h18);
    assign w_is_sec       = (w_ir_opcode == 8'h38);
    assign w_is_clv       = (w_ir_opcode == 8'hB8);
    assign w_is_cli       = (w_ir_opcode == 8'h58);
    assign w_is_sei       = (w_ir_opcode == 8'h78);
    assign w_is_cld       = (w_ir_opcode == 8'hD8);
    assign w_is_sed       = (w_ir_opcode == 8'hF8);
    assign w_is_status_ctl = w_is_clc || w_is_sec || w_is_clv || w_is_cli ||
                             w_is_sei || w_is_cld || w_is_sed;
    assign w_pc_next      = ((w_ctrl_state == 5'd5) && w_dec_is_jump) ? w_eff_addr_final
                           : ((w_ctrl_state == 5'd6) && w_dec_is_branch) ? (w_branch_taken ? w_branch_target : w_pc_q)
                           : (w_ctrl_state == 5'd9)  ? w_eff_addr_final
                           : (w_ctrl_state == 5'd12) ? w_pc_return
                           : (w_ctrl_state == 5'd18) ? {r_op_hi_q, r_op_lo_q}
                           : (w_ctrl_state == 5'd22) ? {r_op_hi_q, r_op_lo_q}
                           : (w_ctrl_state == 5'd27) ? {r_ind_hi_q, r_ind_lo_q}
                           : (w_pc_q + A'(16'd1));
    assign w_pc_stack_base = (w_is_brk ? (w_pc_q + A'(16'd1)) : (w_pc_q - A'(16'd1)));
    assign w_pc_return     = (w_is_rts ? ({r_op_hi_q, r_op_lo_q} + A'(16'd1))
                             : ({r_op_hi_q, r_op_lo_q}));
    assign w_bus_addr      = ((w_ctrl_state == 5'd5) && (w_is_pha || w_is_php))
                            ? {8'h01, w_reg_sp_q}
                            : ((w_ctrl_state == 5'd5) && (w_is_pla || w_is_plp))
                            ? {8'h01, (w_reg_sp_q + D'(8'd1))}
                            : (w_ctrl_state == 5'd7 || w_ctrl_state == 5'd8 ||
                               w_ctrl_state == 5'd13 || w_ctrl_state == 5'd14 ||
                               w_ctrl_state == 5'd15)
                            ? {8'h01, w_reg_sp_q}
                            : (w_ctrl_state == 5'd10 || w_ctrl_state == 5'd11 ||
                               w_ctrl_state == 5'd19 || w_ctrl_state == 5'd20 ||
                               w_ctrl_state == 5'd21)
                            ? {8'h01, (w_reg_sp_q + D'(8'd1))}
                            : (w_ctrl_state == 5'd16)
                            ? 16'hFFFE
                            : (w_ctrl_state == 5'd17)
                            ? 16'hFFFF
                            : (w_ctrl_state == 5'd25)
                            ? {r_op_hi_q, r_op_lo_q}
                            : (w_ctrl_state == 5'd26)
                            ? {r_op_hi_q, (r_op_lo_q + D'(8'd1))}
                            : (w_ctrl_state == 5'd28)
                            ? (w_izx_mode ? {8'h00, (r_op_lo_q + w_reg_x_q)}
                                          : {8'h00, r_op_lo_q})
                            : (w_ctrl_state == 5'd29)
                            ? (w_izx_mode ? {8'h00, (r_op_lo_q + w_reg_x_q + D'(8'd1))}
                                          : {8'h00, (r_op_lo_q + D'(8'd1))})
                            : w_eff_addr_final;
    assign w_bus_wdata    = ((w_ctrl_state == 5'd5) && w_is_php)
                            ? (w_reg_p_q | 8'h30)
                            : ((w_ctrl_state == 5'd5) && w_is_pha)
                            ? w_reg_a_q
                            : ((w_ctrl_state == 5'd5) && w_dec_is_stx)
                            ? w_reg_x_q        // STX: write X register
                            : ((w_ctrl_state == 5'd5) && w_dec_is_sty)
                            ? w_reg_y_q        // STY: write Y register
                            : (w_ctrl_state == 5'd7)
                            ? w_pc_stack_base[15:8]
                            : (w_ctrl_state == 5'd8)
                            ? w_pc_stack_base[7:0]
                            : (w_ctrl_state == 5'd13)
                            ? w_pc_stack_base[15:8]
                            : (w_ctrl_state == 5'd14)
                            ? w_pc_stack_base[7:0]
                            : (w_ctrl_state == 5'd15)
                            ? (w_reg_p_q | 8'h30)
                            : (w_ctrl_state == 5'd24)
                            ? r_rmw_q         // RMW write-back: latched ALU result
                            : w_reg_a_q;
    assign w_sp_next      = w_is_txs ? w_alu_y
                          : (((w_ctrl_state == 5'd5) && (w_is_pha || w_is_pla || w_is_php || w_is_plp)) ||
                             w_ctrl_state == 5'd7 || w_ctrl_state == 5'd8 ||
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

    always_comb begin : P_NEXT_DECODE
        c_p_next_carry = w_reg_p_q;

        c_p_next_carry[7] = w_flag_source[7];
        c_p_next_carry[5] = 1'b1;
        c_p_next_carry[1] = ((w_is_pla || w_is_plp) ? (w_bus_rdata == '0) : w_alu_z);
        c_p_next_carry[6] = w_reg_p_q[6];

        case (w_dec_instr_class)
            4'd6, 4'd7: begin
                // ADC/SBC are the arithmetic ops that drive V from ALU overflow.
                c_p_next_carry[6] = w_alu_v;
            end

            4'd12: begin
                // BIT copies operand bit 6 into V.
                c_p_next_carry[6] = w_flag_source[6];
            end

            default: begin
                c_p_next_carry[6] = w_reg_p_q[6];
            end
        endcase

        case (w_dec_instr_class)
            4'd6, 4'd7, 4'd11, 4'd13, 4'd14, 4'd15: begin
                c_p_next_carry[0] = w_alu_c;
            end

            default: begin
                c_p_next_carry[0] = w_reg_p_q[0];
            end
        endcase

        if (w_is_clc)
            c_p_next_carry[0] = 1'b0;
        else if (w_is_sec)
            c_p_next_carry[0] = 1'b1;

        if (w_is_clv)
            c_p_next_carry[6] = 1'b0;

        if (w_is_cli)
            c_p_next_carry[2] = 1'b0;
        else if (w_is_sei)
            c_p_next_carry[2] = 1'b1;

        if (w_is_cld)
            c_p_next_carry[3] = 1'b0;
        else if (w_is_sed)
            c_p_next_carry[3] = 1'b1;

        if (w_is_status_ctl) begin
            c_p_next_carry[7] = w_reg_p_q[7];
            c_p_next_carry[1] = w_reg_p_q[1];
        end

        if (w_ctrl_state == 5'd19 || w_is_plp)
            c_p_next_carry = w_bus_rdata;
    end : P_NEXT_DECODE

    assign w_so_fall      = r_so_n_q && ~i_so_n;
    assign w_we_p         = w_ctrl_we_p || w_so_fall;
    assign w_p_next       = w_so_fall ? {c_p_next_carry[7], 1'b1, c_p_next_carry[5:0]}
                                     : c_p_next_carry;
    assign o_sync         = w_ir_load;
    assign o_phi2_stopped = ~i_ready_n;
    assign w_unused_phi1    = i_phi1;

    //---------------------------------------------------------------------------------------
    // Sequential logic
    //---------------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rstn) begin : OPERAND_REGS
        if (!i_rstn) begin
            r_op_lo_q    <= '0;
            r_op_hi_q    <= '0;
            r_ind_lo_q   <= '0;
            r_ind_hi_q   <= '0;
            r_rmw_q      <= '0;
            r_so_n_q     <= 1'b1;
        end else begin
            r_so_n_q <= i_so_n;
            if (w_ctrl_op_lo_load)
                r_op_lo_q <= w_bus_rdata;
            if (w_ctrl_op_hi_load)
                r_op_hi_q <= w_bus_rdata;
            if (w_ctrl_ind_lo_load)
                r_ind_lo_q <= w_bus_rdata;
            if (w_ctrl_ind_hi_load)
                r_ind_hi_q <= w_bus_rdata;
            // Latch ALU result at end of S_RMW_EXECUTE so S_RMW_WRITE can write it back
            if (w_ctrl_state == 5'd23)
                r_rmw_q <= w_alu_y;
        end
    end : OPERAND_REGS

    //---------------------------------------------------------------------------------------
    // Module instances
    //---------------------------------------------------------------------------------------
    mos_6502_program_counter
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( A                      )) // Address bus width in bits
    u_program_counter                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk                  ), // [I][1]   System clock
        .i_rstn             ( i_rstn                 ), // [I][1]   Active-low asynchronous reset
        .i_inc              ( w_pc_inc               ), // [I][1]   Increment program counter
        .i_load             ( w_pc_load              ), // [I][1]   Load program counter
        .i_next_pc          ( w_pc_next              ), // [I][A]   Next program counter value
        .o_pc               ( w_pc_q                 )); // [O][A]   Current program counter

    mos_6502_instruction_register
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_instruction_register                             //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk                  ), // [I][1]   System clock
        .i_rstn             ( i_rstn                 ), // [I][1]   Active-low asynchronous reset
        .i_load             ( w_ir_load              ), // [I][1]   Load instruction register
        .i_data             ( w_bus_rdata            ), // [I][D]   Fetched opcode data
        .o_opcode           ( w_ir_opcode            ), // [O][D]   Latched opcode
        .o_ir_valid         ( w_ir_valid             )); // [O][1]   Instruction register valid

    mos_6502_decoder_full
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_decoder                                          //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_opcode           ( w_ir_opcode            ), // [I][D]   Opcode to decode
        .o_alu_op           ( w_dec_alu_op           ), // [O][4]   Decoded ALU operation
        .o_addr_mode        ( w_dec_addr_mode        ), // [O][3]   Decoded addressing mode
        .o_instr_class      ( w_dec_instr_class      ), // [O][4]   Decoded instruction class
        .o_reg_dest         ( w_dec_reg_dest         ), // [O][3]   Decoded register destination
        .o_is_write         ( w_dec_is_write         ), // [O][1]   Store instruction flag
        .o_is_rmw           ( w_dec_is_rmw           ), // [O][1]   Read-modify-write flag
        .o_is_branch        ( w_dec_is_branch        ), // [O][1]   Branch instruction flag
        .o_is_jump          ( w_dec_is_jump          ), // [O][1]   Jump instruction flag
        .o_is_indirect_jump ( w_dec_is_indirect_jump )); // [O][1]   Indirect jump flag

    mos_6502_control_unit
    u_control_unit                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk                  ), // [I][1]   System clock
        .i_rstn             ( i_rstn                 ), // [I][1]   Active-low asynchronous reset
        .i_m2               ( i_m2_ext               ), // [I][1]   External M2 phase gate
        .i_ready_n          ( i_ready_n              ), // [I][1]   Active-low wait-state request
        .i_ir_valid         ( w_ir_valid             ), // [I][1]   Instruction register valid
        .i_irq_pending      ( w_irq_pending          ), // [I][1]   IRQ pending
        .i_nmi_pending      ( w_nmi_pending          ), // [I][1]   NMI pending
        .i_opcode           ( w_ir_opcode            ), // [I][D]   Current opcode
        .i_is_branch        ( w_dec_is_branch        ), // [I][1]   Branch instruction flag
        .i_is_jump          ( w_dec_is_jump          ), // [I][1]   Jump instruction flag
        .i_is_store         ( w_dec_is_write         ), // [I][1]   Store instruction flag
        .i_is_rmw           ( w_dec_is_rmw           ), // [I][1]   Read-modify-write flag
        .i_dec_alu_op       ( w_dec_alu_op           ), // [I][4]   Decoded ALU operation
        .i_addr_mode        ( w_dec_addr_mode        ), // [I][3]   Decoded addressing mode
        .i_reg_dest         ( w_dec_reg_dest         ), // [I][3]   Decoded register destination
        .o_pc_inc           ( w_pc_inc               ), // [O][1]   Increment program counter
        .o_pc_load          ( w_pc_load              ), // [O][1]   Load program counter
        .o_ir_load          ( w_ir_load              ), // [O][1]   Load instruction register
        .o_mem_read         ( w_ctrl_mem_read        ), // [O][1]   Memory read strobe
        .o_mem_write        ( w_ctrl_mem_write       ), // [O][1]   Memory write strobe
        .o_we_a             ( w_ctrl_we_a            ), // [O][1]   Write-enable accumulator
        .o_we_x             ( w_ctrl_we_x            ), // [O][1]   Write-enable X register
        .o_we_y             ( w_ctrl_we_y            ), // [O][1]   Write-enable Y register
        .o_we_sp            ( w_ctrl_we_sp           ), // [O][1]   Write-enable stack pointer
        .o_we_p             ( w_ctrl_we_p            ), // [O][1]   Write-enable status register
        .o_op_lo_load       ( w_ctrl_op_lo_load      ), // [O][1]   Load operand low byte
        .o_op_hi_load       ( w_ctrl_op_hi_load      ), // [O][1]   Load operand high byte
        .o_ind_lo_load      ( w_ctrl_ind_lo_load     ), // [O][1]   Load indirect low byte
        .o_ind_hi_load      ( w_ctrl_ind_hi_load     ), // [O][1]   Load indirect high byte
        .o_alu_op           ( w_ctrl_alu_op          ), // [O][4]   ALU operation select
        .o_addr_mode        ( w_ctrl_addr_mode       ), // [O][3]   Addressing mode select
        .o_state            ( w_ctrl_state           )); // [O][5]   Control FSM state

    mos_6502_register_file
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_register_file                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk                  ), // [I][1]   System clock
        .i_rstn             ( i_rstn                 ), // [I][1]   Active-low asynchronous reset
        .i_we_a             ( w_ctrl_we_a            ), // [I][1]   Write-enable accumulator
        .i_we_x             ( w_ctrl_we_x            ), // [I][1]   Write-enable X register
        .i_we_y             ( w_ctrl_we_y            ), // [I][1]   Write-enable Y register
        .i_we_sp            ( w_ctrl_we_sp           ), // [I][1]   Write-enable stack pointer
        .i_we_p             ( w_we_p                 ), // [I][1]   Write-enable status register
        .i_a                ( w_reg_a_d              ), // [I][D]   Accumulator write data
        .i_x                ( w_alu_y                ), // [I][D]   X register write data
        .i_y                ( w_alu_y                ), // [I][D]   Y register write data
        .i_sp               ( w_sp_next              ), // [I][D]   Stack pointer write data
        .i_p                ( w_p_next               ), // [I][D]   Status register write data
        .o_a                ( w_reg_a_q              ), // [O][D]   Accumulator value
        .o_x                ( w_reg_x_q              ), // [O][D]   X register value
        .o_y                ( w_reg_y_q              ), // [O][D]   Y register value
        .o_sp               ( w_reg_sp_q             ), // [O][D]   Stack pointer value
        .o_p                ( w_reg_p_q              )); // [O][D]   Status register value

    mos_6502_alu
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( D                      )) // Data bus width in bits
    u_alu                                              //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_a                ( w_alu_a                ), // [I][D]   ALU operand A
        .i_b                ( w_alu_rhs              ), // [I][D]   ALU operand B
        .i_carry            ( w_reg_p_q[0]           ), // [I][1]   Carry flag input
        .i_decimal          ( w_reg_p_q[3]           ), // [I][1]   Decimal mode flag input
        .i_op               ( w_ctrl_alu_op          ), // [I][4]   ALU operation select
        .o_y                ( w_alu_y                ), // [O][D]   ALU result
        .o_n                ( w_alu_n                ), // [O][1]   Negative flag
        .o_z                ( w_alu_z                ), // [O][1]   Zero flag
        .o_c                ( w_alu_c                ), // [O][1]   Carry flag
        .o_v                ( w_alu_v                )); // [O][1]   Overflow flag

    mos_6502_address_unit
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( A                      ), // Address bus width in bits
        .D                  ( D                      )) // Data bus width in bits
    u_address_unit                                     //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_pc               ( w_pc_q                 ), // [I][A]   Program counter value
        .i_a                ( w_reg_a_q              ), // [I][D]   Accumulator value
        .i_x                ( w_reg_x_q              ), // [I][D]   X register value
        .i_y                ( w_reg_y_q              ), // [I][D]   Y register value
        .i_sp               ( w_reg_sp_q             ), // [I][D]   Stack pointer value
        .i_addr_mode        ( w_ctrl_addr_mode       ), // [I][3]   Addressing mode select
        .i_op_lo            ( r_op_lo_q              ), // [I][D]   Operand low byte
        .i_op_hi            ( r_op_hi_q              ), // [I][D]   Operand high byte
        .o_addr             ( w_eff_addr             )); // [O][A]   Effective address

    mos_6502_branch_resolver
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( A                      ), // Address bus width in bits
        .D                  ( D                      )) // Data bus width in bits
    u_branch_resolver                                  //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_pc               ( w_pc_q                 ), // [I][A]   Program counter value
        .i_opcode           ( w_ir_opcode            ), // [I][D]   Current opcode
        .i_op_lo            ( r_op_lo_q              ), // [I][D]   Operand low byte
        .i_op_hi            ( r_op_hi_q              ), // [I][D]   Operand high byte
        .i_ind_lo           ( r_ind_lo_q             ), // [I][D]   Indirect low byte
        .i_ind_hi           ( r_ind_hi_q             ), // [I][D]   Indirect high byte
        .i_instr_class      ( w_dec_instr_class      ), // [I][4]   Decoded instruction class
        .i_addr_mode        ( w_dec_addr_mode        ), // [I][3]   Decoded addressing mode
        .i_p                ( w_reg_p_q              ), // [I][D]   Status register value
        .i_is_jump          ( w_dec_is_jump          ), // [I][1]   Jump instruction flag
        .i_is_indirect_jump ( w_dec_is_indirect_jump ), // [I][1]   Indirect jump flag
        .i_is_branch        ( w_dec_is_branch        ), // [I][1]   Branch instruction flag
        .o_target_pc        ( w_branch_target        ), // [O][A]   Branch/jump target address
        .o_is_branch_taken  ( w_branch_taken         ), // [O][1]   Branch taken flag
        .o_is_jump          (                        )); // [O][1]   Jump flag (unconnected)

    mos_6502_interrupt_unit
    u_interrupt_unit                                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_clk              ( i_clk                  ), // [I][1]   System clock
        .i_rstn             ( i_rstn                 ), // [I][1]   Active-low asynchronous reset
        .i_irq_n            ( i_irq_n                ), // [I][1]   Active-low IRQ input
        .i_nmi_n            ( i_nmi_n                ), // [I][1]   Active-low NMI input
        .i_irq_enable       ( ~w_reg_p_q[2]          ), // [I][1]   IRQ enable (I flag clear)
        .o_irq_pending      ( w_irq_pending          ), // [O][1]   IRQ pending
        .o_nmi_pending      ( w_nmi_pending          )); // [O][1]   NMI pending

    mos_6502_bus_interface
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .A                  ( A                      ), // Address bus width in bits
        .D                  ( D                      )) // Data bus width in bits
    u_bus_interface                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Ports                                   // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_addr             ( w_bus_addr             ), // [I][A]   Bus address from core
        .i_write_data       ( w_bus_wdata            ), // [I][D]   Write data from core
        .i_mem_read         ( w_ctrl_mem_read        ), // [I][1]   Memory read strobe
        .i_mem_write        ( w_ctrl_mem_write       ), // [I][1]   Memory write strobe
        .i_read_data        ( i_dat                  ), // [I][D]   External read data bus
        .o_addr             ( o_adr                  ), // [O][A]   External address bus
        .o_write_data       ( o_dat                  ), // [O][D]   External write data bus
        .o_rd_wr_n          ( o_rd_wr_n              ), // [O][1]   Read/write pin (low=write)
        .o_data_to_cpu      ( w_bus_rdata            )); // [O][D]   Read data to core

endmodule : mos_6502
`default_nettype wire
