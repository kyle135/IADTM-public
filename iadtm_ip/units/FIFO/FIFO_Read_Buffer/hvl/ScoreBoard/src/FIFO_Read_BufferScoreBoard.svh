`ifndef __FIFO_READ_BUFFERSCOREBOARD__SVH
    `define __FIFO_READ_BUFFERSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the FIFO_Read_Buffer. Maintains an internal
//              reference queue: FIFO writes push data, buffered reads pop and
//              compare. Includes functional coverage for data boundary
//              conditions and buffer occupancy states.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_wr)
`uvm_analysis_imp_decl(_rd)
class FIFO_Read_BufferScoreBoard extends uvm_scoreboard;
    typedef FIFO_Read_BufferScoreBoard this_type_t;
    `uvm_component_utils(FIFO_Read_BufferScoreBoard)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    FIFO_Read_BufferConfig cfg;
    uvm_analysis_imp_wr #(FIFO_Read_BufferWriteSequenceItem, FIFO_Read_BufferScoreBoard) wr_imp;
    uvm_analysis_imp_rd #(FIFO_Read_BufferReadSequenceItem,  FIFO_Read_BufferScoreBoard) rd_imp;

    // Reference model queue
    bit [31:0] ref_queue[$];

    // Counters
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned write_count;
    int unsigned read_count;
    int unsigned max_occupancy;

    // Coverage sampling variables
    bit [31:0]   cov_wdat;
    int unsigned cov_occupancy;
    bit          cov_full;
    bit          cov_empty;

    // Functional Coverage
    covergroup fifo_read_buffer_coverage;
        cp_wdat_boundary: coverpoint cov_wdat {
            bins zero      = {32'h0000_0000};
            bins all_ones  = {32'hFFFF_FFFF};
            bins alt_10    = {32'hAAAA_AAAA};
            bins alt_01    = {32'h5555_5555};
            bins msb_only  = {32'h8000_0000};
            bins lsb_only  = {32'h0000_0001};
            bins others    = default;
        }
        cp_occupancy: coverpoint cov_occupancy {
            bins empty_bin     = {0};
            bins low           = {[1:3]};
            bins mid           = {[4:12]};
            bins high          = {[13:15]};
            bins full_bin      = {16};
        }
        cp_full:  coverpoint cov_full;
        cp_empty: coverpoint cov_empty;
    endgroup : fifo_read_buffer_coverage

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        fifo_read_buffer_coverage = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        wr_imp = new("wr_imp", this);
        rd_imp = new("rd_imp", this);
        if (!uvm_config_db#(FIFO_Read_BufferConfig)::get(this, "", "FIFO_Read_BufferConfig", cfg))
            `uvm_fatal(get_name(), "Failed to get FIFO_Read_BufferConfig from config_db")
        pass_count    = 0;
        fail_count    = 0;
        write_count   = 0;
        read_count    = 0;
        max_occupancy = 0;
    endfunction : build_phase

    // Receive write data from write monitor
    function void write_wr(FIFO_Read_BufferWriteSequenceItem item);
        write_count++;
        ref_queue.push_back(item.wdat);

        // Sample coverage
        cov_wdat      = item.wdat;
        cov_occupancy = ref_queue.size();
        cov_full      = (ref_queue.size() >= (cfg.FIFO_DEPTH + cfg.BUFFER_DEPTH));
        cov_empty     = (ref_queue.size() == 0);
        fifo_read_buffer_coverage.sample();

        if (ref_queue.size() > max_occupancy)
            max_occupancy = ref_queue.size();

        `uvm_info(get_name(), $sformatf("WRITE[%0d]: wdat=0x%08h, queue_depth=%0d",
            write_count, item.wdat, ref_queue.size()), UVM_HIGH)
    endfunction : write_wr

    // Receive read data from read monitor
    function void write_rd(FIFO_Read_BufferReadSequenceItem item);
        bit [31:0] expected;
        read_count++;

        if (ref_queue.size() == 0) begin
            `uvm_error(get_name(), $sformatf(
                "READ[%0d]: rdat=0x%08h but reference queue is EMPTY!",
                read_count, item.rdat))
            fail_count++;
        end else begin
            expected = ref_queue.pop_front();

            // Sample coverage
            cov_occupancy = ref_queue.size();
            cov_full      = (ref_queue.size() >= (cfg.FIFO_DEPTH + cfg.BUFFER_DEPTH));
            cov_empty     = (ref_queue.size() == 0);
            fifo_read_buffer_coverage.sample();

            if (item.rdat !== expected) begin
                `uvm_error(get_name(), $sformatf(
                    "READ[%0d]: MISMATCH rdat=0x%08h expected=0x%08h (queue_depth=%0d)",
                    read_count, item.rdat, expected, ref_queue.size()))
                fail_count++;
            end else begin
                `uvm_info(get_name(), $sformatf(
                    "READ[%0d]: PASS rdat=0x%08h (queue_depth=%0d)",
                    read_count, item.rdat, ref_queue.size()), UVM_HIGH)
                pass_count++;
            end
        end
    endfunction : write_rd

    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        `uvm_info(get_name(), "        FIFO_Read_Buffer SCOREBOARD SUMMARY                 ", UVM_LOW)
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Total Writes:    %0d", write_count),          UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Total Reads:     %0d", read_count),           UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Max Occupancy:   %0d", max_occupancy),        UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Remaining:       %0d", ref_queue.size()),     UVM_LOW)
        `uvm_info(get_name(), $sformatf("  PASS:            %0d", pass_count),           UVM_LOW)
        `uvm_info(get_name(), $sformatf("  FAIL:            %0d", fail_count),           UVM_LOW)
        `uvm_info(get_name(), $sformatf("  TOTAL COMPARED:  %0d", pass_count + fail_count), UVM_LOW)
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        if (fail_count > 0)
            `uvm_error(get_name(), $sformatf("TEST FAILED with %0d errors", fail_count))
        else if (ref_queue.size() > 0)
            `uvm_warning(get_name(), $sformatf("TEST INCOMPLETE: %0d items remain unread", ref_queue.size()))
        else
            `uvm_info(get_name(), "TEST PASSED", UVM_LOW)
    endfunction : report_phase

endclass : FIFO_Read_BufferScoreBoard
`endif // __FIFO_READ_BUFFERSCOREBOARD__SVH
