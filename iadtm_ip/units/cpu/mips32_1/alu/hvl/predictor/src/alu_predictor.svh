//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:     alu_predictor
// Description:     UVM Predictor for alu
// This is a verification component that represents a "golden" model of all or part of the DUT
// functionality.
//---------------------------------------------------------------------------------------
`ifndef __ALU_PREDICTOR__SVH
    `define __ALU_PREDICTOR__SVH
class alu_predictor extends uvm_subscriber #(alu_sequence_item);
    typedef alu_predictor this_type_t;
    `uvm_component_utils(alu_predictor);
    uvm_analysis_port #(alu_sequence_item) expected_port;
    


    //-------------------------------------------------------------------------
    // Class Methods
    //------------------------------------------------------------------------- 
    // Class constructor
    function new(string name="alu_predictor", uvm_component parent = null);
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
    virtual function void write(alu_sequence_item t);
    // Local Variables
    alu_sequence_item item;
    int gpr_a_result;
    int gpr_b_result;
    int gpr_c_result;
    int SPR_h_result;
    int SPR_l_result;
    int SPR_o_result;
    int SPR_z_result;
    int write_enables;
    int c_alu_result;
    logic [5:0] OpCode;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end
        else begin
            c_alu_result = c_alu(
                item.instruction,
                item.program_counter,
                item.gpr_a,
                item.gpr_b,
                item.gpr_c,
                item.SPR_h,
                item.SPR_l,
                gpr_a_result,
                gpr_b_result,
                gpr_c_result,
                SPR_h_result,
                SPR_l_result,
                SPR_o_result,
                SPR_z_result,
                write_enables);
            if (c_alu_result != 0)
                `uvm_warning("alu_predictor", $sformatf("Not an alu instruction: %08h", item.instruction))

            //---------------------------------------------------------------------
            // Map the model's results to the alu's registered outputs. A GPR write
            // (I-type results to rt as well) appears on ex_c at the write address
            // instruction_decoder gives (rd for SPECIAL, SPECIAL2 and SPECIAL3 BSHFL, rt for
            // I-type, EXT and INS);
            // Hi and Lo writes appear on ex_h and ex_l. Outputs that are not written
            // carry the inputs through, and ex_c_adr is 0, as alu.sv drives them.
            //---------------------------------------------------------------------
            OpCode = item.instruction[31:26];

            item.ex_c_val = write_enables[0];
            item.ex_c_dat = write_enables[0] ? gpr_c_result : item.gpr_c;
            item.ex_c_adr = !write_enables[0]                        ? '0 :
                            (OpCode inside {SPECIAL_OP, SPECIAL2_OP}) ? item.instruction[15:11] :
                            ((OpCode == SPECIAL3_OP) && (item.instruction[5:0] == BSHFL_FUNC))
                                                                      ? item.instruction[15:11] :
                                                                        item.instruction[20:16];
            item.ex_h_val = write_enables[1];
            item.ex_h_dat = write_enables[1] ? SPR_h_result : item.SPR_h;
            item.ex_l_val = write_enables[2];
            item.ex_l_dat = write_enables[2] ? SPR_l_result : item.SPR_l;
            item.ex_o_val = SPR_o_result[0];
            item.ex_z_val = SPR_z_result[0];

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : alu_predictor
`endif // __ALU_PREDICTOR__SVH
