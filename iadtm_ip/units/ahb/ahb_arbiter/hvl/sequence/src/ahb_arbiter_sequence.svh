//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description:  UVM sequences for ahb_arbiter.
//-----------------------------------------------------------------------------
`ifndef __AHB_ARBITER_SEQUENCE__SVH
`define __AHB_ARBITER_SEQUENCE__SVH

class ahb_arbiter_base_sequence extends uvm_sequence #(ahb_arbiter_seq_item);
    `uvm_object_utils(ahb_arbiter_base_sequence)

    int unsigned num_transfers = 32;

    function new(string name = "ahb_arbiter_base_sequence");
        super.new(name);
    endfunction : new

    virtual task body();
        ahb_arbiter_seq_item req;
        repeat (num_transfers) begin
            req = ahb_arbiter_seq_item::type_id::create("req");
            start_item(req);
            if (!req.randomize())
                `uvm_fatal(get_type_name(), "Randomization failed in base sequence")
            finish_item(req);
        end
    endtask : body
endclass : ahb_arbiter_base_sequence

// Biases towards many simultaneous requesters to stress arbitration fairness.
class ahb_arbiter_fairness_sequence extends ahb_arbiter_base_sequence;
    `uvm_object_utils(ahb_arbiter_fairness_sequence)

    function new(string name = "ahb_arbiter_fairness_sequence");
        super.new(name);
        num_transfers = 128;
    endfunction : new

    virtual task body();
        ahb_arbiter_seq_item req;
        int m0;
        int m1;
        repeat (num_transfers) begin
            req = ahb_arbiter_seq_item::type_id::create("req");
            start_item(req);
            if (!req.randomize() with {
                slave_wait inside {[0:2]};
            })
                `uvm_fatal(get_type_name(), "Randomization failed in fairness sequence")

            // Keep at least two active masters to stress rotation fairness.
            if ($countones(req.m_active) < 2) begin
                m0 = $urandom_range(0, AHB_ARB_N-1);
                m1 = $urandom_range(0, AHB_ARB_N-1);
                while (m1 == m0)
                    m1 = $urandom_range(0, AHB_ARB_N-1);
                req.m_active[m0] = 1'b1;
                req.m_active[m1] = 1'b1;
            end
            finish_item(req);
        end
    endtask : body
endclass : ahb_arbiter_fairness_sequence

// Focuses on wait-state behavior and holding grants while slave stalls.
class ahb_arbiter_backpressure_sequence extends ahb_arbiter_base_sequence;
    `uvm_object_utils(ahb_arbiter_backpressure_sequence)

    function new(string name = "ahb_arbiter_backpressure_sequence");
        super.new(name);
        num_transfers = 64;
    endfunction : new

    virtual task body();
        ahb_arbiter_seq_item req;
        repeat (num_transfers) begin
            req = ahb_arbiter_seq_item::type_id::create("req");
            start_item(req);
            if (!req.randomize() with {
                slave_wait inside {[2:7]};
                m_active != '0;
            })
                `uvm_fatal(get_type_name(), "Randomization failed in backpressure sequence")
            finish_item(req);
        end
    endtask : body
endclass : ahb_arbiter_backpressure_sequence

`endif // __AHB_ARBITER_SEQUENCE__SVH
