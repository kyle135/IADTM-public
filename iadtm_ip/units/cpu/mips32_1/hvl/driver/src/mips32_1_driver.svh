`ifndef __MIPS32_1_DRIVER__SVH
    `define __MIPS32_1_DRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_driver
// Description:  UVM Driver for mips32_1 top-level verification.
//               Acts as an AHB-Lite slave for both instruction and data buses.
//               Maintains internal instruction memory (IMEM) and data memory
//               (DMEM) arrays. Sequence items load programs/data into these
//               arrays or trigger execution for a given number of cycles.
//-----------------------------------------------------------------------------
class mips32_1_driver extends uvm_driver #(mips32_1_sequence_item);
    typedef mips32_1_driver this_type_t;
    `uvm_component_utils(mips32_1_driver)

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 32;

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual mips32_1_interface                       mips_intf;
    mips32_1_config                                  mips_cfg;
    uvm_analysis_port #(mips32_1_sequence_item)       drv_ap;

    // Memory models
    logic [D-1:0] imem [logic [A-1:0]];  // instruction memory (associative)
    logic [D-1:0] dmem [logic [A-1:0]];  // Data memory (associative)

    // Execution control
    bit           executing;              // 1 while in RUN mode
    int unsigned  cycles_remaining;       // Countdown for RUN

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_driver", uvm_component parent);
        super.new(name, parent);
        drv_ap = new("drv_ap", this);
        executing = 1'b0;
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual mips32_1_interface)::get(this, "", "mips_intf", mips_intf))
            `uvm_fatal("mips32_1_driver", {"Virtual interface must be set for ", get_full_name(), ".mips_intf"})
        if (!uvm_config_db#(mips32_1_config)::get(this, "", "mips_cfg", mips_cfg))
            `uvm_fatal("mips32_1_driver", {"Configuration object must be set for ", get_full_name(), ".mips_cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        // Initialize AHB slave responses
        mips_intf.i_HRDATA = {D{1'b0}};
        mips_intf.i_HREADY = 1'b1;
        mips_intf.d_HRDATA = {D{1'b0}};
        mips_intf.d_HREADY = 1'b1;
        mips_intf.hw_irq   = 6'b000000;

        // Boot stub at the reset vector (physical 0x1FC0_0000): every sequence loads its
        // program at 0x1FC0_0200, so the core jumps there from reset.
        imem[32'h1FC0_0000] = 32'h0BF0_0080;    // j   0xBFC0_0200
        imem[32'h1FC0_0004] = 32'h0000_0000;    // nop (delay slot)

        wait(mips_intf.i_rst_n === 1'b1);
        @(posedge mips_intf.i_clk);

        fork
            process_seq_items();
            drive_ahb_imem();
            drive_ahb_dmem();
        join
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Process sequence items from sequencer
    //-------------------------------------------------------------------------
    virtual task process_seq_items();
    mips32_1_sequence_item item;
    bit program_loaded = 1'b0;  // instructions loaded since the last run
    begin
        forever begin
            seq_item_port.get_next_item(item);
            case (item.op)
                MIPS_OP_LOAD_IMEM: begin
                    imem[item.address] = item.data;
                    program_loaded = 1'b1;
                    `uvm_info("mips32_1_driver",
                        $sformatf("IMEM[%08X] = %08X", item.address, item.data),
                        UVM_HIGH)
                end
                MIPS_OP_LOAD_DMEM: begin
                    dmem[item.address] = item.data;
                    `uvm_info("mips32_1_driver",
                        $sformatf("DMEM[%08X] = %08X", item.address, item.data),
                        UVM_HIGH)
                end
                MIPS_OP_RUN: begin
                    `uvm_info("mips32_1_driver",
                        $sformatf("RUN for %0d cycles", item.run_cycles),
                        UVM_MEDIUM)
                    // A newly loaded program runs from reset, through the boot stub.
                    // Without this the core ran on from wherever the previous program left
                    // it, and every sequence loads at the same address, so only the program
                    // in place when the PC first reached 0x1FC0_0200 ever ran (VER-028).
                    // Later runs of the same program (around an interrupt) continue it.
                    if (program_loaded) begin
                        mips_intf.i_rst_n = 1'b0;
                        repeat (4) @(posedge mips_intf.i_clk);
                        mips_intf.i_rst_n = 1'b1;
                        program_loaded = 1'b0;
                    end
                    executing = 1'b1;
                    repeat (item.run_cycles) @(posedge mips_intf.i_clk);
                    executing = 1'b0;
                end
                MIPS_OP_SET_IRQ: begin
                    mips_intf.hw_irq = item.hw_irq;
                    `uvm_info("mips32_1_driver",
                        $sformatf("SET_IRQ = %06b", item.hw_irq),
                        UVM_MEDIUM)
                end
            endcase
            drv_ap.write(item);
            seq_item_port.item_done();
        end
    end
    endtask : process_seq_items

    //-------------------------------------------------------------------------
    // Drive AHB instruction memory slave responses
    //-------------------------------------------------------------------------
    virtual task drive_ahb_imem();
    logic [A-1:0] addr;
    begin
        forever begin
            @(posedge mips_intf.i_clk);
            #1ns;
            // Always ready
            mips_intf.i_HREADY = 1'b1;
            // Respond to reads
            addr = mips_intf.i_HADDR;
            if (imem.exists(addr))
                mips_intf.i_HRDATA = imem[addr];
            else
                mips_intf.i_HRDATA = 32'h0000_0000; // NOP (SLL $0,$0,0)
        end
    end
    endtask : drive_ahb_imem

    //-------------------------------------------------------------------------
    // Drive AHB data memory slave responses
    //-------------------------------------------------------------------------
    virtual task drive_ahb_dmem();
    logic [A-1:0] addr;
    begin
        forever begin
            @(posedge mips_intf.i_clk);
            #1ns;
            mips_intf.d_HREADY = 1'b1;
            addr = mips_intf.d_HADDR;
            // Handle data memory writes
            if (mips_intf.d_HSEL === 1'b1 && mips_intf.d_HWRITE === 1'b1 &&
                mips_intf.d_HTRANS[1] === 1'b1) begin
                dmem[addr] = mips_intf.d_HWDATA;
                `uvm_info("mips32_1_driver",
                    $sformatf("DMEM WRITE [%08X] = %08X", addr, mips_intf.d_HWDATA),
                    UVM_HIGH)
            end
            // Handle data memory reads
            if (dmem.exists(addr))
                mips_intf.d_HRDATA = dmem[addr];
            else
                mips_intf.d_HRDATA = 32'h0000_0000;
        end
    end
    endtask : drive_ahb_dmem

endclass : mips32_1_driver
`endif // __MIPS32_1_DRIVER__SVH
