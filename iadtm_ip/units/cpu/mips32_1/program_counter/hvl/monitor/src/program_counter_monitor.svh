//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  program_counter_monitor
// Description:  UVM Monitor for program_counter.
//-----------------------------------------------------------------------------
`ifndef __PROGRAM_COUNTER_MONITOR__SVH
    `define __PROGRAM_COUNTER_MONITOR__SVH
class program_counter_monitor extends uvm_monitor;
    typedef program_counter_monitor this_type_t;
    `uvm_component_utils(program_counter_monitor)

    localparam logic [31:0] RESET_VECTOR = 32'hBFC0_0000;

    virtual program_counter_interface                  pc_intf;
    program_counter_config                             pc_cfg;
    uvm_analysis_port #(program_counter_sequence_item) drv_ap;   // inputs, to the predictor
    uvm_analysis_port #(program_counter_sequence_item) mon_ap;   // outputs, to the scoreboard

    function new(string name = "program_counter_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual program_counter_interface)::get(this, "", "pc_intf", pc_intf))
            `uvm_fatal("program_counter_monitor", {"Virtual interface must be set for ", get_full_name(), ".pc_intf"});
        if (!uvm_config_db#(program_counter_config)::get(this, "", "pc_cfg", pc_cfg))
            `uvm_fatal("program_counter_monitor", {"Configuration object must be set for ", get_full_name(), ".pc_cfg"});
    endfunction : build_phase

    // One loop publishes both sides, so they stay paired one to one. Each cycle it
    // samples the program counter the last edge loaded (edge + 1 ns), which is the output
    // for last cycle's inputs, then this cycle's inputs with the branch target they give
    // (edge + 2 ns), starting from that program counter. The branch target is
    // combinational, so it is published with the next cycle's program counter.
    task run_phase(uvm_phase phase);
        program_counter_sequence_item in_item;
        program_counter_sequence_item out_item;
        logic [31:0] pc_now;
        logic [31:0] last_branch_target;
        bit          have_inputs = 1'b0;

        // The asynchronous reset loads the reset vector. A reset held low from time 0 has
        // no falling edge under a two-state simulator (Verilator), so the register loads
        // on the first clock edge in reset instead; check after that edge.
        #1ns;
        if (pc_intf.i_rst_n === 1'b0 && pc_intf.program_counter !== RESET_VECTOR) begin
            @(posedge pc_intf.i_clk);
            #1ns;
        end
        if (pc_intf.i_rst_n === 1'b0 && pc_intf.program_counter !== RESET_VECTOR)
            `uvm_error("program_counter_monitor",
                $sformatf("program counter in reset = %08h, expected %08h", pc_intf.program_counter, RESET_VECTOR))

        wait(pc_intf.i_rst_n === 1'b1);
        @(posedge pc_intf.i_clk);
        forever begin
            pc_intf.capture_pc(pc_now);
            if (have_inputs) begin
                out_item = program_counter_sequence_item::type_id::create("output_item");
                out_item.pc_out        = pc_now;
                out_item.branch_target = last_branch_target;
                mon_ap.write(out_item);
            end
            in_item = program_counter_sequence_item::type_id::create("input_item");
            pc_intf.capture_inputs(
                .o_instruction     (in_item.instruction     ),
                .o_branch_pc       (in_item.branch_pc       ),
                .o_jump            (in_item.jump            ),
                .o_redirect_fire   (in_item.redirect_fire   ),
                .o_redirect_target (in_item.redirect_target ),
                .o_jump_target     (in_item.jump_target     ),
                .o_stall           (in_item.stall           ),
                .o_exception_taken (in_item.exception_taken ),
                .o_exception_vector(in_item.exception_vector),
                .o_branch_target   (last_branch_target      ));
            in_item.pc  = pc_now;
            have_inputs = 1'b1;
            drv_ap.write(in_item);
            @(posedge pc_intf.i_clk);
        end
    endtask : run_phase

endclass : program_counter_monitor
`endif // __PROGRAM_COUNTER_MONITOR__SVH
