`ifndef __INSTRUCTIONMEMORYAHBMONITOR__SVH
    `define __INSTRUCTIONMEMORYAHBMONITOR__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM monitor for the AHB-Lite side of the InstructionMemory.
//              Captures the address phase (HSEL=1, HTRANS=NONSEQ) and then
//              the data phase (HREADY=1, HRDATA valid). Publishes observed
//              AHB transactions to the scoreboard via ahb_ap.
//-----------------------------------------------------------------------------
class InstructionMemoryAHBMonitor extends uvm_monitor;
    typedef InstructionMemoryAHBMonitor this_type_t;
    `uvm_component_utils(InstructionMemoryAHBMonitor)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual InstructionMemoryInterface intf;
    InstructionMemoryConfig            cfg;
    uvm_analysis_port #(InstructionMemoryAHBSequenceItem) ahb_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        ahb_ap = new("ahb_ap", this);
        if (!uvm_config_db#(virtual InstructionMemoryInterface)::get(this, "", "intf", intf))
            `uvm_fatal("InstructionMemoryAHBMonitor", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(InstructionMemoryConfig)::get(this, "", "InstructionMemoryConfig", cfg))
            `uvm_fatal("InstructionMemoryAHBMonitor", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        monitor();
    endtask : run_phase

    virtual task monitor();
        InstructionMemoryAHBSequenceItem item;
        int unsigned wait_count;

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            @(posedge intf.clk);

            // Detect address phase: HSEL=1 and HTRANS=NONSEQ (2'b10)
            if (intf.HSEL && intf.HTRANS == 2'b10) begin
                item = InstructionMemoryAHBSequenceItem::type_id::create("ahb_item");
                item.hsel   = intf.HSEL;
                item.hwrite = intf.HWRITE;
                item.htrans = intf.HTRANS;
                item.hsize  = intf.HSIZE;
                item.hprot  = intf.HPROT;
                item.haddr  = intf.HADDR;

                // Wait for data phase completion (HREADY=1)
                wait_count = 0;
                @(posedge intf.clk);  // Move to data phase
                while (!intf.HREADY) begin
                    wait_count++;
                    @(posedge intf.clk);
                end
                item.hrdata      = intf.HRDATA;
                item.wait_cycles = wait_count;

                `uvm_info("InstructionMemoryAHBMonitor", $sformatf("AHB TXN: %s", item.convert2string()), UVM_HIGH)
                ahb_ap.write(item);
            end
        end
    endtask : monitor

endclass : InstructionMemoryAHBMonitor
`endif // __INSTRUCTIONMEMORYAHBMONITOR__SVH
