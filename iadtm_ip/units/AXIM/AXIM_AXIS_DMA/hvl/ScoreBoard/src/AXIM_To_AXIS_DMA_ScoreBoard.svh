`ifndef __AXIM_TO_AXIS_DMA_SCOREBOARD__SVH
    `define __AXIM_TO_AXIS_DMA_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2025 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  AXIM_To_AXIS_DMA_ScoreBoard
// Description:  UVM ScoreBoard for AXIM_To_AXIS_DMA testbench.
//               Receives predicted AXIS beats from Predictor via AnalysisIn
//               and actual AXIS beats from Monitor via AnalysisOut.
//               Compares data values in FIFO order.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class AXIM_To_AXIS_DMA_ScoreBoard extends uvm_scoreboard;
    typedef AXIM_To_AXIS_DMA_ScoreBoard this_type_t;
    `uvm_component_utils(AXIM_To_AXIS_DMA_ScoreBoard)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(AXIM_To_AXIS_DMA_SequenceItem, AXIM_To_AXIS_DMA_ScoreBoard) AnalysisOut;
    uvm_analysis_imp_driver  #(AXIM_To_AXIS_DMA_SequenceItem, AXIM_To_AXIS_DMA_ScoreBoard) AnalysisIn;
    AXIM_To_AXIS_DMA_SequenceItem seq_item_queue[$];
    AXIM_To_AXIS_DMA_Config       dma_cfg;

    //-------------------------------------------------------------------------
    // Statistics
    //-------------------------------------------------------------------------
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned total_beats;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "AXIM_To_AXIS_DMA_ScoreBoard", uvm_component parent);
        super.new(name, parent);
        pass_count  = 0;
        fail_count  = 0;
        total_beats = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);

        if (!uvm_config_db#(AXIM_To_AXIS_DMA_Config)::get(this, "", "dma_cfg", dma_cfg))
            `uvm_fatal("AXIM_To_AXIS_DMA_ScoreBoard", {"Configuration object must be set for ", get_full_name(), ".dma_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — Called by Predictor's expected_port
    //
    // Pushes expected AXIS beat items to the front of the queue.
    //-------------------------------------------------------------------------
    virtual function void write_driver(input AXIM_To_AXIS_DMA_SequenceItem input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — Called by Monitor's mon_ap (actual DUT AXIS output)
    //
    // Pops the oldest expected beat and compares data against actual.
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input AXIM_To_AXIS_DMA_SequenceItem output_item);
        AXIM_To_AXIS_DMA_SequenceItem expected_item;
    begin
        total_beats++;

        if (seq_item_queue.size() == 0) begin
            `uvm_error("AXIM_To_AXIS_DMA_ScoreBoard",
                $sformatf("Beat[%0d]: No predicted item in queue! actual_data=0x%016X",
                    output_item.beat_index, output_item.data))
            fail_count++;
            return;
        end

        expected_item = seq_item_queue.pop_back();

        if (output_item.data !== expected_item.data) begin
            `uvm_error("AXIM_To_AXIS_DMA_ScoreBoard",
                $sformatf("Beat[%0d]: MISMATCH — expected=0x%016X, actual=0x%016X",
                    output_item.beat_index, expected_item.data, output_item.data))
            fail_count++;
        end else begin
            `uvm_info("AXIM_To_AXIS_DMA_ScoreBoard",
                $sformatf("Beat[%0d]: PASS (data=0x%016X)",
                    output_item.beat_index, output_item.data), UVM_HIGH)
            pass_count++;
        end
    end
    endfunction : write_monitor

    //-------------------------------------------------------------------------
    // check_phase — Verify no unmatched items remain in the queue
    //-------------------------------------------------------------------------
    virtual function void check_phase(uvm_phase phase);
        if (seq_item_queue.size() != 0) begin
            `uvm_error("AXIM_To_AXIS_DMA_ScoreBoard",
                $sformatf("%0d expected beats remaining in queue — DUT produced fewer beats than predicted!",
                    seq_item_queue.size()))
            fail_count += seq_item_queue.size();
        end
    endfunction : check_phase

    //-------------------------------------------------------------------------
    // report_phase — Print summary statistics
    //-------------------------------------------------------------------------
    virtual function void report_phase(uvm_phase phase);
        `uvm_info(get_type_name(), $sformatf(
            "\n.----------------------------------------------.\n" ,
              "| AXIM_To_AXIS_DMA ScoreBoard Summary          |\n" ,
              ":----------------------------------------------:\n" ,
              "| Total Beats: %5d                           |\n"  ,  total_beats,
              "| Pass       : %5d                           |\n"  ,  pass_count,
              "| Fail       : %5d                           |\n"  ,  fail_count,
              "'----------------------------------------------'\n"),
            UVM_LOW)
    endfunction : report_phase

endclass : AXIM_To_AXIS_DMA_ScoreBoard
`endif // __AXIM_TO_AXIS_DMA_SCOREBOARD__SVH
