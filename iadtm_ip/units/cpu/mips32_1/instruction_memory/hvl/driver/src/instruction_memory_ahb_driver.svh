`ifndef __INSTRUCTION_MEMORYAHBDRIVER__SVH
    `define __INSTRUCTION_MEMORYAHBDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM reactive AHB slave driver for the instruction_memory.
//              Monitors the AHB bus for fetch requests (HSEL + HTRANS[1]=1)
//              and responds with instruction data from a word-addressable
//              instruction memory model. Injects random HREADY wait states
//              to exercise the DUT's data-phase wait handling.
//-----------------------------------------------------------------------------
class instruction_memory_ahb_driver extends uvm_driver;
    typedef instruction_memory_ahb_driver this_type_t;
    `uvm_component_utils(instruction_memory_ahb_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual instruction_memory_interface intf;
    instruction_memory_config            cfg;

    // instruction memory model — word-addressable (address >> 2 as key)
    bit [31:0] instr_mem [bit [29:0]];

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual instruction_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("instruction_memory_ahb_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(instruction_memory_config)::get(this, "", "instruction_memory_config", cfg))
            `uvm_fatal("instruction_memory_ahb_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        respond();
    endtask : run_phase

    //-------------------------------------------------------------------------
    // Pre-populate instruction memory with known patterns.
    // Called from the test before simulation starts.
    //-------------------------------------------------------------------------
    function void load_instruction(bit [31:0] addr, bit [31:0] instr);
        bit [29:0] word_addr = addr[31:2];
        instr_mem[word_addr] = instr;
    endfunction : load_instruction

    function bit [31:0] read_instruction(bit [31:0] addr);
        bit [29:0] word_addr = addr[31:2];
        if (instr_mem.exists(word_addr))
            return instr_mem[word_addr];
        else
            return 32'h0000_0000;  // NOP for unmapped addresses
    endfunction : read_instruction

    //-------------------------------------------------------------------------
    // Reactive slave: respond to AHB fetch requests
    //-------------------------------------------------------------------------
    virtual task respond();
        bit [31:0] captured_addr;
        int unsigned wait_count;

        intf.reset_ahb_inputs();

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);
        @(posedge intf.i_clk);

        forever begin
            @(posedge intf.i_clk);

            // Detect active address phase: HSEL=1 and HTRANS is NONSEQ/SEQ.
            if (intf.HSEL && intf.HTRANS[1]) begin
                // Capture the address from the address phase
                captured_addr = intf.HADDR;

                // The data phase is the cycle after this edge (AHB-Lite): respond in it, so
                // HRDATA and HREADY are valid at the edge that ends it. (Waiting one more
                // edge first returned each fetch the previous fetch's word.)

                // Inject random wait states
                wait_count = $urandom_range(0, cfg.max_ahb_wait_cycles);
                repeat (wait_count) begin
                    #1;
                    intf.HREADY = 1'b0;
                    intf.HRDATA = 32'hxxxx_xxxx;
                    @(posedge intf.i_clk);
                end

                // Present instruction data and assert HREADY
                #1;
                intf.HRDATA = read_instruction(captured_addr);
                intf.HREADY = 1'b1;

                `uvm_info("instruction_memory_ahb_driver", $sformatf(
                    "AHB RESP: addr=0x%08h instr=0x%08h wait=%0d",
                    captured_addr, intf.HRDATA, wait_count), UVM_HIGH)
            end
        end
    endtask : respond

endclass : instruction_memory_ahb_driver
`endif // __INSTRUCTION_MEMORYAHBDRIVER__SVH
