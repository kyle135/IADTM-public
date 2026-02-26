`ifndef __FIFOTOBRAMWRITEDRIVER__SVH
    `define __FIFOTOBRAMWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver that emulates an upstream FIFO feeding data to
//              the FIFO_To_BRAM DUT. Presents fifo_rdata and deasserts
//              fifo_empty when data is available. Waits for fifo_rena
//              (driven by DUT) before consuming data.
//-----------------------------------------------------------------------------
class FIFOToBRAMWriteDriver extends uvm_driver #(FIFOToBRAMWriteSequenceItem);
    typedef FIFOToBRAMWriteDriver this_type_t;
    `uvm_component_utils(FIFOToBRAMWriteDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFOToBRAMInterface                 intf;
    FIFOToBRAMConfig                            cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual FIFOToBRAMInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFOToBRAMWriteDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFOToBRAMConfig)::get(this, "", "FIFOToBRAMConfig", cfg))
            `uvm_fatal("FIFOToBRAMWriteDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFOToBRAMWriteSequenceItem item;
        intf.reset_fifo_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Present data on FIFO read port and deassert empty
            #1;
            intf.drive_fifo(item.rdata, 1'b0);

            // Wait for DUT to assert fifo_rena (it reads the data)
            while (!intf.fifo_rena) @(posedge intf.clk);

            // Data consumed on this posedge
            @(posedge intf.clk);
            #1;

            // Reassert empty briefly (simulate FIFO gap)
            intf.drive_fifo({cfg.D{1'b0}}, 1'b1);

            `uvm_info("FIFOToBRAMWriteDriver",
                $sformatf("FIFO presented: rdata=0x%08h", item.rdata), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFOToBRAMWriteDriver
`endif // __FIFOTOBRAMWRITEDRIVER__SVH
