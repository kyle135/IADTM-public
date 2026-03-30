//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_score_board
// Description:  UVM ScoreBoard. Receives predicted items from Predictor via
//               AnalysisIn and actual items from Monitor via AnalysisOut.
//               For writes: verifies no slave error.
//               For reads: compares expected rdata vs actual rdata.
//-----------------------------------------------------------------------------
`ifndef __APBMEMORYINTERFACE_SCOREBOARD__SVH
    `define __APBMEMORYINTERFACE_SCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Scoreboard
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_monitor)
`uvm_analysis_imp_decl(_driver)
class apb_memory_interface_score_board extends uvm_scoreboard;
    typedef apb_memory_interface_score_board this_type_t;
    `uvm_component_utils(apb_memory_interface_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    uvm_analysis_imp_monitor #(apb_memory_interface_sequence_item, apb_memory_interface_score_board) AnalysisOut;
    uvm_analysis_imp_driver  #(apb_memory_interface_sequence_item, apb_memory_interface_score_board) AnalysisIn;
    apb_memory_interface_sequence_item seq_item_queue[$];
    apb_memory_interface_config       apb_cfg;

    //-------------------------------------------------------------------------
    // Statistics
    //-------------------------------------------------------------------------
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned write_count;
    int unsigned read_count;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        pass_count  = 0;
        fail_count  = 0;
        write_count = 0;
        read_count  = 0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        AnalysisOut = new("AnalysisOut", this);
        AnalysisIn  = new("AnalysisIn",  this);

        if (!uvm_config_db#(apb_memory_interface_config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("apb_memory_interface_score_board", {"Configuration object must be set for ", get_full_name(), ".apb_cfg"});
    endfunction : build_phase

    function void connect_phase(uvm_phase phase);
    begin
        super.connect_phase(phase);
    end
    endfunction : connect_phase

    //-------------------------------------------------------------------------
    // write_driver — called by Predictor's expected_port
    //-------------------------------------------------------------------------
    virtual function void write_driver(input apb_memory_interface_sequence_item input_item);
        seq_item_queue.push_front(input_item);
    endfunction : write_driver

    //-------------------------------------------------------------------------
    // write_monitor — called by Monitor's mon_ap (actual DUT outputs)
    //
    // Pops the oldest predicted item and compares against actual.
    // For reads: compares rdata.
    // For writes: verifies slverr = 0.
    //-------------------------------------------------------------------------
    virtual function void write_monitor(input apb_memory_interface_sequence_item output_item);
        apb_memory_interface_sequence_item expected_item;
    begin
        if (seq_item_queue.size() == 0) begin
            `uvm_error("apb_memory_interface_score_board", "No predicted item in queue to compare!")
            fail_count++;
            return;
        end

        expected_item = seq_item_queue.pop_back();

        if (output_item.write) begin
            //─── Write Transaction ───────────────────────────
            write_count++;
            if (output_item.slverr !== expected_item.slverr) begin
                `uvm_error("apb_memory_interface_score_board",
                    $sformatf("WRITE @ 0x%03X: slverr mismatch — expected=%0b, actual=%0b",
                        output_item.addr, expected_item.slverr, output_item.slverr))
                fail_count++;
            end else begin
                `uvm_info("apb_memory_interface_score_board",
                    $sformatf("WRITE @ 0x%03X: PASS (wdata=0x%08X, strb=0x%01X)",
                        output_item.addr, output_item.wdata, output_item.strb), UVM_HIGH)
                pass_count++;
            end
        end else begin
            //─── Read Transaction ────────────────────────────
            read_count++;
            if (output_item.rdata !== expected_item.rdata || output_item.slverr !== expected_item.slverr) begin
                `uvm_error("apb_memory_interface_score_board",
                    $sformatf("READ  @ 0x%03X: MISMATCH — expected rdata=0x%08X slverr=%0b, actual rdata=0x%08X slverr=%0b",
                        output_item.addr, expected_item.rdata, expected_item.slverr,
                        output_item.rdata, output_item.slverr))
                `uvm_info("expected", expected_item.convert2string(), UVM_LOW)
                `uvm_info("actual",   output_item.convert2string(),  UVM_LOW)
                fail_count++;
            end else begin
                `uvm_info("apb_memory_interface_score_board",
                    $sformatf("READ  @ 0x%03X: PASS (rdata=0x%08X)",
                        output_item.addr, output_item.rdata), UVM_HIGH)
                pass_count++;
            end
        end
    end
    endfunction : write_monitor

    virtual function void report_phase(uvm_phase phase);
        `uvm_info(get_type_name(), $sformatf(
            "\n.----------------------------------------------.\n" ,
              "| apb_memory_interface Scoreboard Summary        |\n" ,
              ":----------------------------------------------:\n" ,
              "| Writes     : %5d                           |\n"  ,  write_count,
              "| Reads      : %5d                           |\n"  ,  read_count,
              "| Pass       : %5d                           |\n"  ,  pass_count,
              "| Fail       : %5d                           |\n"  ,  fail_count,
              "'----------------------------------------------'\n"),
            UVM_LOW)
    endfunction : report_phase

endclass : apb_memory_interface_score_board
`endif // __APBMEMORYINTERFACE_SCOREBOARD__SVH
