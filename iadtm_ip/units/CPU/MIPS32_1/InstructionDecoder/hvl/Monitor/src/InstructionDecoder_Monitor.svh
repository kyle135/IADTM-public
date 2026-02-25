//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Monitor
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_MONITOR__SVH
    `define __INSTRUCTIONDECODER_MONITOR__SVH
class InstructionDecoder_Monitor extends uvm_monitor;
    typedef InstructionDecoder_Monitor this_type_t;
    `uvm_component_utils(InstructionDecoder_Monitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual InstructionDecoder_Interface                    id_intf;
    InstructionDecoder_Config                               id_cfg;
    uvm_analysis_port #(InstructionDecoder_SequenceItem)    drv_ap;
    uvm_analysis_port #(InstructionDecoder_SequenceItem)    mon_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Monitor", uvm_component parent);
        super.new(name, parent);
        mon_ap = new("mon_ap", this);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
    begin
        super.build_phase(phase);
        if (!uvm_config_db#(virtual InstructionDecoder_Interface)::get(this, "", "id_intf", id_intf))
            `uvm_fatal("InstructionDecoder_Monitor", {"Virtual interface must be set for ", get_full_name(), ".id_intf"});
        if (!uvm_config_db#(InstructionDecoder_Config)::get(this, "", "id_cfg", id_cfg))
            `uvm_fatal("InstructionDecoder_Monitor", {"Configuration object must be set for ", get_full_name(), ".id_cfg"});
    end
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        wait(id_intf.rstn === 1'b1);
        @(posedge id_intf.clk);
        fork
            monitor_inputs();
            monitor_outputs();
        join
    endtask : run_phase

    virtual task monitor_inputs();
    InstructionDecoder_SequenceItem item;
    logic valid;
    begin
        item = InstructionDecoder_SequenceItem::type_id::create("input_item");
        forever begin
            valid = 1'b0;
            id_intf.capture_inputs(
                .o_Instruction(item.Instruction),
                .o_InstructionValid(item.InstructionValid),
                .o_ProgramCounter(item.ProgramCounter),
                .o_rd_Stall(item.rd_Stall),
                .o_rd_Flush(item.rd_Flush),
                .o_valid(valid)
            );
            if (valid === 1'b1) begin
                drv_ap.write(item);
            end
            @(posedge id_intf.clk);
        end
    end
    endtask : monitor_inputs

    virtual task monitor_outputs();
    InstructionDecoder_SequenceItem item;
    logic valid;
    begin
        item = InstructionDecoder_SequenceItem::type_id::create("output_item");
        forever begin
            valid = 1'b0;
            @(posedge id_intf.clk);
            #1ns;
            id_intf.capture_outputs(
                .o_Instruction(item.id_Instruction),
                .o_InstructionValid(item.id_InstructionValid),
                .o_a_adr(item.id_a_adr),
                .o_b_adr(item.id_b_adr),
                .o_c_adr(item.id_c_adr),
                .o_Immediate(item.id_Immediate),
                .o_ProgramCounter(item.id_ProgramCounter),
                .o_Zero(item.id_Zero),
                .o_Jump(item.id_Jump),
                .o_Target(item.id_Target),
                .o_Branch(item.id_Branch),
                .o_if_Stall(item.id_if_Stall),
                .o_if_Flush(item.id_if_Flush),
                .o_valid(valid)
            );
            if (valid === 1'b1) begin
                mon_ap.write(item);
            end
        end
    end
    endtask : monitor_outputs

endclass : InstructionDecoder_Monitor
`endif // __INSTRUCTIONDECODER_MONITOR__SVH
