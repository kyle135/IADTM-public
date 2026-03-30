`ifndef __APBMEMORYINTERFACE_DRIVER__SVH
    `define __APBMEMORYINTERFACE_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  apb_memory_interface_driver
// Description:  UVM Driver for apb_memory_interface testbench.
//               Implements proper APB protocol: SETUP → ACCESS → wait PREADY.
//               Holds signals through write-commit cycle to ensure memory
//               updates propagate correctly through the combinational path.
//-----------------------------------------------------------------------------
class apb_memory_interface_driver extends uvm_driver #(apb_memory_interface_sequence_item);
    typedef apb_memory_interface_driver this_type_t;
    `uvm_component_utils(apb_memory_interface_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    apb_vif_t                                               apb_intf;
    apb_memory_interface_config                               apb_cfg;
    uvm_analysis_port #(apb_memory_interface_sequence_item)    drv_ap;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "apb_memory_interface_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(apb_vif_t)::get(this, "", "apb_intf", apb_intf))
            `uvm_fatal("apb_memory_interface_driver", {"Virtual interface must be set for ", get_full_name(), ".apb_intf"})
        if (!uvm_config_db#(apb_memory_interface_config)::get(this, "", "apb_cfg", apb_cfg))
            `uvm_fatal("apb_memory_interface_driver", {"Configuration Object must be set for ", get_full_name(), ".apb_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        // Initialize APB bus to idle before reset
        apb_intf.drive_idle();
        // Wait for reset deassertion
        wait(apb_intf.presetn === 1'b1);
        @(posedge apb_intf.clk);
        drive();
    endtask : run_phase

    //-------------------------------------------------------------------------
    // drive — Implements APB SETUP → ACCESS → IDLE protocol
    //
    // Protocol Timing:
    //   T0:       Driver sets SETUP signals (pselx, paddr, pwrite, etc.)
    //   T1 edge:  DUT FSM transitions IDLE → SETUP (captures address/control)
    //   T1:       Driver asserts PENABLE
    //   T2 edge:  DUT FSM transitions SETUP → ACCESS
    //   T2+delta: DUT asserts PREADY, mem_wena (for writes)
    //   T2+delta: Driver captures PRDATA, PSLVERR
    //   T3 edge:  Write commits in SimpleMemory (samples mem_wena/wdat)
    //   T3+delta: Driver deasserts all signals (IDLE)
    //-------------------------------------------------------------------------
    virtual task drive();
        apb_memory_interface_sequence_item item;
        forever begin
            seq_item_port.get_next_item(item);

            //── SETUP Phase ──────────────────────────────────────
            apb_intf.drive_setup(
                .i_addr  (item.addr),
                .i_write (item.write),
                .i_wdata (item.wdata),
                .i_strb  (item.strb)
            );
            @(posedge apb_intf.clk);    // T1: DUT sees SETUP

            //── ACCESS Phase ─────────────────────────────────────
            apb_intf.drive_access();
            @(posedge apb_intf.clk);    // T2: DUT transitions to ACCESS
            #1;                          // Let combinational outputs settle

            // Wait for slave ready (zero-wait: immediate after T2)
            while (!apb_intf.pready) begin
                @(posedge apb_intf.clk);
                #1;
            end

            //── Capture Response ─────────────────────────────────
            apb_intf.capture_response(
                .o_rdata  (item.rdata),
                .o_slverr (item.slverr)
            );

            //── Hold Phase (write commit) ────────────────────────
            // Keep APB signals asserted so DUT's combinational
            // mem_wena stays high through the next posedge, allowing
            // SimpleMemory to capture the write.
            @(posedge apb_intf.clk);    // T3: Write commits
            #1;

            //── IDLE Phase ───────────────────────────────────────
            apb_intf.drive_idle();

            seq_item_port.item_done();
            drv_ap.write(item);
        end
    endtask : drive

endclass : apb_memory_interface_driver
`endif // __APBMEMORYINTERFACE_DRIVER__SVH
