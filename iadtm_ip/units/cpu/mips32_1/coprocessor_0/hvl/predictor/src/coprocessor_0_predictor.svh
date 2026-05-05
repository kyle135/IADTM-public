//---------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  coprocessor_0_predictor.svh
// Description:  UVM Predictor (golden model) for coprocessor_0 verification.
//               Maintains a shadow register file and predicts cp0_rdata.
//---------------------------------------------------------------------------
`ifndef __COPROCESSOR_0_PREDICTOR__SVH
    `define __COPROCESSOR_0_PREDICTOR__SVH
class coprocessor_0_predictor extends uvm_subscriber #(coprocessor_0_sequence_item);
    typedef coprocessor_0_predictor this_type_t;
    `uvm_component_utils(coprocessor_0_predictor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_port #(coprocessor_0_sequence_item) expected_port;
    logic [31:0] shadow_regs [0:31];

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "coprocessor_0_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
        foreach (shadow_regs[i])
            shadow_regs[i] = 32'h0;
    end
    endfunction : build_phase

    virtual function void write(coprocessor_0_sequence_item t);
    coprocessor_0_sequence_item expected;
    begin
        if (!$cast(expected, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            if (t.cp0_en && t.cp0_we)
                shadow_regs[t.cp0_addr] = t.cp0_wdata;
            expected.cp0_rdata = shadow_regs[t.cp0_addr];
            expected_port.write(expected);
        end
    end
    endfunction : write

endclass : coprocessor_0_predictor
`endif // __COPROCESSOR_0_PREDICTOR__SVH
