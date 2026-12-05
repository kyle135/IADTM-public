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

    // One call per clock (the monitor's input sample). The reads are combinational, so
    // the expected outputs come from the state before this cycle's writes, which then
    // take effect at the next edge, as in the RTL:
    //   MTC1  cp1_en && cp1_we           FPR[cp1_addr] <= cp1_wdata
    //   CTC1  cp1_ctrl_we, addr 31       FCSR <= cp1_ctrl_wdata (cp1_en not needed)
    //         any other address          ignored (FIR is read-only)
    //   MFC1  cp1_rdata      = FPR[cp1_addr]        (every cycle, whatever cp1_en)
    //   CFC1  cp1_ctrl_rdata = FIR / FCSR / 0 by cp1_ctrl_addr
    // With no FP arithmetic issued: ready 1, usable 1, hold 0, fp_except 0, and
    // FCC[7:0] = {FCSR[31:25], FCSR[23]}.
    virtual function void write(coprocessor_1_sequence_item t);
    coprocessor_1_sequence_item expected;
    begin
        if (!$cast(expected, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            expected.cp1_rdata     = shadow_fpr[t.cp1_addr];
            case (t.cp1_ctrl_addr)
                5'd0:    expected.cp1_ctrl_rdata = coprocessor_1_hdl_pkg::CP1_FIR_VALUE;
                5'd31:   expected.cp1_ctrl_rdata = shadow_fcsr;
                default: expected.cp1_ctrl_rdata = 32'h0;
            endcase
            expected.cp1_ready     = 1'b1;
            expected.cp1_usable    = 1'b1;
            expected.cp1_hold      = 1'b0;
            expected.cp1_fp_except = 1'b0;
            expected.cp1_fcc       = {shadow_fcsr[31:25], shadow_fcsr[23]};

            if (t.cp1_en && t.cp1_we)
                shadow_fpr[t.cp1_addr] = t.cp1_wdata;
            if (t.cp1_ctrl_we && (t.cp1_ctrl_addr == 5'd31))
                shadow_fcsr = t.cp1_ctrl_wdata;

            expected_port.write(expected);
        end
    end
    endfunction : write

endclass : coprocessor_1_predictor
`endif // __COPROCESSOR_1_PREDICTOR__SVH
