//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        mos_6502_control_unit.sv
//  Module:      mos_6502_control_unit
//  Description:
//      Microcycle and control-state machine for the MOS 6502 skeleton. This
//      version drives fetch/decode/execute sequencing for a minimal opcode set.
//
//  Date:        2026-06-10
//---------------------------------------------------------------------------------------
`default_nettype none
module mos_6502_control_unit
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter bit RW_DURING_STALL = 1'b0        // 1: o_mem_write stays high through an i_ready_n stall
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_clk,                   // System clock
    input  wire        i_rst_n,                  // Active-low asynchronous reset
    //------------------------------------------//---------------------------------------
    // Inputs                                   // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire        i_m2,                    // 6502 phase-two gate
    input  wire        i_ready_n,               // Active-low wait-state request
    input  wire        i_ir_valid,              // Instruction register valid
    input  wire        i_irq_pending,           // IRQ pending qualifier
    input  wire        i_nmi_pending,           // NMI pending qualifier
    input  wire  [7:0] i_opcode,                // Current instruction opcode
    input  wire        i_is_branch,             // Branch-class instruction
    input  wire        i_branch_taken,          // Branch condition is true
    input  wire        i_branch_page_cross,     // Taken branch crosses a page
    input  wire        i_is_jump,               // Jump-class instruction
    input  wire        i_is_store,              // Store-class instruction
    input  wire        i_is_rmw,               // Read-modify-write class instruction
    input  wire        i_abs_indexed,           // Absolute indexed addressing mode
    input  wire        i_izy_mode,              // Indirect indexed addressing mode
    input  wire        i_page_cross,            // Indexed access crosses a page
    input  wire  [3:0] i_dec_alu_op,            // Decoder-selected ALU opcode
    input  wire  [2:0] i_addr_mode,             // Decoder-selected address mode
    input  wire  [2:0] i_reg_dest,              // Destination register from decoder
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic       o_pc_inc,                // Program counter increment
    output logic       o_pc_load,               // Program counter load
    output logic       o_ir_load,               // Instruction register load
    output logic       o_mem_read,              // Memory read strobe
    output logic       o_mem_write,             // Memory write strobe
    output logic       o_we_a,                  // Register A write enable
    output logic       o_we_x,                  // Register X write enable
    output logic       o_we_y,                  // Register Y write enable
    output logic       o_we_sp,                 // Register SP write enable
    output logic       o_we_p,                  // Register P write enable
    output logic       o_op_lo_load,            // Operand low-byte latch enable
    output logic       o_op_hi_load,            // Operand high-byte latch enable
    output logic [3:0] o_alu_op,                // ALU opcode to datapath
    output logic       o_ind_lo_load,           // Indirect target low-byte latch enable
    output logic       o_ind_hi_load,           // Indirect target high-byte latch enable
    output logic       o_reset_vector_active,   // High while startup is fetching reset vector
    output logic       o_interrupt_accept,      // Interrupt accepted at fetch boundary
    output logic       o_nmi_vector_active,     // Select the NMI vector for current service
    output logic       o_nmi_hijack,            // NMI took over a BRK/IRQ sequence's vector
    output logic       o_nmi_hijack_take,       // Pulse: that NMI is consumed
    output logic [2:0] o_addr_mode,             // Address mode to address unit
    output logic [4:0] o_state                  // Current control state
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [2:0] AM_IMPLIED   = 3'd0;
    localparam logic [2:0] AM_IMMEDIATE = 3'd1;

    localparam logic [2:0] REG_A    = 3'd0;
    localparam logic [2:0] REG_X    = 3'd1;
    localparam logic [2:0] REG_Y    = 3'd2;
    localparam logic [2:0] REG_SP   = 3'd3;
    localparam logic [2:0] REG_NONE = 3'd7;
    localparam logic [2:0] AM_ZP        = 3'd2;
    localparam logic [2:0] AM_ZPX       = 3'd3;
    localparam logic [2:0] AM_ZPY       = 3'd4;
    localparam logic [2:0] AM_IZX       = 3'd5;
    localparam logic [2:0] AM_IZY       = 3'd6;
    localparam logic [2:0] AM_ABSOLUTE  = 3'd7;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [4:0] {
        S_RESET       = 5'd0,    // Reset entry; also an IRQ/NMI's dummy read of PC
        S_FETCH       = 5'd1,
        S_DECODE      = 5'd2,
        S_OP_LO       = 5'd3,
        S_OP_HI       = 5'd4,
        S_EXECUTE_0   = 5'd5,
        S_WRITEBACK   = 5'd6,
        S_JSR_PUSH_HI = 5'd7,
        S_JSR_PUSH_LO = 5'd8,
        S_JSR_LOAD    = 5'd9,
        S_RTS_POP_LO  = 5'd10,
        S_RTS_POP_HI  = 5'd11,
        S_RTS_LOAD    = 5'd12,
        S_BRK_PUSH_HI = 5'd13,
        S_BRK_PUSH_LO = 5'd14,
        S_BRK_PUSH_P  = 5'd15,
        S_BRK_VEC_LO  = 5'd16,
        S_BRK_VEC_HI  = 5'd17,
        S_BRK_LOAD    = 5'd18,
        S_RTI_POP_P   = 5'd19,
        S_RTI_POP_LO  = 5'd20,
        S_RTI_POP_HI  = 5'd21,
        S_RTI_LOAD    = 5'd22,
        S_RMW_EXECUTE = 5'd23,   // RMW: ALU op on bus data
        S_RMW_WRITE   = 5'd24,   // RMW: write result back to memory
        S_IND_READ_LO = 5'd25,   // JMP indirect: read low byte of target
        S_IND_READ_HI = 5'd26,   // JMP indirect: read high byte of target
        S_IND_LOAD    = 5'd27,   // JMP indirect: load PC with target
        S_IZ_PTR_LO   = 5'd28,   // (zp,X)/(zp),Y: read pointer low
        S_IZ_PTR_HI   = 5'd29,   // (zp,X)/(zp),Y: read pointer high
        S_IZ_DATA     = 5'd30,   // (zp,X)/(zp),Y: final data read/write
        S_STACK_DUMMY = 5'd31    // RTS/PLA/PLP: dummy read of the stack at S
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    state_t r_state;                    // FSM current state
    state_t c_state_nxt;                // FSM next state
    logic   w_ready_stall;              // READY-driven core stall qualifier
    logic   r_reset_vector_active;      // Startup reset-vector sequencing flag
    logic   r_nmi_vector_active;        // Latched interrupt service type
    logic   r_nmi_hijack;               // NMI arrived during a BRK/IRQ push: use its vector
    logic   w_nmi_hijack_now;           // NMI pending in a hijackable BRK/IRQ cycle
    logic   w_nmi_hijack_take;
    logic   r_no_poll;                  // First fetch after an interrupt sequence: no poll
    logic   w_int_req;                  // Interrupt request seen at an opcode fetch
    logic   r_branch_delay;             // Fetch after a taken, non-page-crossing branch
    logic   r_int_req_prev;             // Interrupt request one cycle earlier
    logic   w_unused;                   // Sink for unused input ports

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign o_state = r_state;
    assign w_ready_stall = ~i_ready_n;
    assign o_reset_vector_active = r_reset_vector_active;
    // An NMI that becomes pending while a BRK or IRQ sequence is still pushing, or
    // in its vector-low cycle, hijacks it: the vector comes from $FFFA (the low
    // byte too, as the address is chosen in that cycle), the stacked P keeps that
    // sequence's B bit, and the NMI is consumed. That is five cycles of BRK
    // (cpu_interrupts_v2 2-nmi_and_brk, 3-nmi_and_irq).
    assign w_nmi_hijack_now  = i_nmi_pending &&
                               !r_nmi_vector_active && !r_nmi_hijack && !r_reset_vector_active &&
                               ((r_state == S_BRK_PUSH_HI) || (r_state == S_BRK_PUSH_LO) ||
                                (r_state == S_BRK_PUSH_P)  || (r_state == S_BRK_VEC_LO));
    assign w_nmi_hijack_take = i_m2 && !w_ready_stall && w_nmi_hijack_now;
    assign o_nmi_vector_active = r_nmi_vector_active || r_nmi_hijack ||
                                 ((r_state == S_BRK_VEC_LO) && w_nmi_hijack_now);
    // The 6502 does not poll interrupts at the end of a BRK/IRQ/NMI sequence, so the
    // handler's first instruction always runs before another interrupt is taken
    // (an NMI arriving in BRK's last cycles is taken after the handler's SEC in
    // 2-nmi_and_brk).
    // A taken branch that stays in its page does not poll in its last cycle: an
    // interrupt arriving then waits until after the next instruction
    // (cpu_interrupts_v2 5-branch_delays_irq), so that fetch polls the request
    // as it stood a cycle earlier.
    assign w_int_req = (r_branch_delay ? r_int_req_prev : (i_nmi_pending || i_irq_pending)) &&
                       !r_no_poll;
    assign o_nmi_hijack        = r_nmi_hijack;
    assign o_nmi_hijack_take   = w_nmi_hijack_take;
    // Sink unused input port to silence UNUSED lint (no functional effect)
    assign w_unused = &{1'b0, i_is_jump};

    always_comb begin : NEXT_STATE_DECODE
        c_state_nxt = r_state;

        if (w_ready_stall) begin
            c_state_nxt = r_state;
        end else begin

            case (r_state)
                // On reset, fetch reset vector bytes at FFFC/FFFD via BRK vector
                // microstates, then load PC and continue with normal fetch.
                // Reset is the BRK sequence with its three pushes turned into
                // reads (S still decrements, from $00 to $FD), then the vector:
                // 7 cycles before the first opcode fetch, as on the NMOS 6502.
                // An IRQ or NMI runs the 6502's sequence: the discarded opcode
                // fetch, a dummy read of PC (S_RESET), three pushes, then the
                // vector in cycles 6-7 as BRK does, so an NMI can hijack it
                // through the same cycles (cpu_interrupts_v2 3-nmi_and_irq).
                S_RESET:      c_state_nxt = S_BRK_PUSH_HI;
                S_FETCH: begin
                    if (w_int_req)
                        c_state_nxt = S_RESET;
                    else if (i_m2)
                        c_state_nxt = S_DECODE;
                    else
                        c_state_nxt = S_FETCH;
                end

                S_DECODE: begin
                    if ((i_opcode == 8'h00) || (i_opcode == 8'h48) || (i_opcode == 8'h08) ||
                        (i_opcode == 8'h68) || (i_opcode == 8'h28) || (i_opcode == 8'h60) ||
                        (i_opcode == 8'h40)) begin
                        // NMOS 6502 cycle counts: PHA/PHP 3, PLA/PLP 4, RTS 6, RTI 6.
                        // PLA, PLP and RTS read the stack at S once (a dummy read)
                        // before pulling; RTI goes straight to its three pulls and
                        // S_RTI_LOAD; none of them runs S_EXECUTE_0's ALU write of P.
                        if (i_opcode == 8'h00)
                            c_state_nxt = S_BRK_PUSH_HI;
                        else if ((i_opcode == 8'h68) || (i_opcode == 8'h28) || (i_opcode == 8'h60))
                            c_state_nxt = S_STACK_DUMMY;
                        else if (i_opcode == 8'h40)
                            c_state_nxt = S_RTI_POP_P;
                        else
                            c_state_nxt = S_EXECUTE_0;
                    end
                    else case (i_addr_mode)
                        AM_IMMEDIATE: begin
                            if (i_is_branch && i_branch_taken)
                                c_state_nxt = S_EXECUTE_0;
                            else
                                c_state_nxt = S_FETCH;
                        end
                        AM_ZP:        c_state_nxt = S_EXECUTE_0;
                        AM_ZPX,
                        AM_ZPY:       c_state_nxt = S_OP_LO;
                        AM_IZX:       c_state_nxt = S_EXECUTE_0;
                        AM_IZY:       c_state_nxt = S_IZ_PTR_LO;
                        AM_ABSOLUTE:  c_state_nxt = S_OP_HI;
                        default:      c_state_nxt = S_FETCH;
                    endcase
                end

                S_OP_LO:     c_state_nxt = S_EXECUTE_0;
                // JSR is 6 cycles: opcode, low byte, high byte, push PCH, push PCL,
                // load PC. It skips S_EXECUTE_0, whose ALU write would change P.
                // JMP abs (3 cycles) loads PC from {high byte, low byte} in this
                // cycle; JMP (ind) (5) goes straight to its pointer reads.
                S_OP_HI: begin
                    if (i_opcode == 8'h20)
                        c_state_nxt = S_JSR_PUSH_HI;
                    else if (i_opcode == 8'h4C)
                        c_state_nxt = S_FETCH;
                    else if (i_opcode == 8'h6C)
                        c_state_nxt = S_IND_READ_LO;
                    else
                        c_state_nxt = S_EXECUTE_0;
                end
                S_STACK_DUMMY: c_state_nxt = (i_opcode == 8'h60) ? S_RTS_POP_LO : S_EXECUTE_0;

                S_EXECUTE_0: begin
                    if (i_is_branch) begin
                        if (i_branch_page_cross)
                            c_state_nxt = S_WRITEBACK;
                        else
                            c_state_nxt = S_FETCH;
                    end
                    else if (i_opcode == 8'h4C)
                        c_state_nxt = S_FETCH;
                    else if (i_opcode == 8'h20)
                        c_state_nxt = S_JSR_PUSH_HI;
                    else if (i_opcode == 8'h60)
                        c_state_nxt = S_RTS_POP_LO;
                    else if (i_opcode == 8'h00)
                        c_state_nxt = S_BRK_PUSH_HI;
                    else if (i_opcode == 8'h40)
                        c_state_nxt = S_RTI_POP_P;
                    else if (i_opcode == 8'h6C)
                        c_state_nxt = S_IND_READ_LO;
                    else if (i_addr_mode == AM_IZX)
                        c_state_nxt = S_IZ_PTR_LO;
                    else if (i_is_store && i_abs_indexed)
                        c_state_nxt = S_WRITEBACK;
                    else if (i_is_store)
                        c_state_nxt = S_FETCH;
                    else if (i_is_rmw && i_abs_indexed)
                        c_state_nxt = S_WRITEBACK;
                    else if (i_is_rmw)
                        c_state_nxt = S_RMW_EXECUTE;
                    else if (i_abs_indexed && i_page_cross)
                        c_state_nxt = S_WRITEBACK;
                    else
                        c_state_nxt = S_FETCH;
                end

                S_WRITEBACK: begin
                    if (i_is_rmw)
                        c_state_nxt = S_RMW_EXECUTE;
                    else
                        c_state_nxt = S_FETCH;
                end
                S_JSR_PUSH_HI: c_state_nxt = S_JSR_PUSH_LO;
                S_JSR_PUSH_LO: c_state_nxt = S_JSR_LOAD;
                S_JSR_LOAD:    c_state_nxt = S_FETCH;
                S_RTS_POP_LO:  c_state_nxt = S_RTS_POP_HI;
                S_RTS_POP_HI:  c_state_nxt = S_RTS_LOAD;
                S_RTS_LOAD:    c_state_nxt = S_FETCH;
                S_BRK_PUSH_HI: c_state_nxt = S_BRK_PUSH_LO;
                S_BRK_PUSH_LO: c_state_nxt = S_BRK_PUSH_P;
                S_BRK_PUSH_P:  c_state_nxt = S_BRK_VEC_LO;
                S_BRK_VEC_LO:  c_state_nxt = S_BRK_VEC_HI;
                // BRK, IRQ and NMI (7 cycles) load PC from the vector in this
                // cycle; reset, which starts at S_RESET, uses S_BRK_LOAD.
                S_BRK_VEC_HI:  c_state_nxt = r_reset_vector_active ? S_BRK_LOAD : S_FETCH;
                S_BRK_LOAD:    c_state_nxt = S_FETCH;
                S_RTI_POP_P:   c_state_nxt = S_RTI_POP_LO;
                S_RTI_POP_LO:  c_state_nxt = S_RTI_POP_HI;
                S_RTI_POP_HI:  c_state_nxt = S_RTI_LOAD;
                S_RTI_LOAD:    c_state_nxt = S_FETCH;
                S_RMW_EXECUTE: c_state_nxt = S_RMW_WRITE;
                S_RMW_WRITE:   c_state_nxt = S_FETCH;
                S_IND_READ_LO: c_state_nxt = S_IND_READ_HI;
                S_IND_READ_HI: c_state_nxt = S_FETCH;     // loads PC from {high, low}
                S_IND_LOAD:    c_state_nxt = S_FETCH;
                S_IZ_PTR_LO:   c_state_nxt = S_IZ_PTR_HI;
                S_IZ_PTR_HI:   c_state_nxt = S_IZ_DATA;

                S_IZ_DATA: begin
                    if (i_is_store && (i_addr_mode == AM_IZX))
                        c_state_nxt = S_FETCH;            // STA (zp,X) writes here: 6 cycles
                    // (zp),Y stores and read-modify-writes (the unofficial SLO..ISB)
                    // always take the fix-up cycle; loads only on a page cross.
                    else if (i_is_store || (i_izy_mode && (i_page_cross || i_is_rmw)))
                        c_state_nxt = S_WRITEBACK;
                    else if (i_is_rmw)
                        c_state_nxt = S_RMW_EXECUTE;
                    else
                        c_state_nxt = S_FETCH;
                end

                default:       c_state_nxt = S_FETCH;
            endcase
        end
    end : NEXT_STATE_DECODE

    // o_mem_write only drives the R/W pin. With RW_DURING_STALL the pin shows a write
    // for the whole stalled cycle, so a wait-stating bus can tell a write from a read
    // before it releases the core (the NES's DMC DMA decides its halt from it in the same
    // cycle); nothing inside the core commits. It is gated outside OUTPUT_DECODE so the
    // pin does not depend on i_ready_n when RW_DURING_STALL is set.
    logic c_mem_write;
    assign o_mem_write = c_mem_write && (RW_DURING_STALL || !w_ready_stall);

    always_comb begin : OUTPUT_DECODE
        o_pc_inc      = 1'b0;
        o_pc_load     = 1'b0;
        o_ir_load     = 1'b0;
        o_mem_read    = 1'b0;
        c_mem_write   = 1'b0;
        o_we_a        = 1'b0;
        o_we_x        = 1'b0;
        o_we_y        = 1'b0;
        o_we_sp       = 1'b0;
        o_we_p        = 1'b0;
        o_op_lo_load  = 1'b0;
        o_op_hi_load  = 1'b0;
        o_ind_lo_load = 1'b0;
        o_ind_hi_load = 1'b0;
        o_interrupt_accept = 1'b0;
        o_alu_op      = i_dec_alu_op;
        o_addr_mode   = i_addr_mode;

        case (r_state)
            S_FETCH: begin
                o_addr_mode = AM_IMPLIED;
                o_mem_read  = i_m2;
                o_ir_load   = i_m2 && !w_int_req;
                o_pc_inc    = i_m2 && !w_int_req;
                o_interrupt_accept = i_m2 && !w_ready_stall && w_int_req;
            end

            S_RESET: begin
                // IRQ/NMI dummy read: the address is PC, not the interrupted
                // instruction's operand (a stray $2002 read would clear vblank).
                o_addr_mode = AM_IMPLIED;
                o_mem_read  = i_m2 && !r_reset_vector_active;
            end

            S_DECODE: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
                o_pc_inc     = i_m2 && ((i_addr_mode != AM_IMPLIED) || (i_opcode == 8'h00));
                o_op_lo_load = i_m2 && (i_addr_mode != AM_IMPLIED);

                if ((i_addr_mode == AM_IMMEDIATE) && !i_is_branch) begin
                    o_we_a = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_A);
                    o_we_x = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_X);
                    o_we_y = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_Y);
                    o_we_p = 1'b1;
                end else if (i_addr_mode == AM_IMPLIED) begin
                    if ((i_opcode == 8'h18) || (i_opcode == 8'h38) || (i_opcode == 8'h58) ||
                        (i_opcode == 8'h78) || (i_opcode == 8'hB8) || (i_opcode == 8'hD8) ||
                        (i_opcode == 8'hF8)) begin
                        o_we_p = 1'b1;
                    end else if ((i_opcode == 8'hAA) || (i_opcode == 8'hA8)) begin
                        o_we_x = (i_opcode == 8'hAA);
                        o_we_y = (i_opcode == 8'hA8);
                        o_we_p = 1'b1;
                    end else if ((i_opcode == 8'h8A) || (i_opcode == 8'h98)) begin
                        o_we_a = 1'b1;
                        o_we_p = 1'b1;
                    end else if (i_opcode == 8'hBA) begin
                        o_we_x = 1'b1;
                        o_we_p = 1'b1;
                    end else if (i_opcode == 8'h9A) begin
                        o_we_sp = 1'b1;
                    end else if ((i_opcode == 8'hE8) || (i_opcode == 8'hC8) ||
                                 (i_opcode == 8'hCA) || (i_opcode == 8'h88)) begin
                        o_we_x = (i_opcode == 8'hE8) || (i_opcode == 8'hCA);
                        o_we_y = (i_opcode == 8'hC8) || (i_opcode == 8'h88);
                        o_we_p = 1'b1;
                    end else if ((i_opcode == 8'h0A) || (i_opcode == 8'h4A) ||
                                 (i_opcode == 8'h2A) || (i_opcode == 8'h6A)) begin
                        o_we_a = 1'b1;
                        o_we_p = 1'b1;
                    end
                end
            end

            S_OP_LO: begin
                o_mem_read   = i_m2;
            end
            S_STACK_DUMMY: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
            end

            S_OP_HI: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
                o_pc_inc     = i_m2 && (i_opcode != 8'h4C);
                o_pc_load    = i_m2 && (i_opcode == 8'h4C);
                o_op_hi_load = i_m2;
            end

            S_EXECUTE_0: begin
                if (i_is_branch) begin
                    o_mem_read = i_m2;
                    o_pc_load = i_branch_taken;
                end else if (i_opcode == 8'h4C) begin
                    o_pc_load   = 1'b1;
                end else if (i_opcode == 8'h6C) begin
                    // JMP (abs) indirect loads PC in S_IND_LOAD after pointer reads.
                end else if ((i_opcode == 8'h48) || (i_opcode == 8'h08)) begin
                    // PHA / PHP - push A or P to stack
                    c_mem_write = i_m2;
                    o_we_sp     = i_m2;
                end else if ((i_opcode == 8'h68) || (i_opcode == 8'h28)) begin
                    // PLA / PLP - pull from stack into A or P
                    o_mem_read  = i_m2;
                    o_we_a      = i_m2 && (i_opcode == 8'h68);
                    o_we_p      = i_m2;
                    o_we_sp     = i_m2;
                end else if (i_is_store) begin
                    // abs,X/abs,Y read before the page fix and (zp,X) reads the
                    // zero-page base while adding X; both write later. Writing here
                    // made STA (zp,X) overwrite its own pointer's low byte.
                    if (i_abs_indexed || (i_addr_mode == AM_IZX))
                        o_mem_read = i_m2;
                    else
                        c_mem_write = i_m2;
                end else if ((i_opcode == 8'h18) || (i_opcode == 8'h38) || (i_opcode == 8'h58) ||
                             (i_opcode == 8'h78) || (i_opcode == 8'hB8) || (i_opcode == 8'hD8) ||
                             (i_opcode == 8'hF8)) begin
                    // CLC/SEC/CLI/SEI/CLV/CLD/SED - status-only writes
                    o_we_p = 1'b1;
                end else if ((i_opcode == 8'hAA) || (i_opcode == 8'hA8)) begin
                    // TAX / TAY - copy A into X or Y, update flags
                    o_we_x = (i_opcode == 8'hAA);
                    o_we_y = (i_opcode == 8'hA8);
                    o_we_p = 1'b1;
                end else if ((i_opcode == 8'h8A) || (i_opcode == 8'h98)) begin
                    // TXA / TYA - copy X or Y into A, update flags
                    o_we_a = 1'b1;
                    o_we_p = 1'b1;
                end else if (i_opcode == 8'hBA) begin
                    // TSX - copy SP into X, update flags
                    o_we_x = 1'b1;
                    o_we_p = 1'b1;
                end else if (i_opcode == 8'h9A) begin
                    // TXS - copy X into SP, no flags
                    o_we_sp = 1'b1;
                end else if ((i_opcode == 8'hE8) || (i_opcode == 8'hC8) ||
                             (i_opcode == 8'hCA) || (i_opcode == 8'h88)) begin
                    // INX / INY / DEX / DEY - inc/dec X or Y, update flags
                    o_we_x = (i_opcode == 8'hE8) || (i_opcode == 8'hCA);
                    o_we_y = (i_opcode == 8'hC8) || (i_opcode == 8'h88);
                    o_we_p = 1'b1;
                end else if ((i_opcode == 8'h0A) || (i_opcode == 8'h4A) ||
                             (i_opcode == 8'h2A) || (i_opcode == 8'h6A)) begin
                    // ASL A / LSR A / ROL A / ROR A - accumulator shift/rotate
                    o_we_a = 1'b1;
                    o_we_p = 1'b1;
                end else if ((i_addr_mode == AM_IMMEDIATE) && !i_is_branch) begin
                    // CMP/CPX/CPY (alu_op 4'h7) update flags only; all others
                    // write the destination register.
                    o_we_a = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_A);
                    o_we_x = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_X);
                    o_we_y = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_Y);
                    o_we_p = 1'b1;
                end else begin
                    o_mem_read = i_m2;
                    if (!i_is_rmw && !(i_abs_indexed && i_page_cross) &&
                        (i_addr_mode != AM_IZX)) begin
                        o_we_a = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_A);
                        o_we_x = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_X);
                        o_we_y = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_Y);
                        o_we_p = 1'b1;
                    end
                end
            end

            S_WRITEBACK: begin
                if (i_is_store) begin
                    c_mem_write = i_m2;
                end else if (i_is_rmw) begin
                    o_mem_read = i_m2;
                end else if (i_is_branch) begin
                    o_mem_read = i_m2;
                    o_pc_load = i_ir_valid;
                end else if ((i_dec_alu_op == 4'h7) || (i_opcode == 8'h24) || (i_opcode == 8'h2C)) begin
                    // CMP/CPX/CPY and BIT are flag-only operations.
                    o_we_p = 1'b1;
                end else begin
                    o_we_a = (i_reg_dest == REG_A);
                    o_we_x = (i_reg_dest == REG_X);
                    o_we_y = (i_reg_dest == REG_Y);
                    o_we_p = 1'b1;
                end
            end

            S_JSR_PUSH_HI,
            S_JSR_PUSH_LO,
            S_BRK_PUSH_HI,
            S_BRK_PUSH_LO,
            S_BRK_PUSH_P: begin
                c_mem_write = i_m2 && !r_reset_vector_active;
                o_mem_read  = i_m2 && r_reset_vector_active;
                o_we_sp     = i_m2;
                o_we_p      = (r_state == S_BRK_PUSH_P) ? i_m2 : 1'b0;
            end

            S_JSR_LOAD,
            S_RTS_LOAD,
            S_BRK_LOAD,
            S_RTI_LOAD,
            S_IND_LOAD: begin
                o_pc_load = 1'b1;
            end

            S_RTS_POP_LO,
            S_RTI_POP_LO: begin
                o_mem_read   = i_m2;
                o_we_sp      = i_m2;
                o_op_lo_load = i_m2;
            end

            S_RTS_POP_HI,
            S_RTI_POP_HI: begin
                o_mem_read   = i_m2;
                o_we_sp      = i_m2;
                o_op_hi_load = i_m2;
            end

            S_RTI_POP_P: begin
                o_mem_read = i_m2;
                o_we_sp    = i_m2;
                o_we_p     = i_m2;
            end

            S_BRK_VEC_LO: begin
                o_mem_read   = i_m2;
                o_op_lo_load = i_m2;
            end

            S_BRK_VEC_HI: begin
                o_mem_read   = i_m2;
                o_op_hi_load = i_m2;
                o_pc_load    = i_m2 && !r_reset_vector_active;
            end

            S_RMW_EXECUTE: begin
                c_mem_write = i_m2;
                o_we_p     = 1'b1;
            end

            S_RMW_WRITE: begin
                c_mem_write = i_m2;
            end

            S_IND_READ_LO: begin
                o_mem_read    = i_m2;
                o_ind_lo_load = i_m2;
            end

            S_IND_READ_HI: begin
                o_mem_read    = i_m2;
                o_ind_hi_load = i_m2;
                o_pc_load     = i_m2;
            end

            S_IZ_PTR_LO: begin
                o_mem_read    = i_m2;
                o_ind_lo_load = i_m2;
            end

            S_IZ_PTR_HI: begin
                o_mem_read    = i_m2;
                o_ind_hi_load = i_m2;
            end

            S_IZ_DATA: begin
                if (i_is_store && (i_addr_mode == AM_IZX))
                    c_mem_write = i_m2;
                else if (i_is_store)
                    o_mem_read = i_m2;
                else begin
                    o_mem_read  = i_m2;
                    if (!(i_izy_mode && i_page_cross) && !i_is_rmw) begin
                        o_we_a = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_A);
                        o_we_x = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_X);
                        o_we_y = (i_dec_alu_op != 4'h7) && (i_reg_dest == REG_Y);
                        o_we_p = 1'b1;
                    end
                end
            end

            default: begin
            end
        endcase

        if (w_ready_stall) begin
            o_pc_inc      = 1'b0;
            o_pc_load     = 1'b0;
            o_ir_load     = 1'b0;
            o_mem_read    = 1'b0;
            o_we_a        = 1'b0;
            o_we_x        = 1'b0;
            o_we_y        = 1'b0;
            o_we_sp       = 1'b0;
            o_we_p        = 1'b0;
            o_op_lo_load  = 1'b0;
            o_op_hi_load  = 1'b0;
            o_ind_lo_load = 1'b0;
            o_ind_hi_load = 1'b0;
            o_interrupt_accept = 1'b0;
        end
    end : OUTPUT_DECODE

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk, negedge i_rst_n) begin : STATE_REG
        if (!i_rst_n)
            r_state <= S_RESET;
        else
            r_state <= c_state_nxt;
    end : STATE_REG

    always_ff @(posedge i_clk, negedge i_rst_n) begin : RESET_VECTOR_MODE_REG
        if (!i_rst_n) begin
            // Enable reset-vector address override (FFFC/FFFD) at startup.
            r_reset_vector_active <= 1'b1;
        end else if (r_reset_vector_active && (r_state == S_BRK_LOAD)) begin
            r_reset_vector_active <= 1'b0;
        end
    end : RESET_VECTOR_MODE_REG

    always_ff @(posedge i_clk, negedge i_rst_n) begin : NMI_VECTOR_MODE_REG
        if (!i_rst_n)
            r_nmi_vector_active <= 1'b0;
        else if ((r_state == S_FETCH) && i_m2 && w_int_req)
            r_nmi_vector_active <= i_nmi_pending;
        else if ((r_state == S_BRK_LOAD) || ((r_state == S_BRK_VEC_HI) && (c_state_nxt == S_FETCH)))
            r_nmi_vector_active <= 1'b0;
    end : NMI_VECTOR_MODE_REG

    always_ff @(posedge i_clk, negedge i_rst_n) begin : NMI_HIJACK_REG
        if (!i_rst_n)
            r_nmi_hijack <= 1'b0;
        else if (w_nmi_hijack_take)
            r_nmi_hijack <= 1'b1;
        else if ((r_state == S_FETCH) || (r_state == S_BRK_LOAD))
            r_nmi_hijack <= 1'b0;
    end : NMI_HIJACK_REG

    always_ff @(posedge i_clk, negedge i_rst_n) begin : BRANCH_POLL_REG
        if (!i_rst_n) begin
            r_branch_delay <= 1'b0;
            r_int_req_prev <= 1'b0;
        end else begin
            if (!w_ready_stall && !r_branch_delay)
                r_int_req_prev <= i_nmi_pending || i_irq_pending;
            if (!w_ready_stall && (r_state == S_EXECUTE_0) && i_is_branch && !i_branch_page_cross &&
                (c_state_nxt == S_FETCH))
                r_branch_delay <= 1'b1;
            else if ((r_state == S_FETCH) && i_m2 && !w_ready_stall)
                r_branch_delay <= 1'b0;
        end
    end : BRANCH_POLL_REG

    always_ff @(posedge i_clk, negedge i_rst_n) begin : NO_POLL_REG
        if (!i_rst_n)
            r_no_poll <= 1'b0;
        else if (!w_ready_stall && (((r_state == S_BRK_VEC_HI) && (c_state_nxt == S_FETCH)) ||
                                    (r_state == S_BRK_LOAD)))
            r_no_poll <= 1'b1;
        else if ((r_state == S_FETCH) && i_m2 && !w_ready_stall)
            r_no_poll <= 1'b0;
    end : NO_POLL_REG
endmodule : mos_6502_control_unit
`default_nettype wire
