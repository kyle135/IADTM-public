// Author: Kyle D. Gilsdorf
`default_nettype none
module huc_6280_core (
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_rdy,
    input  wire  [7:0] i_data,
    input  wire        i_irq1_n,
    input  wire        i_irq2_n,
    input  wire        i_nmi_n,
    input  wire        i_tiq_n,
    input  wire  [7:0] i_mpr_rdata,
    output logic [15:0] o_addr,
    output logic [7:0] o_data,
    output logic       o_write,
    output logic       o_sync,
    output logic       o_hsm,
    output logic       o_mpr_write,
    output logic [7:0] o_mpr_mask,
    output logic [7:0]  o_mpr_wdata,
    output logic        o_tiq_ack,
    output logic        o_st                // The write is an ST0/ST1/ST2 (to the VDC)
);
    typedef enum logic [5:0] {
        S_RESET_LO,
        S_RESET_HI,
        S_RESET_LOAD,
        S_FETCH,
        S_DECODE,
        S_OPERAND_LO,
        S_OPERAND_HI,
        S_POINTER_LO,
        S_POINTER_HI,
        S_MEMORY_READ,
        S_EXECUTE,
        S_RMW_WRITE,
        S_JUMP_PTR_LO,
        S_JUMP_PTR_HI,
        S_STACK_PUSH,
        S_STACK_PULL,
        S_JSR_PUSH_HI,
        S_JSR_PUSH_LO,
        S_RTS_PULL_LO,
        S_RTS_PULL_HI,
        S_BRK_PUSH_HI,
        S_BRK_PUSH_LO,
        S_BRK_PUSH_P,
        S_VECTOR_LO,
        S_VECTOR_HI,
        S_VECTOR_LOAD,
        S_RTI_PULL_P,
        S_RTI_PULL_LO,
        S_RTI_PULL_HI,
        S_RTI_LOAD,
        S_BIT_BRANCH_REL,
        S_T_READ,
        S_T_WRITE,
        S_TST_ADDR_LO,
        S_TST_ADDR_HI,
        S_BMT_SRC_LO,
        S_BMT_SRC_HI,
        S_BMT_DST_LO,
        S_BMT_DST_HI,
        S_BMT_LEN_LO,
        S_BMT_LEN_HI,
        S_BMT_READ,
        S_BMT_WRITE,
        S_INT_PUSH_HI,
        S_INT_PUSH_LO,
        S_INT_PUSH_P
    } state_t;

    state_t r_state;
    logic [7:0] r_operand_lo;
    logic [7:0] r_operand_hi;
    logic [7:0] r_pointer_lo;
    logic [7:0] r_pointer_hi;
    logic [7:0] r_memory_data;
    logic [7:0] r_rmw_result;
    logic [7:0] r_t_data;
    logic       r_hsm;
    logic [15:0] r_bmt_src;
    logic [15:0] r_bmt_dst;
    logic [15:0] r_bmt_length;
    logic [7:0]  r_bmt_data;
    logic        r_bmt_alternate;
    logic [7:0]  r_bmt_opcode;
    logic [15:0] r_vector_addr;
    logic [2:0]  r_irq_disable;
    logic        r_nmi_previous;
    logic        r_nmi_pending;
    logic        r_tiq_pending;
    logic        r_resume_bmt;
    logic [7:0] w_opcode;
    logic       w_ir_valid;
    logic       w_ir_load;
    logic       w_we_a;
    logic       w_we_x;
    logic       w_we_y;
    logic       w_we_s;
    logic       w_we_p;
    logic       w_pc_load;
    logic       w_pc_inc;
    logic [7:0] w_a_next;
    logic [7:0] w_x_next;
    logic [7:0] w_y_next;
    logic [7:0] w_s_next;
    logic [7:0] w_p_next;
    logic [15:0] w_pc_next;
    logic [7:0] w_a;
    logic [7:0] w_x;
    logic [7:0] w_y;
    logic [7:0] w_s;
    logic [7:0] w_p;
    logic [15:0] w_pc;
    logic [15:0] w_effective_addr;
    logic [7:0]  w_operand;
    logic [7:0]  w_rmw_result;
    logic [7:0]  w_t_result;
    logic [8:0]  w_t_adc;
    logic [7:0]  w_binary_sum;
    logic [7:0]  w_binary_diff;
    logic [7:0]  w_t_binary_sum;
    logic        w_interrupt_pending;
    logic [15:0] w_interrupt_vector;
    logic [2:0]  w_store_data;
    logic        w_internal_irq_write;
    logic [15:0] w_jsr_return_addr;
    logic [15:0] w_brk_return_addr;

    assign o_tiq_ack = w_internal_irq_write && (w_effective_addr == 16'h1403);

    localparam logic [3:0] AM_NONE = 4'd0;
    localparam logic [3:0] AM_IMM  = 4'd1;
    // The HuC6280's zero page and stack are logical $2000-$20FF and $2100-$21FF (MPR1's
    // bank, the work RAM), not $0000 and $0100 as on a 6502: page 0 is the I/O page.
    localparam logic [7:0] ZP_PAGE    = 8'h20;
    localparam logic [7:0] STACK_PAGE = 8'h21;
    localparam logic [3:0] AM_ZP   = 4'd2;
    localparam logic [3:0] AM_ZPX  = 4'd3;
    localparam logic [3:0] AM_ZPY  = 4'd4;
    localparam logic [3:0] AM_ABS  = 4'd5;
    localparam logic [3:0] AM_ABSX = 4'd6;
    localparam logic [3:0] AM_ABSY = 4'd7;
    localparam logic [3:0] AM_IZX  = 4'd8;
    localparam logic [3:0] AM_IZY  = 4'd9;
    localparam logic [3:0] AM_IZP  = 4'd10;   // (zp): the 65C02 zero-page indirect

    function automatic [3:0] address_mode(input [7:0] opcode);
        case (opcode)
            8'h03,8'h09,8'h13,8'h23,8'h29,8'h43,8'h49,8'h53,8'h69,8'h89,
            8'hA0,8'hA2,8'hA9,
            8'hC0,8'hC9,8'hE0,8'hE9:
                address_mode = AM_IMM;
            8'h04,8'h05,8'h06,8'h07,8'h14,8'h17,8'h24,8'h25,8'h26,8'h27,
            8'h37,8'h45,8'h46,8'h47,8'h57,8'h64,8'h65,8'h66,8'h67,8'h77,
            8'h84,8'h85,8'h86,8'h87,8'h97,8'hA7,8'hB7,8'hC7,8'hD7,8'hE7,8'hF7,
            8'hA4,8'hA5,8'hA6,8'hC4,8'hC5,8'hC6,8'hE4,8'hE5,8'hE6:
                address_mode = AM_ZP;
            8'h15,8'h16,8'h34,8'h35,8'h36,8'h55,8'h56,8'h74,8'h75,8'h76,8'h94,8'h95,
            8'hB4,8'hB5,8'hD5,8'hD6,8'hF5,8'hF6:
                address_mode = AM_ZPX;
            8'h96,8'hB6: address_mode = AM_ZPY;
            8'h0C,8'h0D,8'h0E,8'h1C,8'h20,8'h2C,8'h2D,8'h2E,8'h4C,8'h4D,8'h4E,
            8'h6C,8'h6D,8'h6E,8'h7C,8'h8C,8'h8D,8'h8E,8'h9C,8'hAC,8'hAD,8'hAE,
            8'hCC,8'hCD,8'hCE,8'hEC,
            8'hED,8'hEE: address_mode = AM_ABS;
            8'h1D,8'h1E,8'h3C,8'h3D,8'h3E,8'h5D,8'h5E,8'h7D,8'h7E,8'h9D,8'h9E,8'hBC,8'hBD,
            8'hDD,8'hDE,8'hFD,8'hFE: address_mode = AM_ABSX;
            8'h19,8'h39,8'h59,8'h79,8'h99,8'hB9,8'hBE,8'hD9,8'hF9:
                address_mode = AM_ABSY;
            8'h01,8'h21,8'h41,8'h61,8'h81,8'hA1,8'hC1,8'hE1:
                address_mode = AM_IZX;
            8'h11,8'h31,8'h51,8'h71,8'h91,8'hB1,8'hD1,8'hF1:
                address_mode = AM_IZY;
            8'h12,8'h32,8'h52,8'h72,8'h92,8'hB2,8'hD2,8'hF2:
                address_mode = AM_IZP;
            default: begin
                if (opcode[3:0] == 4'hF)
                    address_mode = AM_ZP;
                else
                    address_mode = AM_NONE;
            end
        endcase
    endfunction

    function automatic is_store(input [7:0] opcode);
        case (opcode)
            8'h64,8'h74,8'h81,8'h84,8'h85,8'h86,8'h8C,8'h8D,8'h8E,8'h91,8'h92,
            8'h94,8'h95,8'h96,8'h99,8'h9C,8'h9D,8'h9E: is_store = 1'b1;
            default: is_store = 1'b0;
        endcase
    endfunction

    function automatic is_rmw(input [7:0] opcode);
        case (opcode)
            8'h04,8'h0C,8'h14,8'h1C,
            8'h06,8'h07,8'h0E,8'h16,8'h17,8'h1E,8'h26,8'h27,8'h2E,8'h36,8'h37,8'h3E,
            8'h47,8'h57,8'h67,8'h77,8'h87,8'h97,8'hA7,8'hB7,8'hC7,8'hD7,8'hE7,8'hF7,
            8'h46,8'h4E,8'h56,8'h5E,8'h66,8'h6E,8'h76,8'h7E,
            8'hC6,8'hCE,8'hD6,8'hDE,8'hE6,8'hEE,8'hF6,8'hFE:
                is_rmw = 1'b1;
            default: is_rmw = 1'b0;
        endcase
    endfunction

    function automatic is_bit_branch(input [7:0] opcode);
        is_bit_branch = opcode[3:0] == 4'hF;
    endfunction

    function automatic is_t_alu(input [7:0] opcode);
        case (opcode)
            8'h01,8'h05,8'h09,8'h0D,8'h11,8'h15,8'h19,8'h1D,
            8'h21,8'h25,8'h29,8'h2D,8'h31,8'h35,8'h39,8'h3D,
            8'h41,8'h45,8'h49,8'h4D,8'h51,8'h55,8'h59,8'h5D,
            8'h61,8'h65,8'h69,8'h6D,8'h71,8'h75,8'h79,8'h7D,
            8'h12,8'h32,8'h52,8'h72:
                is_t_alu = 1'b1;
            default: is_t_alu = 1'b0;
        endcase
    endfunction

    function automatic is_tst(input [7:0] opcode);
        is_tst = (opcode == 8'h83) || (opcode == 8'hA3) ||
                 (opcode == 8'h93) || (opcode == 8'hB3);
    endfunction

    function automatic is_block_transfer(input [7:0] opcode);
        is_block_transfer = (opcode == 8'h73) || (opcode == 8'hC3) ||
                            (opcode == 8'hD3) || (opcode == 8'hE3) ||
                            (opcode == 8'hF3);
    endfunction

    function automatic is_izx(input [7:0] opcode);
        is_izx = address_mode(opcode) == AM_IZX;
    endfunction

    function automatic is_izy(input [7:0] opcode);
        is_izy = address_mode(opcode) == AM_IZY;
    endfunction

    function automatic is_branch(input [7:0] opcode);
        is_branch = (opcode == 8'h10) || (opcode == 8'h30) ||
                    (opcode == 8'h50) || (opcode == 8'h70) ||
                    (opcode == 8'h90) || (opcode == 8'hB0) ||
                    (opcode == 8'hD0) || (opcode == 8'hF0);
    endfunction

    function automatic branch_taken(input [7:0] opcode, input [7:0] status);
        case (opcode)
            8'h10: branch_taken = ~status[7];
            8'h30: branch_taken =  status[7];
            8'h50: branch_taken = ~status[6];
            8'h70: branch_taken =  status[6];
            8'h90: branch_taken = ~status[0];
            8'hB0: branch_taken =  status[0];
            8'hD0: branch_taken = ~status[1];
            8'hF0: branch_taken =  status[1];
            default: branch_taken = 1'b0;
        endcase
    endfunction

    function automatic [7:0] status_nz(input [7:0] status, input [7:0] value);
        status_nz = {value[7], status[6:2], (value == 8'h00), status[0]};
    endfunction

    function automatic [8:0] adc_value(input [7:0] lhs, input [7:0] rhs,
                                       input carry_in, input decimal_mode);
        integer low_digit;
        integer high_digit;
        integer binary_sum;
        begin
            binary_sum = {24'd0, lhs} + {24'd0, rhs} +
                         (carry_in ? 32'd1 : 32'd0);
            if (decimal_mode) begin
                low_digit = {28'd0, lhs[3:0]} + {28'd0, rhs[3:0]} +
                            (carry_in ? 32'd1 : 32'd0);
                high_digit = {28'd0, lhs[7:4]} + {28'd0, rhs[7:4]};
                if (low_digit > 9) begin
                    low_digit = low_digit + 6;
                    high_digit = high_digit + 1;
                end
                if (high_digit > 9)
                    high_digit = high_digit + 6;
                adc_value = {high_digit > 15, high_digit[3:0], low_digit[3:0]};
            end
            else begin
                adc_value = binary_sum[8:0];
            end
        end
    endfunction

    function automatic [8:0] sbc_value(input [7:0] lhs, input [7:0] rhs,
                                       input carry_in, input decimal_mode);
        integer low_digit;
        integer high_digit;
        integer binary_diff;
        begin
            binary_diff = $signed({24'd0, lhs}) - $signed({24'd0, rhs}) -
                          (carry_in ? 32'sd0 : 32'sd1);
            if (decimal_mode) begin
                low_digit = $signed({28'd0, lhs[3:0]}) -
                            $signed({28'd0, rhs[3:0]}) -
                            (carry_in ? 32'sd0 : 32'sd1);
                high_digit = $signed({28'd0, lhs[7:4]}) -
                             $signed({28'd0, rhs[7:4]});
                if (low_digit < 0) begin
                    low_digit = low_digit - 6;
                    high_digit = high_digit - 1;
                end
                if (high_digit < 0)
                    high_digit = high_digit - 6;
                sbc_value = {binary_diff >= 0, high_digit[3:0], low_digit[3:0]};
            end
            else begin
                sbc_value = {binary_diff >= 0, binary_diff[7:0]};
            end
        end
    endfunction

    always_comb begin : BUS_OUTPUTS
        o_addr    = w_pc;
        o_data    = w_a;
        o_write   = 1'b0;
        o_st      = 1'b0;
        o_sync    = 1'b0;
        o_hsm     = r_hsm;
        o_mpr_write = 1'b0;
        o_mpr_mask = r_operand_lo;
        o_mpr_wdata = w_a;
        w_ir_load = 1'b0;
        w_we_a    = 1'b0;
        w_we_x    = 1'b0;
        w_we_y    = 1'b0;
        w_we_s    = 1'b0;
        w_we_p    = 1'b0;
        w_pc_load = 1'b0;
        w_pc_inc  = 1'b0;
        w_a_next  = i_data;
        w_x_next  = w_x;
        w_y_next  = w_y;
        w_s_next  = w_s;
        w_p_next  = w_p;
        w_pc_next = {r_operand_hi, r_operand_lo};
        w_operand = (address_mode(w_opcode) == AM_IMM || is_tst(w_opcode))
              ? r_operand_lo : r_memory_data;
        w_effective_addr = {r_operand_hi, r_operand_lo};

        case (address_mode(w_opcode))
            AM_ZP:   w_effective_addr = {ZP_PAGE, r_operand_lo};
            AM_ZPX:  w_effective_addr = {ZP_PAGE, r_operand_lo + w_x};
            AM_ZPY:  w_effective_addr = {ZP_PAGE, r_operand_lo + w_y};
            AM_ABSX: w_effective_addr = {r_operand_hi, r_operand_lo} + {8'h00, w_x};
            AM_ABSY: w_effective_addr = {r_operand_hi, r_operand_lo} + {8'h00, w_y};
            AM_IZX:  w_effective_addr = {r_pointer_hi, r_pointer_lo};
            AM_IZY:  w_effective_addr = {r_pointer_hi, r_pointer_lo} + {8'h00, w_y};
            AM_IZP:  w_effective_addr = {r_pointer_hi, r_pointer_lo};
            default: begin end
        endcase
        if (is_tst(w_opcode)) begin
            if (w_opcode == 8'h83 || w_opcode == 8'hA3)
                w_effective_addr = {ZP_PAGE, r_operand_hi + ((w_opcode == 8'hA3) ? w_x : 8'd0)};
            else
                w_effective_addr = {r_pointer_lo, r_operand_hi} +
                                   ((w_opcode == 8'hB3) ? {8'h00, w_x} : 16'd0);
        end
        case (w_opcode)
            8'h06,8'h0E,8'h16,8'h1E: w_rmw_result = r_memory_data << 1;
            8'h26,8'h2E,8'h36,8'h3E: w_rmw_result = {r_memory_data[6:0], w_p[0]};
            8'h46,8'h4E,8'h56,8'h5E: w_rmw_result = r_memory_data >> 1;
            8'h66,8'h6E,8'h76,8'h7E: w_rmw_result = {w_p[0], r_memory_data[7:1]};
            8'hE6,8'hEE,8'hF6,8'hFE: w_rmw_result = r_memory_data + 8'd1;
            8'hC6,8'hCE,8'hD6,8'hDE: w_rmw_result = r_memory_data - 8'd1;
            8'h04,8'h0C: w_rmw_result = r_memory_data | w_a;
            8'h14,8'h1C: w_rmw_result = r_memory_data & ~w_a;
            default: begin
                if (w_opcode[3:0] == 4'h7)
                    w_rmw_result = w_opcode[7]
                                 ? (r_memory_data | (8'b1 << w_opcode[6:4]))
                                 : (r_memory_data & ~(8'b1 << w_opcode[6:4]));
                else
                    w_rmw_result = r_memory_data;
            end
        endcase
        w_t_adc = adc_value(r_t_data, w_operand, w_p[0], w_p[3]);
        w_binary_sum = w_a + w_operand + {7'd0, w_p[0]};
        w_binary_diff = w_a - w_operand - (w_p[0] ? 8'd0 : 8'd1);
        w_t_binary_sum = r_t_data + w_operand + {7'd0, w_p[0]};
        case (w_opcode)
            8'h84,8'h8C,8'h94: w_store_data = w_y[2:0];
            8'h86,8'h8E,8'h96: w_store_data = w_x[2:0];
            8'h64,8'h74,8'h9C,8'h9E: w_store_data = 3'b000;
            default: w_store_data = w_a[2:0];
        endcase
        w_jsr_return_addr = w_pc - 16'd1;
        w_brk_return_addr = w_pc + 16'd1;
        w_internal_irq_write = (r_state == S_EXECUTE) && is_store(w_opcode) &&
                               ((w_effective_addr == 16'h1402) ||
                                (w_effective_addr == 16'h1403));
        w_interrupt_pending = r_nmi_pending ||
                              (!w_p[2] && ((r_tiq_pending && !r_irq_disable[2]) ||
                                           (!i_irq1_n && !r_irq_disable[1]) ||
                                           (!i_irq2_n && !r_irq_disable[0])));
        if (r_nmi_pending)
            w_interrupt_vector = 16'hFFFC;
        else if (r_tiq_pending && !r_irq_disable[2])
            w_interrupt_vector = 16'hFFFA;
        else if (!i_irq1_n && !r_irq_disable[1])
            w_interrupt_vector = 16'hFFF8;
        else
            w_interrupt_vector = 16'hFFF6;
        case (w_opcode[7:5])
            3'b000: w_t_result = r_t_data | w_operand;
            3'b001: w_t_result = r_t_data & w_operand;
            3'b010: w_t_result = r_t_data ^ w_operand;
            default: w_t_result = w_t_adc[7:0];
        endcase

        case (r_state)
            S_RESET_LO:   o_addr = 16'hFFFE;
            S_RESET_HI:   o_addr = 16'hFFFF;
            S_RESET_LOAD: w_pc_load = i_rdy;
            S_FETCH: begin
                if (!w_interrupt_pending || !i_rdy) begin
                    o_addr    = w_pc;
                    o_sync    = 1'b1;
                    w_ir_load = i_rdy;
                    w_pc_inc  = i_rdy;
                end
            end
            S_DECODE: begin
                if (w_p[5] && !is_t_alu(w_opcode)) begin
                    w_p_next = w_p;
                    w_p_next[5] = 1'b0;
                    w_we_p = i_rdy;
                end
            end
            S_OPERAND_LO, S_OPERAND_HI, S_BIT_BRANCH_REL,
            S_TST_ADDR_LO, S_TST_ADDR_HI,
            S_BMT_SRC_LO, S_BMT_SRC_HI, S_BMT_DST_LO, S_BMT_DST_HI,
            S_BMT_LEN_LO, S_BMT_LEN_HI: begin
                o_addr   = w_pc;
                w_pc_inc = i_rdy;
            end
            S_POINTER_LO: begin
                o_addr = {ZP_PAGE, is_izx(w_opcode) ? (r_operand_lo + w_x) : r_operand_lo};
            end
            S_POINTER_HI: begin
                o_addr = {ZP_PAGE, is_izx(w_opcode) ? (r_operand_lo + w_x + 8'd1)
                                                   : (r_operand_lo + 8'd1)};
            end
            S_MEMORY_READ: o_addr = w_effective_addr;
            S_T_READ: o_addr = {ZP_PAGE, w_x};
            S_BMT_READ: begin
                o_addr = r_bmt_src + ((r_bmt_opcode == 8'hF3 && r_bmt_alternate) ? 16'd1 : 16'd0);
            end
            S_BMT_WRITE: begin
                o_addr = r_bmt_dst + ((r_bmt_opcode == 8'hE3 && r_bmt_alternate) ? 16'd1 : 16'd0);
                o_data = r_bmt_data;
                o_write = i_rdy;
            end
            S_T_WRITE: begin
                o_addr  = {ZP_PAGE, w_x};
                o_data  = w_t_result;
                o_write = i_rdy;
                w_p_next = status_nz(w_p, w_t_result);
                w_p_next[5] = 1'b0;
                if (w_opcode[7:5] == 3'b011) begin
                    w_p_next[0] = w_t_adc[8];
                    w_p_next[6] = (~(r_t_data[7] ^ w_operand[7])) &
                                  (r_t_data[7] ^ w_t_binary_sum[7]);
                end
                w_we_p = i_rdy;
            end
            S_RMW_WRITE: begin
                o_addr  = w_effective_addr;
                o_data  = r_rmw_result;
                o_write = i_rdy;
            end
            S_JUMP_PTR_LO: begin
                o_addr = {r_operand_hi, r_operand_lo} +
                         ((w_opcode == 8'h7C) ? {8'h00, w_x} : 16'd0);
            end
            S_JUMP_PTR_HI: begin
                o_addr = {r_operand_hi, r_operand_lo} +
                         ((w_opcode == 8'h7C) ? {8'h00, w_x} : 16'd0) + 16'd1;
            end
            S_STACK_PUSH: begin
                o_addr  = {STACK_PAGE, w_s};
                case (w_opcode)
                    8'h08: o_data = w_p | 8'h30;
                    8'hDA: o_data = w_x;
                    8'h5A: o_data = w_y;
                    default: o_data = w_a;
                endcase
                o_write = i_rdy;
                w_s_next = w_s - 8'd1;
                w_we_s = i_rdy;
            end
            S_STACK_PULL: begin
                o_addr   = {STACK_PAGE, w_s + 8'd1};
                w_s_next = w_s + 8'd1;
                w_we_s   = i_rdy;
                if (w_opcode == 8'h68) begin
                    w_a_next = i_data;
                    w_we_a = i_rdy;
                    w_p_next = status_nz(w_p, i_data);
                    w_we_p = i_rdy;
                end
                else if (w_opcode == 8'hFA) begin
                    w_x_next = i_data;
                    w_we_x = i_rdy;
                    w_p_next = status_nz(w_p, i_data);
                    w_we_p = i_rdy;
                end
                else if (w_opcode == 8'h7A) begin
                    w_y_next = i_data;
                    w_we_y = i_rdy;
                    w_p_next = status_nz(w_p, i_data);
                    w_we_p = i_rdy;
                end
                else begin
                    w_p_next = i_data;
                    w_we_p = i_rdy;
                end
            end
            S_JSR_PUSH_HI, S_JSR_PUSH_LO: begin
                o_addr = {STACK_PAGE, w_s};
                o_data = (r_state == S_JSR_PUSH_HI) ? w_jsr_return_addr[15:8]
                                                    : w_jsr_return_addr[7:0];
                o_write = i_rdy;
                w_s_next = w_s - 8'd1;
                w_we_s = i_rdy;
            end
            S_RTS_PULL_LO, S_RTS_PULL_HI,
            S_RTI_PULL_P, S_RTI_PULL_LO, S_RTI_PULL_HI: begin
                o_addr   = {STACK_PAGE, w_s + 8'd1};
                w_s_next = w_s + 8'd1;
                w_we_s   = i_rdy;
                if (r_state == S_RTI_PULL_P) begin
                    w_p_next = i_data;
                    w_we_p = i_rdy;
                end
            end
            S_BRK_PUSH_HI, S_BRK_PUSH_LO, S_BRK_PUSH_P: begin
                o_addr = {STACK_PAGE, w_s};
                case (r_state)
                    S_BRK_PUSH_HI: o_data = w_brk_return_addr[15:8];
                    S_BRK_PUSH_LO: o_data = w_brk_return_addr[7:0];
                    default:       o_data =  w_p | 8'h30;
                endcase
                o_write = i_rdy;
                w_s_next = w_s - 8'd1;
                w_we_s = i_rdy;
                if (r_state == S_BRK_PUSH_P) begin
                    w_p_next = w_p;
                    w_p_next[2] = 1'b1;
                    w_we_p = i_rdy;
                end
            end
            S_INT_PUSH_HI, S_INT_PUSH_LO, S_INT_PUSH_P: begin
                o_addr = {STACK_PAGE, w_s};
                case (r_state)
                    S_INT_PUSH_HI: o_data = w_pc[15:8];
                    S_INT_PUSH_LO: o_data = w_pc[7:0];
                    default:       o_data = w_p & 8'hEF;
                endcase
                o_write = i_rdy;
                w_s_next = w_s - 8'd1;
                w_we_s = i_rdy;
                if (r_state == S_INT_PUSH_P) begin
                    w_p_next = w_p;
                    w_p_next[5] = 1'b0;
                    w_p_next[3] = 1'b0;
                    w_p_next[2] = 1'b1;
                    w_we_p = i_rdy;
                end
            end
            S_VECTOR_LO: o_addr = r_vector_addr;
            S_VECTOR_HI: o_addr = r_vector_addr + 16'd1;
            S_VECTOR_LOAD: begin
                w_pc_next = {r_pointer_hi, r_pointer_lo};
                w_pc_load = i_rdy;
            end
            S_RTI_LOAD: begin
                w_pc_next = {r_pointer_hi, r_pointer_lo};
                w_pc_load = i_rdy;
            end
            S_EXECUTE: begin
                case (w_opcode)
                    8'h43: begin
                        w_a_next = i_mpr_rdata;
                        w_we_a = i_rdy;
                    end
                    8'h53: o_mpr_write = i_rdy;
                    8'hA9,8'hA5,8'hB5,8'hAD,8'hBD,8'hB9,8'hA1,8'hB1,8'hB2: begin
                        w_a_next = w_operand;
                        w_we_a   = i_rdy;
                        w_p_next = status_nz(w_p, w_operand);
                        w_we_p   = i_rdy;
                    end
                    8'hA2,8'hA6,8'hB6,8'hAE,8'hBE: begin
                        w_x_next = w_operand;
                        w_we_x   = i_rdy;
                        w_p_next = status_nz(w_p, w_operand);
                        w_we_p   = i_rdy;
                    end
                    8'hA0,8'hA4,8'hB4,8'hAC,8'hBC: begin
                        w_y_next = w_operand;
                        w_we_y   = i_rdy;
                        w_p_next = status_nz(w_p, w_operand);
                        w_we_p   = i_rdy;
                    end
                    8'h09,8'h05,8'h15,8'h0D,8'h1D,8'h19,8'h01,8'h11,
                    8'h29,8'h25,8'h35,8'h2D,8'h3D,8'h39,8'h21,8'h31,
                    8'h49,8'h45,8'h55,8'h4D,8'h5D,8'h59,8'h41,8'h51,
                    8'h12,8'h32,8'h52: begin
                        if (!w_p[5]) begin
                            if (w_opcode[7:5] == 3'b000) w_a_next = w_a | w_operand;
                            else if (w_opcode[7:5] == 3'b001) w_a_next = w_a & w_operand;
                            else w_a_next = w_a ^ w_operand;
                            w_we_a   = i_rdy;
                            w_p_next = status_nz(w_p, w_a_next);
                            w_we_p   = i_rdy;
                        end
                    end
                    8'h69,8'h65,8'h75,8'h6D,8'h7D,8'h79,8'h61,8'h71,8'h72: begin
                        if (!w_p[5]) begin
                            {w_p_next[0], w_a_next} = adc_value(w_a, w_operand, w_p[0], w_p[3]);
                            w_p_next[6] = (~(w_a[7] ^ w_operand[7])) &
                                          (w_a[7] ^ w_binary_sum[7]);
                            w_p_next = status_nz(w_p_next, w_a_next);
                            w_we_a = i_rdy;
                            w_we_p = i_rdy;
                        end
                    end
                    8'hE9,8'hE5,8'hF5,8'hED,8'hFD,8'hF9,8'hE1,8'hF1,8'hF2: begin
                        {w_p_next[0], w_a_next} = sbc_value(w_a, w_operand, w_p[0], w_p[3]);
                        w_p_next[6] = (w_a[7] ^ w_operand[7]) &
                                      (w_a[7] ^ w_binary_diff[7]);
                        w_p_next = status_nz(w_p_next, w_a_next);
                        w_we_a = i_rdy;
                        w_we_p = i_rdy;
                    end
                    8'hC9,8'hC5,8'hD5,8'hCD,8'hDD,8'hD9,8'hC1,8'hD1,8'hD2,
                    8'hE0,8'hE4,8'hEC,8'hC0,8'hC4,8'hCC: begin
                        if (w_opcode[4:0] == 5'h09 || w_opcode[4:0] == 5'h05 ||
                            w_opcode[4:0] == 5'h15 || w_opcode[4:0] == 5'h0D ||
                            w_opcode[4:0] == 5'h1D || w_opcode[4:0] == 5'h19 ||
                            w_opcode[4:0] == 5'h01 || w_opcode[4:0] == 5'h11 ||
                            w_opcode[4:0] == 5'h12)
                            w_a_next = w_a - w_operand;
                        else if (w_opcode == 8'hE0 || w_opcode == 8'hE4 || w_opcode == 8'hEC)
                            w_a_next = w_x - w_operand;
                        else
                            w_a_next = w_y - w_operand;
                        w_p_next = status_nz(w_p, w_a_next);
                        if (w_opcode != 8'hE0 && w_opcode != 8'hE4 && w_opcode != 8'hEC &&
                            w_opcode != 8'hC0 && w_opcode != 8'hC4 && w_opcode != 8'hCC)
                            w_p_next[0] = (w_a >= w_operand);
                        else
                            w_p_next[0] = (w_opcode == 8'hE0 || w_opcode == 8'hE4 || w_opcode == 8'hEC)
                                        ? (w_x >= w_operand) : (w_y >= w_operand);
                        w_we_p = i_rdy;
                    end
                    8'h24,8'h2C,8'h34,8'h3C,8'h89: begin
                        w_p_next = w_p;
                        if (w_opcode != 8'h89) begin
                            w_p_next[7] = w_operand[7];
                            w_p_next[6] = w_operand[6];
                        end
                        w_p_next[1] = ((w_a & w_operand) == 8'h00);
                        w_we_p = i_rdy;
                    end
                    8'h83,8'hA3,8'h93,8'hB3: begin
                        w_p_next = w_p;
                        w_p_next[7] = r_memory_data[7];
                        w_p_next[6] = r_memory_data[6];
                        w_p_next[1] = ((r_memory_data & r_operand_lo) == 8'h00);
                        w_we_p = i_rdy;
                    end
                    8'h0A, 8'h4A, 8'h2A, 8'h6A: begin
                        case (w_opcode)
                            8'h0A: begin w_a_next = w_a << 1; w_p_next[0] = w_a[7]; end
                            8'h4A: begin w_a_next = w_a >> 1; w_p_next[0] = w_a[0]; end
                            8'h2A: begin w_a_next = {w_a[6:0], w_p[0]}; w_p_next[0] = w_a[7]; end
                            default: begin w_a_next = {w_p[0], w_a[7:1]}; w_p_next[0] = w_a[0]; end
                        endcase
                        w_p_next = status_nz(w_p_next, w_a_next);
                        w_we_a = i_rdy;
                        w_we_p = i_rdy;
                    end
                    8'h06,8'h0E,8'h16,8'h1E,8'h26,8'h2E,8'h36,8'h3E,
                    8'h46,8'h4E,8'h56,8'h5E,8'h66,8'h6E,8'h76,8'h7E,
                    8'hC6,8'hCE,8'hD6,8'hDE,8'hE6,8'hEE,8'hF6,8'hFE: begin
                        w_p_next = status_nz(w_p, w_rmw_result);
                        if (w_opcode[7:5] == 3'b000 || w_opcode[7:5] == 3'b001)
                            w_p_next[0] = r_memory_data[7];
                        if (w_opcode[7:5] == 3'b010 || w_opcode[7:5] == 3'b011)
                            w_p_next[0] = r_memory_data[0];
                        w_we_p = i_rdy;
                    end
                    8'h04,8'h0C,8'h14,8'h1C: begin
                        w_p_next = w_p;
                        w_p_next[1] = ((w_a & r_memory_data) == 8'h00);
                        w_we_p = i_rdy;
                    end
                    8'h07,8'h17,8'h27,8'h37,8'h47,8'h57,8'h67,8'h77,
                    8'h87,8'h97,8'hA7,8'hB7,8'hC7,8'hD7,8'hE7,8'hF7: begin end
                    8'h81,8'h85,8'h8D,8'h91,8'h92,8'h95,8'h99,8'h9D: begin
                        o_addr  = w_effective_addr;
                        o_data  = w_a;
                        o_write = i_rdy;
                    end
                    8'h84,8'h8C,8'h94,8'h86,8'h8E,8'h96: begin
                        o_addr  = w_effective_addr;
                        o_data  = (w_opcode == 8'h86 || w_opcode == 8'h8E || w_opcode == 8'h96) ? w_x : w_y;
                        o_write = i_rdy;
                    end
                    8'h64,8'h74,8'h9C,8'h9E: begin
                        o_addr  = w_effective_addr;
                        o_data  = 8'h00;
                        o_write = i_rdy;
                    end
                    8'h03,8'h13,8'h23: begin
                        o_addr = (w_opcode == 8'h03) ? 16'h0000
                               : (w_opcode == 8'h13) ? 16'h0002 : 16'h0003;
                        o_data = r_operand_lo;
                        o_write = i_rdy;
                        o_st    = 1'b1;
                    end
                    8'h18, 8'h38, 8'h58, 8'h78, 8'hB8, 8'hD8, 8'hF8: begin
                        case (w_opcode)
                            8'h18: w_p_next[0] = 1'b0;
                            8'h38: w_p_next[0] = 1'b1;
                            8'h58: w_p_next[2] = 1'b0;
                            8'h78: w_p_next[2] = 1'b1;
                            8'hB8: w_p_next[6] = 1'b0;
                            8'hD8: w_p_next[3] = 1'b0;
                            8'hF8: w_p_next[3] = 1'b1;
                            default: begin end
                        endcase
                        w_we_p = i_rdy;
                    end
                    8'hAA, 8'hA8, 8'h8A, 8'h98, 8'hBA, 8'h9A,
                    8'hE8, 8'hC8, 8'hCA, 8'h88, 8'h1A, 8'h3A: begin
                        case (w_opcode)
                            8'hAA: begin w_x_next = w_a; w_we_x = i_rdy; w_p_next = status_nz(w_p, w_a); end
                            8'hA8: begin w_y_next = w_a; w_we_y = i_rdy; w_p_next = status_nz(w_p, w_a); end
                            8'h8A: begin w_a_next = w_x; w_we_a = i_rdy; w_p_next = status_nz(w_p, w_x); end
                            8'h98: begin w_a_next = w_y; w_we_a = i_rdy; w_p_next = status_nz(w_p, w_y); end
                            8'hBA: begin w_x_next = w_s; w_we_x = i_rdy; w_p_next = status_nz(w_p, w_s); end
                            8'h9A: begin w_s_next = w_x; w_we_s = i_rdy; end
                            8'hE8: begin w_x_next = w_x + 8'd1; w_we_x = i_rdy; w_p_next = status_nz(w_p, w_x + 8'd1); end
                            8'hC8: begin w_y_next = w_y + 8'd1; w_we_y = i_rdy; w_p_next = status_nz(w_p, w_y + 8'd1); end
                            8'hCA: begin w_x_next = w_x - 8'd1; w_we_x = i_rdy; w_p_next = status_nz(w_p, w_x - 8'd1); end
                            8'h88: begin w_y_next = w_y - 8'd1; w_we_y = i_rdy; w_p_next = status_nz(w_p, w_y - 8'd1); end
                            8'h1A: begin w_a_next = w_a + 8'd1; w_we_a = i_rdy; w_p_next = status_nz(w_p, w_a + 8'd1); end
                            8'h3A: begin w_a_next = w_a - 8'd1; w_we_a = i_rdy; w_p_next = status_nz(w_p, w_a - 8'd1); end
                            default: begin end
                        endcase
                        w_we_p = i_rdy && (w_opcode != 8'h9A);
                    end
                    8'h02: begin
                        w_x_next = w_y;
                        w_y_next = w_x;
                        w_we_x = i_rdy;
                        w_we_y = i_rdy;
                    end
                    8'h22: begin
                        w_a_next = w_x;
                        w_x_next = w_a;
                        w_we_a = i_rdy;
                        w_we_x = i_rdy;
                    end
                    8'h42: begin
                        w_a_next = w_y;
                        w_y_next = w_a;
                        w_we_a = i_rdy;
                        w_we_y = i_rdy;
                    end
                    8'h62: begin w_a_next = 8'h00; w_we_a = i_rdy; end
                    8'h82: begin w_x_next = 8'h00; w_we_x = i_rdy; end
                    8'hC2: begin w_y_next = 8'h00; w_we_y = i_rdy; end
                    8'hF4: begin
                        w_p_next = w_p;
                        w_p_next[5] = 1'b1;
                        w_we_p = i_rdy;
                    end
                    8'h10,8'h30,8'h50,8'h70,8'h80,8'h90,8'hB0,8'hD0,8'hF0: begin
                        if (w_opcode == 8'h80 || branch_taken(w_opcode, w_p)) begin
                            w_pc_next = w_pc + {{8{r_operand_lo[7]}}, r_operand_lo};
                            w_pc_load = i_rdy;
                        end
                    end
                    8'h0F,8'h1F,8'h2F,8'h3F,8'h4F,8'h5F,8'h6F,8'h7F,
                    8'h8F,8'h9F,8'hAF,8'hBF,8'hCF,8'hDF,8'hEF,8'hFF: begin
                        if (r_memory_data[w_opcode[6:4]] == w_opcode[7]) begin
                            w_pc_next = w_pc + {{8{r_operand_hi[7]}}, r_operand_hi};
                            w_pc_load = i_rdy;
                        end
                    end
                    8'h44: begin
                        w_pc_next = w_pc + {{8{r_operand_lo[7]}}, r_operand_lo};
                        w_pc_load = i_rdy;
                    end
                    8'h4C, 8'h20: begin
                        w_pc_next = {r_operand_hi, r_operand_lo};
                        w_pc_load = i_rdy;
                    end
                    8'h6C,8'h7C: begin
                        w_pc_next = {r_pointer_hi, r_pointer_lo};
                        w_pc_load = i_rdy;
                    end
                    8'h60: begin
                        w_pc_next = {r_pointer_hi, r_pointer_lo} + 16'd1;
                        w_pc_load = i_rdy;
                    end
                    default: begin end
                endcase
            end
            default: begin end
        endcase
        if (w_internal_irq_write)
            o_write = 1'b0;
    end : BUS_OUTPUTS

    always_ff @(posedge i_clk) begin : CONTROL_STATE
        if (!i_rst_n) begin
            r_state      <= S_RESET_LO;
            r_operand_lo <= 8'h00;
            r_operand_hi <= 8'h00;
            r_pointer_lo <= 8'h00;
            r_pointer_hi <= 8'h00;
            r_memory_data <= 8'h00;
            r_rmw_result <= 8'h00;
            r_t_data     <= 8'h00;
            r_hsm        <= 1'b0;
            r_bmt_src    <= 16'h0000;
            r_bmt_dst    <= 16'h0000;
            r_bmt_length <= 16'h0000;
            r_bmt_data   <= 8'h00;
            r_bmt_alternate <= 1'b0;
            r_bmt_opcode <= 8'h73;
            r_vector_addr <= 16'hFFF6;
            r_irq_disable <= 3'b000;
            r_nmi_previous <= 1'b1;
            r_nmi_pending <= 1'b0;
            r_tiq_pending <= 1'b0;
            r_resume_bmt <= 1'b0;
        end
        else begin
            r_nmi_previous <= i_nmi_n;
            if (r_nmi_previous && !i_nmi_n)
                r_nmi_pending <= 1'b1;
            if (!i_tiq_n)
                r_tiq_pending <= 1'b1;
            if (i_rdy) begin
                case (r_state)
                S_RESET_LO: begin
                    r_operand_lo <= i_data;
                    r_state      <= S_RESET_HI;
                end
                S_RESET_HI: begin
                    r_operand_hi <= i_data;
                    r_state      <= S_RESET_LOAD;
                end
                S_RESET_LOAD: r_state <= S_FETCH;
                S_FETCH: begin
                    if (w_interrupt_pending) begin
                        r_vector_addr <= w_interrupt_vector;
                        if (w_interrupt_vector == 16'hFFFC)
                            r_nmi_pending <= 1'b0;
                        r_state <= S_INT_PUSH_HI;
                    end
                    else begin
                        r_state <= S_DECODE;
                    end
                end
                S_DECODE: begin
                    case (w_opcode)
                        8'h73,8'hC3,8'hD3,8'hE3,8'hF3: begin
                            r_bmt_opcode <= w_opcode;
                            r_state <= S_BMT_SRC_LO;
                        end
                        8'h10,8'h30,8'h50,8'h70,8'h80,8'h90,8'hB0,8'hD0,8'hF0:
                            r_state <= S_OPERAND_LO;
                        8'h18, 8'h38, 8'h58, 8'h78, 8'hB8, 8'hD8, 8'hF8,
                        8'hAA, 8'hA8, 8'h8A, 8'h98, 8'hBA, 8'h9A,
                        8'hE8, 8'hC8, 8'hCA, 8'h88, 8'h1A, 8'h3A,
                        8'h0A, 8'h4A, 8'h2A, 8'h6A,
                        8'h02,8'h22,8'h42,8'h54,8'h62,8'h82,8'hC2,8'hD4,8'hF4:
                            r_state <= S_EXECUTE;
                        8'h48,8'h08,8'h5A,8'hDA: r_state <= S_STACK_PUSH;
                        8'h68,8'h28,8'h7A,8'hFA: r_state <= S_STACK_PULL;
                        8'h60: r_state <= S_RTS_PULL_LO;
                        8'h40: r_state <= S_RTI_PULL_P;
                        8'h00: begin
                            r_vector_addr <= 16'hFFF6;
                            r_state <= S_BRK_PUSH_HI;
                        end
                        8'h44,8'h83,8'h93,8'hA3,8'hB3: r_state <= S_OPERAND_LO;
                        default: r_state <= (address_mode(w_opcode) != AM_NONE)
                                                 ? S_OPERAND_LO : S_FETCH;
                    endcase
                end
                S_OPERAND_LO: begin
                    r_operand_lo <= i_data;
                    if (is_tst(w_opcode))
                        r_state <= S_TST_ADDR_LO;
                    else if (w_opcode == 8'h44)
                        r_state <= S_JSR_PUSH_HI;
                    else begin
                        case (address_mode(w_opcode))
                            AM_ABS, AM_ABSX, AM_ABSY: r_state <= S_OPERAND_HI;
                            AM_IZX, AM_IZY, AM_IZP: r_state <= S_POINTER_LO;
                            AM_ZP, AM_ZPX, AM_ZPY: r_state <= is_store(w_opcode) ? S_EXECUTE : S_MEMORY_READ;
                            default: r_state <= S_EXECUTE;
                        endcase
                    end
                end
                S_OPERAND_HI: begin
                    r_operand_hi <= i_data;
                    case (w_opcode)
                        8'h8C,8'h8D,8'h8E,8'h99,8'h9C,8'h9D,8'h9E: r_state <= S_EXECUTE;
                        8'h4C: r_state <= S_EXECUTE;
                        8'h6C,8'h7C: r_state <= S_JUMP_PTR_LO;
                        8'h20: r_state <= S_JSR_PUSH_HI;
                        default: r_state <= S_MEMORY_READ;
                    endcase
                end
                S_POINTER_LO: begin
                    r_pointer_lo <= i_data;
                    r_state      <= S_POINTER_HI;
                end
                S_POINTER_HI: begin
                    r_pointer_hi <= i_data;
                    r_state <= is_store(w_opcode) ? S_EXECUTE : S_MEMORY_READ;
                end
                S_MEMORY_READ: begin
                    if (w_effective_addr == 16'h1402)
                        r_memory_data <= {5'b00000, r_irq_disable};
                    else if (w_effective_addr == 16'h1403)
                        r_memory_data <= {5'b00000, r_tiq_pending, !i_irq1_n, !i_irq2_n};
                    else
                        r_memory_data <= i_data;
                    r_state       <= is_bit_branch(w_opcode) ? S_BIT_BRANCH_REL : S_EXECUTE;
                end
                S_TST_ADDR_LO: begin
                    r_operand_hi <= i_data;
                    r_state <= (w_opcode == 8'h83 || w_opcode == 8'hA3)
                             ? S_MEMORY_READ : S_TST_ADDR_HI;
                end
                S_TST_ADDR_HI: begin
                    r_pointer_lo <= i_data;
                    r_state <= S_MEMORY_READ;
                end
                S_BMT_SRC_LO: begin
                    r_bmt_src[7:0] <= i_data;
                    r_state <= S_BMT_SRC_HI;
                end
                S_BMT_SRC_HI: begin
                    r_bmt_src[15:8] <= i_data;
                    r_state <= S_BMT_DST_LO;
                end
                S_BMT_DST_LO: begin
                    r_bmt_dst[7:0] <= i_data;
                    r_state <= S_BMT_DST_HI;
                end
                S_BMT_DST_HI: begin
                    r_bmt_dst[15:8] <= i_data;
                    r_state <= S_BMT_LEN_LO;
                end
                S_BMT_LEN_LO: begin
                    r_bmt_length[7:0] <= i_data;
                    r_state <= S_BMT_LEN_HI;
                end
                S_BMT_LEN_HI: begin
                    r_bmt_length[15:8] <= i_data;
                    r_bmt_alternate <= 1'b0;
                    r_state <= S_BMT_READ;
                end
                S_BMT_READ: begin
                    r_bmt_data <= i_data;
                    r_state <= S_BMT_WRITE;
                end
                S_BMT_WRITE: begin
                    case (r_bmt_opcode)
                        8'h73: begin
                            r_bmt_src <= r_bmt_src + 16'd1;
                            r_bmt_dst <= r_bmt_dst + 16'd1;
                        end
                        8'hC3: begin
                            r_bmt_src <= r_bmt_src - 16'd1;
                            r_bmt_dst <= r_bmt_dst - 16'd1;
                        end
                        8'hD3: r_bmt_src <= r_bmt_src + 16'd1;
                        8'hE3: begin
                            r_bmt_src <= r_bmt_src + 16'd1;
                            r_bmt_alternate <= ~r_bmt_alternate;
                        end
                        8'hF3: begin
                            r_bmt_dst <= r_bmt_dst + 16'd1;
                            r_bmt_alternate <= ~r_bmt_alternate;
                        end
                        default: begin end
                    endcase
                    r_bmt_length <= r_bmt_length - 16'd1;
                    if (w_interrupt_pending && (r_bmt_length != 16'd1)) begin
                        r_vector_addr <= w_interrupt_vector;
                        r_resume_bmt <= 1'b1;
                        if (w_interrupt_vector == 16'hFFFC)
                            r_nmi_pending <= 1'b0;
                        r_state <= S_INT_PUSH_HI;
                    end
                    else begin
                        r_state <= (r_bmt_length == 16'd1) ? S_FETCH : S_BMT_READ;
                    end
                end
                S_BIT_BRANCH_REL: begin
                    r_operand_hi <= i_data;
                    r_state <= S_EXECUTE;
                end
                S_EXECUTE: begin
                    if (is_t_alu(w_opcode) && w_p[5]) begin
                        r_state <= S_T_READ;
                    end
                    else if (is_rmw(w_opcode)) begin
                        r_rmw_result <= w_rmw_result;
                        r_state <= S_RMW_WRITE;
                    end
                    else begin
                        r_state <= S_FETCH;
                    end
                    case (w_opcode)
                        8'h54: r_hsm <= 1'b0;
                        8'hD4: r_hsm <= 1'b1;
                        default: begin end
                    endcase
                    if (w_internal_irq_write) begin
                        if (w_effective_addr == 16'h1402)
                            r_irq_disable <= w_store_data[2:0];
                        else
                            r_tiq_pending <= 1'b0;
                    end
                end
                S_T_READ: begin
                    r_t_data <= i_data;
                    r_state <= S_T_WRITE;
                end
                S_T_WRITE: r_state <= S_FETCH;
                S_RMW_WRITE: r_state <= S_FETCH;
                S_JUMP_PTR_LO: begin
                    r_pointer_lo <= i_data;
                    r_state <= S_JUMP_PTR_HI;
                end
                S_JUMP_PTR_HI: begin
                    r_pointer_hi <= i_data;
                    r_state <= S_EXECUTE;
                end
                S_STACK_PUSH, S_STACK_PULL: r_state <= S_FETCH;
                S_JSR_PUSH_HI: r_state <= S_JSR_PUSH_LO;
                S_JSR_PUSH_LO: r_state <= S_EXECUTE;
                S_RTS_PULL_LO: begin
                    r_pointer_lo <= i_data;
                    r_state <= S_RTS_PULL_HI;
                end
                S_RTS_PULL_HI: begin
                    r_pointer_hi <= i_data;
                    r_state <= S_EXECUTE;
                end
                S_BRK_PUSH_HI: r_state <= S_BRK_PUSH_LO;
                S_BRK_PUSH_LO: r_state <= S_BRK_PUSH_P;
                S_BRK_PUSH_P: r_state <= S_VECTOR_LO;
                S_INT_PUSH_HI: r_state <= S_INT_PUSH_LO;
                S_INT_PUSH_LO: r_state <= S_INT_PUSH_P;
                S_INT_PUSH_P: r_state <= S_VECTOR_LO;
                S_VECTOR_LO: begin
                    r_pointer_lo <= i_data;
                    r_state <= S_VECTOR_HI;
                end
                S_VECTOR_HI: begin
                    r_pointer_hi <= i_data;
                    r_state <= S_VECTOR_LOAD;
                end
                S_VECTOR_LOAD: r_state <= S_FETCH;
                S_RTI_PULL_P: r_state <= S_RTI_PULL_LO;
                S_RTI_PULL_LO: begin
                    r_pointer_lo <= i_data;
                    r_state <= S_RTI_PULL_HI;
                end
                S_RTI_PULL_HI: begin
                    r_pointer_hi <= i_data;
                    r_state <= S_RTI_LOAD;
                end
                S_RTI_LOAD: begin
                    if (r_resume_bmt) begin
                        r_resume_bmt <= 1'b0;
                        r_state <= S_BMT_READ;
                    end
                    else begin
                        r_state <= S_FETCH;
                    end
                end
                default:   r_state <= S_RESET_LO;
                endcase
            end
        end
    end : CONTROL_STATE

    huc_6280_inst u_instruction_register (
        .i_clk(i_clk), .i_rst_n(i_rst_n), .i_load(w_ir_load), .i_data(i_data),
        .o_opcode(w_opcode), .o_valid(w_ir_valid)
    );

    huc_6280_regs u_registers (
        .i_clk(i_clk), .i_rst_n(i_rst_n),
        .i_we_a(w_we_a), .i_we_x(w_we_x), .i_we_y(w_we_y),
        .i_we_s(w_we_s), .i_we_p(w_we_p),
        .i_pc_load(w_pc_load), .i_pc_inc(w_pc_inc),
        .i_a(w_a_next), .i_x(w_x_next), .i_y(w_y_next), .i_s(w_s_next), .i_p(w_p_next),
        .i_pc(w_pc_next),
        .o_a(w_a), .o_x(w_x), .o_y(w_y), .o_s(w_s), .o_p(w_p), .o_pc(w_pc)
    );

    wire w_unused = &{1'b0, w_ir_valid};
endmodule : huc_6280_core
`default_nettype wire
