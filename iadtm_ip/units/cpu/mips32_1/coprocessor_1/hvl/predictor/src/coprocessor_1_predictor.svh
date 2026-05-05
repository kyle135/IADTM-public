//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_1_predictor
// Description:  Pure SystemVerilog golden model for coprocessor_1. Maintains
//               shadow FPR file and FCSR register; computes expected outputs
//               for each transaction.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_1_PREDICTOR__SVH
    `define __COPROCESSOR_1_PREDICTOR__SVH
class coprocessor_1_predictor extends uvm_subscriber #(coprocessor_1_sequence_item);
    typedef coprocessor_1_predictor this_type_t;
    `uvm_component_utils(coprocessor_1_predictor);
    uvm_analysis_port #(coprocessor_1_sequence_item) expected_port;

    //-------------------------------------------------------------------------
    // Shadow State
    //-------------------------------------------------------------------------
    logic [31:0] shadow_fpr  [0:31];
    logic [31:0] shadow_fcsr;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_1_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
        foreach (shadow_fpr[i]) shadow_fpr[i] = 32'h0;
        shadow_fcsr = 32'h0;
    end
    endfunction : build_phase

    virtual function void write(coprocessor_1_sequence_item t);
    coprocessor_1_sequence_item expected;
    begin
        if (!$cast(expected, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            if (t.cp1_en && t.cp1_we) begin
                shadow_fpr[t.cp1_addr] = t.cp1_wdata;
            end
            if (t.cp1_en) begin
                expected.cp1_rdata = shadow_fpr[t.cp1_addr];
            end

            if (t.cp1_ctrl_we && (t.cp1_ctrl_addr == 5'd31)) begin
                shadow_fcsr = t.cp1_ctrl_wdata;
            end

            case (t.cp1_ctrl_addr)
                5'd0:    expected.cp1_ctrl_rdata = 32'h0000_2600;
                5'd31:   expected.cp1_ctrl_rdata = shadow_fcsr;
                default: expected.cp1_ctrl_rdata = 32'h0;
            endcase

            expected_port.write(expected);
        end
    end
    endfunction : write

endclass : coprocessor_1_predictor
`endif // __COPROCESSOR_1_PREDICTOR__SVH
