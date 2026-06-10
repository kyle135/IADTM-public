//------------------------------------------------------------------------------
// Module: mos_6502_control_unit
// Description: Microcycle/control FSM stub.
//------------------------------------------------------------------------------
`default_nettype wire
module mos_6502_control_unit (
    input  wire       i_clk,
    input  wire       i_rst_n,
    input  wire       i_m2,
    input  wire       i_ir_valid,
    input  wire       i_irq_pending,
    input  wire       i_nmi_pending,
    input  wire       i_is_branch,
    input  wire       i_is_jump,
    input  wire       i_is_store,
    input  wire [3:0] i_dec_alu_op,
    input  wire [2:0] i_addr_mode,
    output reg        o_pc_inc,
    output reg        o_pc_load,
    output reg        o_ir_load,
    output reg        o_mem_read,
    output reg        o_mem_write,
    output reg        o_we_a,
    output reg        o_we_x,
    output reg        o_we_y,
    output reg        o_we_sp,
    output reg        o_we_p,
    output reg        o_op_lo_load,
    output reg        o_op_hi_load,
    output reg  [3:0] o_alu_op,
    output reg  [2:0] o_addr_mode
);

    localparam logic [2:0] AM_IMPLIED   = 3'd0;
    localparam logic [2:0] AM_ZP        = 3'd1;
    localparam logic [2:0] AM_IMMEDIATE = 3'd6;
    localparam logic [2:0] AM_ABSOLUTE  = 3'd7;

    typedef enum logic [2:0] {
        S_RESET     = 3'd0,
        S_FETCH     = 3'd1,
        S_DECODE    = 3'd2,
        S_OP_LO     = 3'd3,
        S_OP_HI     = 3'd4,
        S_EXECUTE_0 = 3'd5,
        S_WRITEBACK = 3'd6
    } state_t;

    state_t r_state;
    state_t w_state_nxt;

    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n)
            r_state <= S_RESET;
        else
            r_state <= w_state_nxt;

    always @* begin
        w_state_nxt = r_state;

        case (r_state)
            S_RESET: begin
                w_state_nxt = S_FETCH;
            end

            S_FETCH: begin
                if (i_m2)
                    w_state_nxt = S_DECODE;
            end

            S_DECODE: begin
                case (i_addr_mode)
                    AM_IMPLIED: begin
                        w_state_nxt = S_EXECUTE_0;
                    end

                    AM_IMMEDIATE,
                    AM_ZP,
                    3'd2,
                    3'd3,
                    3'd5: begin
                        w_state_nxt = S_OP_LO;
                    end

                    AM_ABSOLUTE: begin
                        w_state_nxt = S_OP_LO;
                    end

                    default: begin
                        w_state_nxt = S_EXECUTE_0;
                    end
                endcase
            end

            S_OP_LO: begin
                if (i_addr_mode == AM_ABSOLUTE)
                    w_state_nxt = S_OP_HI;
                else
                    w_state_nxt = S_EXECUTE_0;
            end

            S_OP_HI: begin
                w_state_nxt = S_EXECUTE_0;
            end

            S_EXECUTE_0: begin
                if (i_is_store || (i_addr_mode == AM_IMMEDIATE))
                    w_state_nxt = S_FETCH;
                else
                    w_state_nxt = S_WRITEBACK;
            end

            S_WRITEBACK: begin
                w_state_nxt = S_FETCH;
            end

            default: begin
                w_state_nxt = S_FETCH;
            end
        endcase
    end

    always @* begin
        o_pc_inc    = 1'b0;
        o_pc_load   = 1'b0;
        o_ir_load   = 1'b0;
        o_mem_read  = 1'b0;
        o_mem_write = 1'b0;
        o_we_a      = 1'b0;
        o_we_x      = 1'b0;
        o_we_y      = 1'b0;
        o_we_sp     = 1'b0;
        o_we_p      = 1'b0;
        o_op_lo_load = 1'b0;
        o_op_hi_load = 1'b0;
        o_alu_op    = i_dec_alu_op;
        o_addr_mode = i_addr_mode;

        case (r_state)
            S_FETCH: begin
                o_addr_mode = AM_IMPLIED;
                o_mem_read  = i_m2;
                o_ir_load   = i_m2;
                o_pc_inc    = i_m2;
            end

            S_OP_LO: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
                o_pc_inc     = i_m2;
                o_op_lo_load = i_m2;
            end

            S_OP_HI: begin
                o_addr_mode  = AM_IMPLIED;
                o_mem_read   = i_m2;
                o_pc_inc     = i_m2;
                o_op_hi_load = i_m2;
            end

            S_EXECUTE_0: begin
                if (i_is_store) begin
                    o_mem_write = i_m2;
                end else if (i_addr_mode == AM_IMMEDIATE) begin
                    o_we_a = (i_dec_alu_op == 4'h6);
                    o_we_p = 1'b1;
                end else begin
                    o_mem_read = i_m2;
                end
            end

            S_WRITEBACK: begin
                o_pc_load   = i_is_branch || i_is_jump;
            end

            default: begin
            end
        endcase

        // Interrupt path is reserved for future sequencing.
        if (i_irq_pending || i_nmi_pending) begin
            o_pc_inc  = 1'b0;
            o_ir_load = 1'b0;
        end
    end

endmodule : mos_6502_control_unit
`default_nettype wire
