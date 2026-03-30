`ifndef __SHIFTROTATESCOREBOARD__SVH
    `define __SHIFTROTATESCOREBOARD__SVH
// ╔══════════════════════════════════════════════════════════════════════════════╗
// ║ Module Name : shift_rotate_score_board                                         ║
// ║ Description : UVM scoreboard for the shift_rotate testbench. Receives        ║
// ║               stimulus from the driver (via AnalysisIn) and DUT results     ║
// ║               from the monitor (via AnalysisOut). For each transaction it:  ║
// ║                 1. Computes the expected shift/rotate result.                ║
// ║                 2. Compares against the DUT output.                         ║
// ║                 3. Tracks pass/fail counts.                                 ║
// ║                 4. Samples a functional covergroup.                         ║
// ║ Designer    : Kyle D. Gilsdorf                                              ║
// ╚══════════════════════════════════════════════════════════════════════════════╝
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_out)

class shift_rotate_score_board extends uvm_scoreboard;
    typedef shift_rotate_score_board this_type_t;
    `uvm_component_utils(shift_rotate_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_out #(shift_rotate_sequence_item, shift_rotate_score_board) AnalysisOut;
    uvm_analysis_imp     #(shift_rotate_sequence_item, shift_rotate_score_board) AnalysisIn;
    shift_rotate_sequence_item seq_item_queue[$];
    shift_rotate_config       cfg;

    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned total_tests;

    // ── Functional Coverage ─────────────────────────────────────
    logic [1:0] cov_shift_type;
    logic       cov_shift_direction;
    logic [4:0] cov_shift_amount;

    covergroup shiftrotate_cg;
        cp_type: coverpoint cov_shift_type {
            bins logical    = {2'b00};
            bins arithmetic = {2'b01};
            bins circular   = {2'b10};
        }
        cp_dir: coverpoint cov_shift_direction {
            bins left  = {1'b0};
            bins right = {1'b1};
        }
        cp_amt: coverpoint cov_shift_amount {
            bins zero       = {0};
            bins low        = {[1:7]};
            bins mid_low    = {[8:15]};
            bins mid_high   = {[16:23]};
            bins high       = {[24:30]};
            bins max        = {31};
        }
        cross_type_dir:     cross cp_type, cp_dir;
        cross_type_dir_amt: cross cp_type, cp_dir, cp_amt;
    endgroup : shiftrotate_cg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        AnalysisOut  = new("AnalysisOut", this);
        AnalysisIn   = new("AnalysisIn",  this);
        shiftrotate_cg = new();
        pass_count   = 0;
        fail_count   = 0;
        total_tests  = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(shift_rotate_config)::get(this, "", "shift_rotate_config", cfg))
            `uvm_fatal("shift_rotate_score_board", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Analysis Port Callbacks
    //-------------------------------------------------------------------------
    // Called by the driver's analysis port — queue the stimulus item.
    virtual function void write(input shift_rotate_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write

    // Called by the monitor's analysis port — compare DUT output.
    virtual function void write_out(input shift_rotate_sequence_item output_item);
        shift_rotate_sequence_item in_item;
        bit [31:0] c_exp;

        if (seq_item_queue.size() == 0) begin
            `uvm_error("shift_rotate_score_board", "Monitor fired but no stimulus queued")
            return;
        end

        in_item = seq_item_queue.pop_back();
        total_tests++;

        // ── Coverage ────────────────────────────────────────────
        cov_shift_type      = in_item.shift_type;
        cov_shift_direction = in_item.shift_direction;
        cov_shift_amount    = in_item.shift_amount;
        shiftrotate_cg.sample();

        // ── Compute expected result ─────────────────────────────
        case (in_item.shift_type)
            2'b00: begin // Logical
                if (in_item.shift_direction == 1'b0)
                    c_exp = in_item.a << in_item.shift_amount;
                else
                    c_exp = in_item.a >> in_item.shift_amount;
            end
            2'b01: begin // Arithmetic
                if (in_item.shift_direction == 1'b0)
                    c_exp = in_item.a << in_item.shift_amount;
                else
                    c_exp = $signed(in_item.a) >>> in_item.shift_amount;
            end
            2'b10: begin // Circular (rotate)
                if (in_item.shift_direction == 1'b0)
                    c_exp = (in_item.a << in_item.shift_amount) | (in_item.a >> (32 - in_item.shift_amount));
                else
                    c_exp = (in_item.a >> in_item.shift_amount) | (in_item.a << (32 - in_item.shift_amount));
            end
            default: c_exp = 'x;
        endcase

        // ── compare ─────────────────────────────────────────────
        if (output_item.c !== c_exp) begin
            fail_count++;
            `uvm_error("SCOREBOARD", $sformatf(
                "FAILED: a=0x%08x dir=%0b amt=%0d type=%02b -> c_act=0x%08x (exp 0x%08x)",
                in_item.a, in_item.shift_direction, in_item.shift_amount,
                in_item.shift_type, output_item.c, c_exp))
        end else begin
            pass_count++;
            `uvm_info("SCOREBOARD", $sformatf(
                "PASSED: a=0x%08x dir=%0b amt=%0d type=%02b -> c=0x%08x",
                in_item.a, in_item.shift_direction, in_item.shift_amount,
                in_item.shift_type, output_item.c), UVM_HIGH)
        end
    endfunction : write_out

    //-------------------------------------------------------------------------
    // Report Phase — print summary
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        string result;
        super.report_phase(phase);

        result = (fail_count == 0) ? "ALL PASSED" : "FAILURES DETECTED";

        `uvm_info("SCOREBOARD", $sformatf(
            "\n============================================================\n SHIFTROTATE VERIFICATION SUMMARY  (total vectors: %0d)\n============================================================\n  Result: %s  (%0d passed, %0d failed)\n============================================================",
            total_tests, result, pass_count, fail_count), UVM_LOW)
    endfunction : report_phase

endclass : shift_rotate_score_board
`endif // __SHIFTROTATESCOREBOARD__SVH
