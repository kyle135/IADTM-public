//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module:       UVM Monitor class for alu
//-------------------------------------------------------------------------------------------------
`ifndef __ALU_MONITOR__SVH
    `define __ALU_MONITOR__SVH
class  alu_monitor extends uvm_monitor;
    typedef alu_monitor this_type_t;
    `uvm_component_utils(alu_monitor)
 
    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual alu_interface                 alu_intf;
    alu_config                            alu_cfg;
    uvm_analysis_port #(alu_sequence_item) drv_ap;
    uvm_analysis_port #(alu_sequence_item) mon_ap;
 
    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------    
    function new(string name="alu_monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new
 
    function void build_phase(uvm_phase phase);
    begin
       super.build_phase(phase );
 
        if (!uvm_config_db#(virtual  alu_interface)::get(this, "", "alu_intf", alu_intf))
            `uvm_fatal ("alu_monitor", {"Virtual interface must be set for ", get_full_name ( ), ".alu_intf"});
        if (!uvm_config_db#(alu_config)::get(this, "", "alu_cfg", alu_cfg))
            `uvm_fatal ("alu_monitor", {"Configuration object must be set for ", get_full_name ( ), ".alu_cfg"});
    end
    endfunction : build_phase

    // One loop publishes both sides, so they stay paired one to one: the outputs the ALU
    // registers on an edge belong to the inputs captured in the cycle before it, and they are
    // published exactly when those inputs were, whether or not the instruction writes
    // anything. (Publishing outputs only when ex_c/h/l_val was set dropped every instruction
    // that writes nothing, an overflowing ADD for one, so every later output was compared with
    // the wrong prediction.) Each publication is a new item, because subscribers keep handles.
    task run_phase(uvm_phase phase);
        alu_sequence_item in_item;
        alu_sequence_item out_item;
        logic             in_valid;
        logic             unused_valid;
        wait(alu_intf.i_rst_n === 1'b1);
        @(posedge alu_intf.i_clk);
        in_valid = 1'b0;
        forever begin
            // Outputs registered on this edge, for last cycle's inputs (sampled at edge + 1 ns)
            if (in_valid === 1'b1) begin
                out_item = alu_sequence_item::type_id::create("output_item");
                alu_intf.capture_outputs(
                    .o_c_adr(out_item.ex_c_adr),
                    .o_c_dat(out_item.ex_c_dat),
                    .o_c_val(out_item.ex_c_val),
                    .o_h_dat(out_item.ex_h_dat),
                    .o_h_val(out_item.ex_h_val),
                    .o_l_dat(out_item.ex_l_dat),
                    .o_l_val(out_item.ex_l_val),
                    .o_o_val(out_item.ex_o_val),
                    .o_z_val(out_item.ex_z_val),
                    .o_valid(unused_valid      ));
                mon_ap.write(out_item);
            end else begin
                #1ns;
            end
            // This cycle's inputs (sampled at edge + 2 ns)
            in_item = alu_sequence_item::type_id::create("input_item");
            alu_intf.capture_inputs(
                .i_instruction(in_item.instruction),
                .i_program_counter(in_item.program_counter),
                .i_gpr_a(in_item.gpr_a),
                .i_gpr_b(in_item.gpr_b),
                .i_gpr_c(in_item.gpr_c),
                .i_SPR_h(in_item.SPR_h),
                .i_SPR_l(in_item.SPR_l),
                .o_valid(in_valid)
            );
            if (in_valid === 1'b1) begin
                drv_ap.write(in_item); // To the predictor
            end
            @(posedge alu_intf.i_clk);
        end
    endtask : run_phase

 endclass :  alu_monitor
 `endif // __ALU_MONITOR__SVH
