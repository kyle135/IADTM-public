`ifndef __FIFO_READ_BUFFERREADMONITOR__SVH
    `define __FIFO_READ_BUFFERREADMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the downstream buffered read side. Detects
//              when out_fifo_rena is asserted and buffer is not empty at
//              posedge clk, then captures the registered out_fifo_rdata on
//              the NEXT posedge clk (accounting for the 1-cycle read latency
//              of the registered output).
//-----------------------------------------------------------------------------
class FIFO_Read_BufferReadMonitor extends uvm_monitor;
    typedef FIFO_Read_BufferReadMonitor this_type_t;
    `uvm_component_utils(FIFO_Read_BufferReadMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_Read_BufferInterface                          intf;
    FIFO_Read_BufferConfig                                     cfg;
    uvm_analysis_port #(FIFO_Read_BufferReadSequenceItem)      rd_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_Read_BufferReadMonitor", uvm_component parent);
        super.new(name, parent);
        rd_ap = new("rd_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFO_Read_BufferConfig)::get(this, "", "FIFO_Read_BufferConfig", cfg))
            `uvm_fatal("FIFO_Read_BufferReadMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFO_Read_BufferInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_Read_BufferReadMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFO_Read_BufferReadSequenceItem item;
        bit read_pending;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        read_pending = 1'b0;

        forever begin
            @(posedge intf.clk);
            #1; // Allow NBA to settle

            // If a read was initiated last cycle, rdata is now valid
            if (read_pending) begin
                item = FIFO_Read_BufferReadSequenceItem::type_id::create("item");
                item.rdat  = intf.out_fifo_rdata;
                item.empty = intf.out_fifo_empty;
                `uvm_info("FIFO_Read_BufferReadMonitor",
                    $sformatf("Read captured: rdat=0x%08h", item.rdat), UVM_HIGH)
                rd_ap.write(item);
                read_pending = 1'b0;
            end

            // Check if a new read was initiated THIS cycle
            if (intf.rstn && intf.out_fifo_rena && !intf.out_fifo_empty) begin
                read_pending = 1'b1;
            end
        end
    endtask : monitor

endclass : FIFO_Read_BufferReadMonitor
`endif // __FIFO_READ_BUFFERREADMONITOR__SVH
