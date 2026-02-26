`ifndef __INSTRUCTIONMEMORYAHBDRIVER__SVH
    `define __INSTRUCTIONMEMORYAHBDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM reactive AHB slave driver for the InstructionMemory.
//              Monitors the AHB bus for fetch requests (HSEL + HTRANS=NONSEQ)
//              and responds with instruction data from a word-addressable
//              instruction memory model. Injects random HREADY wait states
//              to exercise the DUT's data-phase wait handling.
//-----------------------------------------------------------------------------
class InstructionMemoryAHBDriver extends uvm_driver;
    typedef InstructionMemoryAHBDriver this_type_t;
    `uvm_component_utils(InstructionMemoryAHBDriver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual InstructionMemoryInterface intf;
    InstructionMemoryConfig            cfg;

    // Instruction memory model — word-addressable (address >> 2 as key)
    bit [31:0] instr_mem [bit [29:0]];

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual InstructionMemoryInterface)::get(this, "", "intf", intf))
            `uvm_fatal("InstructionMemoryAHBDriver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(InstructionMemoryConfig)::get(this, "", "InstructionMemoryConfig", cfg))
            `uvm_fatal("InstructionMemoryAHBDriver", {"Configuration must be set for ", get_full_name(), ".cfg"})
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
        @(posedge intf.rstn);
        @(posedge intf.clk);

        forever begin
            @(posedge intf.clk);

            // Detect address phase: HSEL=1 and HTRANS=NONSEQ
            if (intf.HSEL && intf.HTRANS == 2'b10) begin
                // Capture the address from the address phase
                captured_addr = intf.HADDR;

                // Move to data phase — next clock cycle
                @(posedge intf.clk);

                // Inject random wait states
                wait_count = $urandom_range(0, cfg.max_ahb_wait_cycles);
                repeat (wait_count) begin
                    #1;
                    intf.HREADY = 1'b0;
                    intf.HRDATA = 32'hxxxx_xxxx;
                    @(posedge intf.clk);
                end

                // Present instruction data and assert HREADY
                #1;
                intf.HRDATA = read_instruction(captured_addr);
                intf.HREADY = 1'b1;

                `uvm_info("InstructionMemoryAHBDriver", $sformatf(
                    "AHB RESP: addr=0x%08h instr=0x%08h wait=%0d",
                    captured_addr, intf.HRDATA, wait_count), UVM_HIGH)
            end
        end
    endtask : respond

endclass : InstructionMemoryAHBDriver
`endif // __INSTRUCTIONMEMORYAHBDRIVER__SVH
