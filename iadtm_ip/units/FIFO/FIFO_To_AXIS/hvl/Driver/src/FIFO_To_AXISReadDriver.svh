`ifndef __FIFO_TO_AXISREADDRIVER__SVH
    `define __FIFO_TO_AXISREADDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver for the AXI-Stream slave side of the FIFO_To_AXIS
//              testbench. Controls axis_tready to simulate downstream back-
//              pressure. Each sequence item specifies whether tready should
//              be asserted and an optional delay before assertion.
//-----------------------------------------------------------------------------
class FIFO_To_AXISReadDriver extends uvm_driver #(FIFO_To_AXISReadSequenceItem);
    typedef FIFO_To_AXISReadDriver this_type_t;
    `uvm_component_utils(FIFO_To_AXISReadDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual FIFO_To_AXISInterface               intf;
    FIFO_To_AXISConfig                          cfg;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual FIFO_To_AXISInterface)::get(this, "", "intf", intf))
            `uvm_fatal("FIFO_To_AXISReadDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(FIFO_To_AXISConfig)::get(this, "", "FIFO_To_AXISConfig", cfg))
            `uvm_fatal("FIFO_To_AXISReadDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        drive();
    endtask : run_phase

    virtual task drive();
        FIFO_To_AXISReadSequenceItem item;
        intf.reset_read_inputs();

        // Wait for reset deassertion
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            seq_item_port.get_next_item(item);

            // Optional delay before asserting tready (backpressure)
            repeat (item.tready_delay) @(posedge intf.clk);

            // Drive tready
            #1;
            intf.drive_axis_tready(item.tready);

            // Wait for a valid handshake (tvalid & tready)
            if (item.tready) begin
                do begin
                    @(posedge intf.clk);
                end while (!(intf.axis_tvalid && intf.axis_tready));
            end
            else begin
                // If tready is deasserted, just wait one cycle
                @(posedge intf.clk);
            end

            `uvm_info("FIFO_To_AXISReadDriver",
                $sformatf("tready=%0b delay=%0d", item.tready, item.tready_delay), UVM_HIGH)
            seq_item_port.item_done();
        end
    endtask : drive

endclass : FIFO_To_AXISReadDriver
`endif // __FIFO_TO_AXISREADDRIVER__SVH
