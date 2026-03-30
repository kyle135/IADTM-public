`ifndef __FIFOTOBRAMSCOREBOARD__SVH
    `define __FIFOTOBRAMSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for fifo_to_bram. Captures data entering the
//              DUT through the FIFO monitor (write_wr) and data leaving
//              through the BRAM monitor (write_rd). Verifies:
//              1) Data integrity — BRAM wdata matches FIFO rdata (FIFO order)
//              2) Address sequencing — BRAM addresses increment from 0
//              Includes a covergroup for basic data-path coverage.
//-----------------------------------------------------------------------------

`uvm_analysis_imp_decl(_wr)
`uvm_analysis_imp_decl(_rd)

class fifo_to_bram_score_board extends uvm_scoreboard;
    typedef fifo_to_bram_score_board this_type_t;
    `uvm_component_utils(fifo_to_bram_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    fifo_to_bram_config                                      cfg;
    uvm_analysis_imp_wr #(fifo_to_bram_write_sequence_item,
                           fifo_to_bram_score_board)          wr_export;
    uvm_analysis_imp_rd #(fifo_to_bram_read_sequence_item,
                           fifo_to_bram_score_board)          rd_export;

    // Reference queue — expected data in FIFO order
    fifo_to_bram_write_sequence_item                           ref_queue[$];

    int  pass_count;
    int  fail_count;
    int  expected_addr;

    //-------------------------------------------------------------------------
    // Coverage
    //-------------------------------------------------------------------------
    covergroup fifo_to_bram_cg;
        data_cp: coverpoint ref_queue.size() {
            bins empty         = {0};
            bins one_to_four   = {[1:4]};
            bins five_to_eight = {[5:8]};
            bins deeper        = {[9:$]};
        }
    endgroup : fifo_to_bram_cg

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "fifo_to_bram_score_board", uvm_component parent);
        super.new(name, parent);
        wr_export     = new("wr_export", this);
        rd_export     = new("rd_export", this);
        pass_count    = 0;
        fail_count    = 0;
        expected_addr = 0;
        fifo_to_bram_cg = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(fifo_to_bram_config)::get(this, "", "fifo_to_bram_config", cfg))
            `uvm_fatal("fifo_to_bram_score_board", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Write (FIFO side) — push expected data
    //-------------------------------------------------------------------------
    function void write_wr(fifo_to_bram_write_sequence_item item);
        ref_queue.push_back(item);
        fifo_to_bram_cg.sample();
        `uvm_info("fifo_to_bram_score_board",
            $sformatf("[WR] Enqueued rdata=0x%08h (queue depth=%0d)", item.rdata, ref_queue.size()), UVM_HIGH)
    endfunction : write_wr

    //-------------------------------------------------------------------------
    // Read (BRAM side) — compare actual output
    //-------------------------------------------------------------------------
    function void write_rd(fifo_to_bram_read_sequence_item item);
        fifo_to_bram_write_sequence_item expected;

        if (ref_queue.size() == 0) begin
            `uvm_error("fifo_to_bram_score_board",
                $sformatf("BRAM write received but reference queue is empty! addr=0x%08h wdata=0x%08h",
                    item.bram_addr, item.bram_wdata))
            fail_count++;
            return;
        end

        expected = ref_queue.pop_front();

        // Data integrity check
        if (item.bram_wdata !== expected.rdata) begin
            `uvm_error("fifo_to_bram_score_board",
                $sformatf("DATA MISMATCH: expected=0x%08h actual=0x%08h addr=0x%08h",
                    expected.rdata, item.bram_wdata, item.bram_addr))
            fail_count++;
        end else begin
            `uvm_info("fifo_to_bram_score_board",
                $sformatf("[RD] MATCH: addr=0x%08h data=0x%08h", item.bram_addr, item.bram_wdata), UVM_HIGH)
            pass_count++;
        end

        // Address sequencing check
        if (item.bram_addr !== expected_addr) begin
            `uvm_error("fifo_to_bram_score_board",
                $sformatf("ADDRESS MISMATCH: expected=0x%08h actual=0x%08h",
                    expected_addr, item.bram_addr))
            fail_count++;
        end
        expected_addr++;

        fifo_to_bram_cg.sample();
    endfunction : write_rd

    //-------------------------------------------------------------------------
    // Report Phase
    //-------------------------------------------------------------------------
    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info("fifo_to_bram_score_board",
            $sformatf("\n========================================\n  fifo_to_bram Scoreboard Summary\n  PASSED : %0d\n  FAILED : %0d\n  PENDING: %0d\n========================================",
                pass_count, fail_count, ref_queue.size()), UVM_LOW)
        if (fail_count > 0 || ref_queue.size() > 0)
            `uvm_error("fifo_to_bram_score_board", "TEST FAILED — mismatches or unverified data remain.")
        else
            `uvm_info("fifo_to_bram_score_board", "TEST PASSED — all data verified.", UVM_LOW)
    endfunction : report_phase

endclass : fifo_to_bram_score_board
`endif // __FIFOTOBRAMSCOREBOARD__SVH
