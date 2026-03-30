`ifndef __SYNCHRONOUSFIFOREADDRIVER__SVH
    `define __SYNCHRONOUSFIFOREADDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the FIFO read side of the SynchronousFIFO
//              testbench. Controls fifo_rena to simulate downstream
//              backpressure. Each sequence item specifies whether rena should
//              be asserted and an optional delay before assertion.
//-----------------------------------------------------------------------------
class synchronous_fifo_read_driver extends uvm_driver #(synchronous_fifo_read_sequence_item);
    typedef synchronous_fifo_read_driver this_type_t;
    `uvm_component_utils(synchronous_fifo_read_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual synchronous_fifo_interface                intf;
    synchronous_fifo_config                           cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual synchronous_fifo_interface)::get(this, "", "intf", intf))
            `uvm_fatal("synchronous_fifo_read_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(synchronous_fifo_config)::get(this, "", "synchronous_fifo_config", cfg))
            `uvm_fatal("synchronous_fifo_read_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        synchronous_fifo_read_sequence_item item;
        intf.reset_read_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Optional delay before asserting rena (backpressure)
            repeat (item.rena_delay) @(posedge intf.clk);

            // Drive rena
            #1;
            intf.drive_read_enable(item.rena);

            // Wait for FIFO to have data (valid read)
            if (item.rena) begin
                while (intf.empty) @(posedge intf.clk);
                // rena is asserted and FIFO is not empty — read occurs on next posedge
                @(posedge intf.clk);
            end else begin
                // rena deasserted — just wait one cycle
                @(posedge intf.clk);
            end

            #1;
            // Deassert read enable
            intf.drive_read_enable(1'b0);

            `uvm_info("synchronous_fifo_read_driver",
                $sformatf("rena=%0b delay=%0d", item.rena, item.rena_delay), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : synchronous_fifo_read_driver
`endif // __SYNCHRONOUSFIFOREADDRIVER__SVH
