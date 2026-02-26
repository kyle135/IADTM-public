`ifndef __FIFO_READ_BUFFERWRITEMONITOR__SVH
    `define __FIFO_READ_BUFFERWRITEMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the upstream FIFO write side. Samples wena and
//              wdat at each posedge clk. When a valid write is detected
//              (wena=1 and not full), publishes write data to the scoreboard
//              via analysis port.
//-----------------------------------------------------------------------------
class FIFO_Read_BufferWriteMonitor extends uvm_monitor;
    typedef FIFO_Read_BufferWriteMonitor this_type_t;
    `uvm_component_utils(FIFO_Read_BufferWriteMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_Read_BufferInterface                           intf;
    FIFO_Read_BufferConfig                                      cfg;
    uvm_analysis_port #(FIFO_Read_BufferWriteSequenceItem)      wr_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "FIFO_Read_BufferWriteMonitor", uvm_component parent);
        super.new(name, parent);
        wr_ap = new("wr_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(FIFO_Read_BufferConfig)::get(this, "", "FIFO_Read_BufferConfig", cfg))
            `uvm_fatal("FIFO_Read_BufferWriteMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
        if (!uvm_config_db#(virtual FIFO_Read_BufferInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_Read_BufferWriteMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        FIFO_Read_BufferWriteSequenceItem item;

        // Wait for reset deassertion
        @(posedge intf.rstn);

        forever begin
            @(posedge intf.clk);
            if (intf.rstn && intf.wena && !intf.full) begin
                item = FIFO_Read_BufferWriteSequenceItem::type_id::create("item");
                item.wdat = intf.wdat;
                item.full = intf.full;
                `uvm_info("FIFO_Read_BufferWriteMonitor",
                    $sformatf("Write captured: wdat=0x%08h", item.wdat), UVM_HIGH)
                wr_ap.write(item);
            end
        end
    endtask : monitor

endclass : FIFO_Read_BufferWriteMonitor
`endif // __FIFO_READ_BUFFERWRITEMONITOR__SVH
