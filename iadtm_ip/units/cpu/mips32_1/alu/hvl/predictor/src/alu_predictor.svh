//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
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
    shortint SPR_o_result;
    shortint SPR_z_result;
    int c_alu_result;
    logic [5:0] OpCode;
    logic [5:0] FuncCode;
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
                SPR_z_result);
            if (c_alu_result == -1)
                `uvm_warning("alu_predictor", "Partial instruction Match from C model.")
            else if (c_alu_result == 1)
                `uvm_warning("alu_predictor", "No instruction Match from C model.")

            //---------------------------------------------------------------------
            // Map C model results to alu top-level outputs.
            // The alu routes sub-block gpr_c_dat/val → ex_c_dat/val,
            // gpr_h_dat/val → ex_h_dat/val, gpr_l_dat/val → ex_l_dat/val.
            // For R-type ops: result goes to gpr_c → ex_c.
            // For I-type ops: sub-block puts result in gpr_b (not routed out).
            // For Mul/Div:    results go to h/l → ex_h/ex_l.
            //---------------------------------------------------------------------
            OpCode   = item.instruction[31:26];
            FuncCode = item.instruction[5:0];

            // Defaults: no output asserted, passthrough values
            item.ex_c_val = 1'b0;
            item.ex_c_dat = item.gpr_c;
            item.ex_c_adr = '0;
            item.ex_h_val = 1'b0;
            item.ex_h_dat = item.SPR_h;
            item.ex_l_val = 1'b0;
            item.ex_l_dat = item.SPR_l;
            item.ex_o_val = SPR_o_result[0];
            item.ex_z_val = SPR_z_result[0];

            case (OpCode)
                SPECIAL_OP: begin
                    case (FuncCode)
                        // R-type alu ops → result in gpr_c
                        ADD_FUNC, ADDU_FUNC, AND_FUNC, NOR_FUNC, OR_FUNC, XOR_FUNC,
                        SLT_FUNC, SLTU_FUNC, SUB_FUNC, SUBU_FUNC,
                        SLL_FUNC, SRL_FUNC, SRA_FUNC, SLLV_FUNC, SRLV_FUNC, SRAV_FUNC: begin
                            item.ex_c_val = 1'b1;
                            item.ex_c_dat = gpr_c_result;
                            item.ex_c_adr = item.instruction[15:11];
                        end
                        // multiply/divide → result in h/l
                        DIV_FUNC, DIVU_FUNC, MULT_FUNC, MULTU_FUNC: begin
                            item.ex_h_val = 1'b1;
                            item.ex_h_dat = SPR_h_result;
                            item.ex_l_val = 1'b1;
                            item.ex_l_dat = SPR_l_result;
                        end
                        default: begin
                            // Unknown SPECIAL function
                        end
                    endcase
                end
                SPECIAL2_OP: begin
                    case (FuncCode)
                        // CLO/CLZ/MUL → result in gpr_c
                        CLO_FUNC, CLZ_FUNC, MUL_FUNC: begin
                            item.ex_c_val = 1'b1;
                            item.ex_c_dat = gpr_c_result;
                            item.ex_c_adr = item.instruction[15:11];
                        end
                        // MADD/MADDU/MSUB/MSUBU → result in h/l
                        MADD_FUNC, MADDU_FUNC, MSUB_FUNC, MSUBU_FUNC: begin
                            item.ex_h_val = 1'b1;
                            item.ex_h_dat = SPR_h_result;
                            item.ex_l_val = 1'b1;
                            item.ex_l_dat = SPR_l_result;
                        end
                        default: begin
                            // Unknown SPECIAL2 function
                        end
                    endcase
                end
                // I-type instructions (ADDI, ADDIU, ANDI, ORI, SLTI, SLTIU, XORI):
                // Sub-blocks route result to gpr_b which alu.sv does NOT output.
                // So ex_c_val stays 0 — no register write at alu output.
                default: begin
                    // No ex_c/h/l output asserted for I-type
                end
            endcase

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : alu_predictor
`endif // __ALU_PREDICTOR__SVH
