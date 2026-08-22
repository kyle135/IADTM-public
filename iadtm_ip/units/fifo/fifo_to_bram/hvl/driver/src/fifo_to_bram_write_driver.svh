`ifndef __FIFOTOBRAMWRITEDRIVER__SVH
    `define __FIFOTOBRAMWRITEDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2025 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver that emulates an upstream FIFO feeding data to
//              the fifo_to_bram DUT. Presents fifo_rdata and deasserts
//              fifo_empty when data is available. Waits for fifo_rena
//              (driven by DUT) before consuming data.
//-----------------------------------------------------------------------------
class fifo_to_bram_write_driver extends uvm_driver #(fifo_to_bram_write_sequence_item);
    typedef fifo_to_bram_write_driver this_type_t;
    `uvm_component_utils(fifo_to_bram_write_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual fifo_to_bram_interface                 intf;
    fifo_to_bram_config                            cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual fifo_to_bram_interface)::get(this, "", "intf", intf))
            `uvm_fatal("fifo_to_bram_write_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(fifo_to_bram_config)::get(this, "", "fifo_to_bram_config", cfg))
            `uvm_fatal("fifo_to_bram_write_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        fifo_to_bram_write_sequence_item item;
        intf.reset_fifo_inputs();

        // Wait for reset deassertion
        @(posedge intf.rst_n);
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

            `uvm_info("fifo_to_bram_write_driver",
                $sformatf("FIFO presented: rdata=0x%08h", item.rdata), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : fifo_to_bram_write_driver
`endif // __FIFOTOBRAMWRITEDRIVER__SVH
