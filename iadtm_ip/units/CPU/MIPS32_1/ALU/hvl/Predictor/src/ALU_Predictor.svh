//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     ALU_Predictor
// Description:     UVM Predictor for ALU
// This is a verification component that represents a "golden" model of all or part of the DUT
// functionality.
//---------------------------------------------------------------------------------------
`ifndef __ALU_PREDICTOR__SVH
    `define __ALU_PREDICTOR__SVH
class ALU_Predictor extends uvm_subscriber #(ALU_SequenceItem);
    typedef ALU_Predictor this_type_t;
    `uvm_component_utils(ALU_Predictor);
    uvm_analysis_port #(ALU_SequenceItem) expected_port;
    


    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    // Class constructor
    function new(string name="ALU_Predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new    

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    // A uvm_subscriber has a built in analysis_export which provides access to
    // the write method, which derived subscribers must implement. Here we 
    // implement the write.
    virtual function void write(ALU_SequenceItem t);
    // Local Variables
    ALU_SequenceItem item;
    int GPR_a_result;
    int GPR_b_result;
    int GPR_c_result;
    int SPR_h_result;
    int SPR_l_result;
    shortint SPR_o_result;
    shortint SPR_z_result;
    int c_alu_result;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end
        else begin
            c_alu_result = c_alu(
                item.Instruction,
                item.ProgramCounter,
                item.GPR_a,
                item.GPR_b,
                item.GPR_c,
                item.SPR_h,
                item.SPR_l,
                GPR_a_result,
                GPR_b_result,
                GPR_c_result,
                SPR_h_result,
                SPR_l_result,
                SPR_o_result,
                SPR_z_result);
            if (c_alu_result == -1)
                $display("ERROR: Partial Instruction Match.");
            else if (c_alu_result == 1)
                $display("ERROR: No Instruction Match");

        item.GPR_a = GPR_a_result;
        item.GPR_b = GPR_b_result;
        item.GPR_c = GPR_c_result;
        item.SPR_h = SPR_h_result;
        item.SPR_l = SPR_l_result;
        item.SPR_o = SPR_o_result;
        item.SPR_z = SPR_z_result;
        expected_port.write(item);
        end
    end
    endfunction : write

endclass : ALU_Predictor
`endif // __ALU_PREDICTOR__SVH
