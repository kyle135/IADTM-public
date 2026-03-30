//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_predictor
// Description:  Pure SystemVerilog golden model that mirrors the program_counter
//               next-PC logic. Maintains internal state (expected_pc) and
//               computes the expected next PC for each transaction.
//               No DPI-C needed — the logic is straightforward.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_PREDICTOR__SVH
    `define __PROGRAM_COUNTER_PREDICTOR__SVH
class program_counter_predictor extends uvm_subscriber #(program_counter_sequence_item);
    typedef program_counter_predictor this_type_t;
    `uvm_component_utils(program_counter_predictor);
    uvm_analysis_port #(program_counter_sequence_item) expected_port;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer A = 32;
    localparam [A-1:0] PC_INCREMENT = {{(A-3){1'b0}}, 3'b100};
    localparam [A-1:0] RESET_VECTOR = 'h1FC00000;

    //-------------------------------------------------------------------------
    // Internal State — mirrors the DUT's program_counter register
    //-------------------------------------------------------------------------
    logic [A-1:0] expected_pc;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "program_counter_predictor", uvm_component parent = null);
        super.new(name, parent);
        expected_pc = RESET_VECTOR;
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // write — computes expected next PC from inputs and internal state
    //
    // Timing model:
    //   Input monitor captures inputs at cycle N (before posedge).
    //   This function computes next_pc from expected_pc and those inputs.
    //   The expected_pc represents the PC that was loaded at the LAST posedge.
    //   The next_pc will be compared against the DUT output at cycle N+1.
    //-------------------------------------------------------------------------
    virtual function void write(program_counter_sequence_item t);
    program_counter_sequence_item item;
    logic [A-1:0] next_pc;
    logic [A-1:0] incremented_pc;
    logic [A-1:0] sign_extend_offset;
    logic [A-1:0] pc_offset;
    logic [A-1:0] branch_address;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            //-------------------------------------------------------------
            // Compute next PC — mirrors RTL exactly
            //-------------------------------------------------------------
            incremented_pc    = expected_pc + PC_INCREMENT;
            sign_extend_offset = {{(A-16){item.instruction[15]}}, item.instruction[15:0]};
            pc_offset         = sign_extend_offset << 2;
            branch_address    = incremented_pc + pc_offset;

            if (item.branch && item.zero)
                next_pc = branch_address;
            else if (item.jump && ((item.instruction[31:26] == J_OP) || (item.instruction[31:26] == JAL_OP)))
                // MIPS32 spec: jumpAddr = {PC+4[31:28], target[25:0], 2'b00}
                next_pc = {incremented_pc[A-1:A-4], item.instruction[25:0], 2'b00};
            else if (item.jump) // JR / JALR — register-based jump
                next_pc = item.jump_target;
            else
                next_pc = incremented_pc;

            // Set expected output and advance internal state
            item.pc_out  = next_pc;
            expected_pc  = next_pc;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : program_counter_predictor
`endif // __PROGRAM_COUNTER_PREDICTOR__SVH
