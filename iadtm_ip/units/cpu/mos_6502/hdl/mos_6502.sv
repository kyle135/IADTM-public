//---------------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mos_6502
// Description:
//   Top-level structural skeleton for a MOS 6502-compatible CPU core.
//   This file wires architectural units and intentionally leaves full
//   instruction/microcycle behavior for subsequent implementation.
//---------------------------------------------------------------------------------------
`default_nettype wire
module mos_6502
#(
    parameter int A = 16,
    parameter int D = 8
) (
    //---------------------------------
    // Global Signals
    //---------------------------------
    input  wire         i_clk,
    input  wire         i_rst_n,
    input  wire         i_m2,
    //---------------------------------
    // External Interrupts (active-low)
    //---------------------------------
    input  wire         i_irq_n,
    input  wire         i_nmi_n,
    //---------------------------------
    // External Data Bus
    //---------------------------------
    input  wire [D-1:0] i_dat,
    output wire [D-1:0] o_dat,
    output wire [A-1:0] o_adr,
    output wire         o_rd_wr_n
);

    //-----------------------------------------------------------------------------------
    // Local interconnect
    //-----------------------------------------------------------------------------------
    wire [A-1:0] pc_q;
    wire [A-1:0] pc_next;
    wire         pc_inc;
    wire         pc_load;

    wire [D-1:0] ir_opcode;
    wire         ir_valid;
    wire         ir_load;

    wire [3:0]   dec_alu_op;
    wire [2:0]   dec_addr_mode;
    wire         dec_is_branch;
    wire         dec_is_jump;
    wire         dec_is_store;

    wire         ctrl_mem_read;
    wire         ctrl_mem_write;
    wire         ctrl_we_a;
    wire         ctrl_we_x;
    wire         ctrl_we_y;
    wire         ctrl_we_sp;
    wire         ctrl_we_p;
    wire         ctrl_op_lo_load;
    wire         ctrl_op_hi_load;
    wire [3:0]   ctrl_alu_op;
    wire [2:0]   ctrl_addr_mode;

    wire [D-1:0] reg_a_q;
    wire [D-1:0] reg_x_q;
    wire [D-1:0] reg_y_q;
    wire [D-1:0] reg_sp_q;
    wire [D-1:0] reg_p_q;

    wire [D-1:0] alu_y;
    wire         alu_n;
    wire         alu_z;
    wire         alu_c;
    wire         alu_v;

    wire [A-1:0] eff_addr;
    wire [D-1:0] bus_rdata;

    wire         irq_pending;
    wire         nmi_pending;

    wire [D-1:0] alu_rhs;
    wire [D-1:0] reg_a_d;
    reg  [D-1:0] op_lo_q;
    reg  [D-1:0] op_hi_q;

    //-----------------------------------------------------------------------------------
    // Datapath glue
    //-----------------------------------------------------------------------------------
    assign alu_rhs = op_lo_q;
    assign reg_a_d = op_lo_q;
    assign pc_next = pc_q + A'(16'd1);

    always @(posedge i_clk or negedge i_rst_n)
        if (!i_rst_n) begin
            op_lo_q <= '0;
            op_hi_q <= '0;
        end else begin
            if (ctrl_op_lo_load)
                op_lo_q <= bus_rdata;
            if (ctrl_op_hi_load)
                op_hi_q <= bus_rdata;
        end

    //-----------------------------------------------------------------------------------
    // Unit instances
    //-----------------------------------------------------------------------------------
    mos_6502_program_counter #(
        .A (A)
    ) u_program_counter (
        .i_clk     ( i_clk   ),
        .i_rst_n   ( i_rst_n ),
        .i_inc     ( pc_inc  ),
        .i_load    ( pc_load ),
        .i_next_pc ( pc_next ),
        .o_pc      ( pc_q    )
    );

    mos_6502_instruction_register #(
        .D (D)
    ) u_instruction_register (
        .i_clk      ( i_clk     ),
        .i_rst_n    ( i_rst_n   ),
        .i_load     ( ir_load   ),
        .i_data     ( bus_rdata ),
        .o_opcode   ( ir_opcode ),
        .o_ir_valid ( ir_valid  )
    );

    mos_6502_decoder #(
        .D (D)
    ) u_decoder (
        .i_opcode    ( ir_opcode     ),
        .o_alu_op    ( dec_alu_op    ),
        .o_addr_mode ( dec_addr_mode ),
        .o_is_branch ( dec_is_branch ),
        .o_is_jump   ( dec_is_jump   ),
        .o_is_store  ( dec_is_store  )
    );

    mos_6502_control_unit u_control_unit (
        .i_clk         ( i_clk          ),
        .i_rst_n       ( i_rst_n        ),
        .i_m2          ( i_m2           ),
        .i_ir_valid    ( ir_valid       ),
        .i_irq_pending ( irq_pending    ),
        .i_nmi_pending ( nmi_pending    ),
        .i_is_branch   ( dec_is_branch  ),
        .i_is_jump     ( dec_is_jump    ),
        .i_is_store    ( dec_is_store   ),
        .i_dec_alu_op  ( dec_alu_op     ),
        .i_addr_mode   ( dec_addr_mode  ),
        .o_pc_inc      ( pc_inc         ),
        .o_pc_load     ( pc_load        ),
        .o_ir_load     ( ir_load        ),
        .o_mem_read    ( ctrl_mem_read  ),
        .o_mem_write   ( ctrl_mem_write ),
        .o_we_a        ( ctrl_we_a      ),
        .o_we_x        ( ctrl_we_x      ),
        .o_we_y        ( ctrl_we_y      ),
        .o_we_sp       ( ctrl_we_sp     ),
        .o_we_p        ( ctrl_we_p      ),
        .o_op_lo_load  ( ctrl_op_lo_load),
        .o_op_hi_load  ( ctrl_op_hi_load),
        .o_alu_op      ( ctrl_alu_op    ),
        .o_addr_mode   ( ctrl_addr_mode )
    );

    mos_6502_register_file #(
        .D (D)
    ) u_register_file (
        .i_clk   ( i_clk      ),
        .i_rst_n ( i_rst_n    ),
        .i_we_a  ( ctrl_we_a  ),
        .i_we_x  ( ctrl_we_x  ),
        .i_we_y  ( ctrl_we_y  ),
        .i_we_sp ( ctrl_we_sp ),
        .i_we_p  ( ctrl_we_p  ),
        .i_a     ( reg_a_d    ),
        .i_x     ( alu_y      ),
        .i_y     ( alu_y      ),
        .i_sp    ( alu_y      ),
        .i_p     ( {alu_n, alu_v, 1'b1, reg_p_q[4:2], alu_z, alu_c} ),
        .o_a     ( reg_a_q    ),
        .o_x     ( reg_x_q    ),
        .o_y     ( reg_y_q    ),
        .o_sp    ( reg_sp_q   ),
        .o_p     ( reg_p_q    )
    );

    mos_6502_alu #(
        .D (D)
    ) u_alu (
        .i_a     ( reg_a_q     ),
        .i_b     ( alu_rhs     ),
        .i_carry ( reg_p_q[0]  ),
        .i_op    ( ctrl_alu_op ),
        .o_y     ( alu_y       ),
        .o_n     ( alu_n       ),
        .o_z     ( alu_z       ),
        .o_c     ( alu_c       ),
        .o_v     ( alu_v       )
    );

    mos_6502_address_unit #(
        .A (A),
        .D (D)
    ) u_address_unit (
        .i_pc        ( pc_q           ),
        .i_a         ( reg_a_q        ),
        .i_x         ( reg_x_q        ),
        .i_y         ( reg_y_q        ),
        .i_sp        ( reg_sp_q       ),
        .i_addr_mode ( ctrl_addr_mode ),
        .i_op_lo     ( op_lo_q        ),
        .i_op_hi     ( op_hi_q        ),
        .o_addr      ( eff_addr       )
    );

    mos_6502_interrupt_unit u_interrupt_unit (
        .i_clk         ( i_clk       ),
        .i_rst_n       ( i_rst_n     ),
        .i_irq_n       ( i_irq_n     ),
        .i_nmi_n       ( i_nmi_n     ),
        .i_irq_enable  ( ~reg_p_q[2] ),
        .o_irq_pending ( irq_pending ),
        .o_nmi_pending ( nmi_pending )
    );

    mos_6502_bus_interface #(
        .A (A),
        .D (D)
    ) u_bus_interface (
        .i_addr       ( eff_addr       ),
        .i_write_data ( reg_a_q        ),
        .i_mem_read   ( ctrl_mem_read  ),
        .i_mem_write  ( ctrl_mem_write ),
        .i_read_data  ( i_dat          ),
        .o_addr       ( o_adr          ),
        .o_write_data ( o_dat          ),
        .o_rd_wr_n    ( o_rd_wr_n      ),
        .o_data_to_cpu( bus_rdata      )
    );

endmodule : mos_6502
`default_nettype wire
