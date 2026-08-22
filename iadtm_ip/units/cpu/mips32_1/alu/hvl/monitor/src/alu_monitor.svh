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

    task run_phase(uvm_phase phase);
        wait(alu_intf.i_rst_n === 1'b1);
        @(posedge alu_intf.i_clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase
 
    virtual task monitor_inputs( );
    alu_sequence_item item;
    logic           valid;
    begin
        item = alu_sequence_item::type_id::create("input_item");
        forever begin
            valid = 1'b0;
            alu_intf.capture_inputs(
                .i_instruction(item.instruction),
                .i_program_counter(item.program_counter),
                .i_gpr_a(item.gpr_a),
                .i_gpr_b(item.gpr_b),
                .i_gpr_c(item.gpr_c),
                .i_SPR_h(item.SPR_h),                
                .i_SPR_l(item.SPR_l),                
                .o_valid(valid     )
            ); 
            
            if (valid === 1'b1) begin
                drv_ap.write(item); // Write into scoreboard
            end
            @(posedge alu_intf.i_clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs( );
    alu_sequence_item item;
    logic           valid;
    begin
        item = alu_sequence_item::type_id::create("output_item");
        forever begin
            valid = 1'b0;
            @(posedge alu_intf.i_clk);
            #1ns;
            alu_intf.capture_outputs(
                .o_c_adr(item.ex_c_adr),
                .o_c_dat(item.ex_c_dat),
                .o_c_val(item.ex_c_val),
                .o_h_dat(item.ex_h_dat),
                .o_h_val(item.ex_h_val),
                .o_l_dat(item.ex_l_dat),
                .o_l_val(item.ex_l_val),
                .o_o_val(item.ex_o_val),
                .o_z_val(item.ex_z_val),
                .o_valid(valid        ));
            if (valid === 1'b1) begin
                mon_ap.write(item);
            end
        end
    end
    endtask : monitor_outputs

 endclass :  alu_monitor
 `endif // __ALU_MONITOR__SVH
