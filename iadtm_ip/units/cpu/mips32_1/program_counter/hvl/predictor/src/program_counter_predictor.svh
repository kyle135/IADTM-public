//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_predictor
// Description:  Reference model of program_counter. From one cycle's inputs and
//               the program counter during that cycle it predicts the program
//               counter the next edge loads and the branch target:
//
//   next PC        exception_vector  if exception_taken (overrides everything)
//                  redirect_target   else if redirect_fire (overrides stall)
//                  PC                else if stall
//                  PC + 4            otherwise
//
//   branch target  branch_pc + (sign_extend(instruction[15:0]) << 2)   not a jump
//                  {branch_pc[31:28], instruction[25:0], 2'b00}        J, JAL
//                  jump_target                                         other jumps
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_PREDICTOR__SVH
    `define __PROGRAM_COUNTER_PREDICTOR__SVH
class program_counter_predictor extends uvm_subscriber #(program_counter_sequence_item);
    typedef program_counter_predictor this_type_t;
    `uvm_component_utils(program_counter_predictor);

    uvm_analysis_port #(program_counter_sequence_item) expected_port;

    function new(string name = "program_counter_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
        expected_port = new("expected_port", this);
    endfunction : build_phase

    virtual function void write(program_counter_sequence_item t);
        program_counter_sequence_item item;
        logic [31:0] offset;
        if (!$cast(item, t.clone()))
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")

        if (item.exception_taken)    item.pc_out = item.exception_vector;
        else if (item.redirect_fire) item.pc_out = item.redirect_target;
        else if (item.stall)         item.pc_out = item.pc;
        else                         item.pc_out = item.pc + 32'd4;

        offset = {{14{item.instruction[15]}}, item.instruction[15:0], 2'b00};
        if (!item.jump)
            item.branch_target = item.branch_pc + offset;
        else if (item.instruction[31:26] inside {J_OP, JAL_OP})
            item.branch_target = {item.branch_pc[31:28], item.instruction[25:0], 2'b00};
        else
            item.branch_target = item.jump_target;

        expected_port.write(item);
    endfunction : write

endclass : program_counter_predictor
`endif // __PROGRAM_COUNTER_PREDICTOR__SVH
