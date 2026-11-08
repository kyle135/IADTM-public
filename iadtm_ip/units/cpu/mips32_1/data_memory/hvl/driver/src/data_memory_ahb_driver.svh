`ifndef __DATAMEMORYAHBDRIVER__SVH
    `define __DATAMEMORYAHBDRIVER__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM driver acting as an AHB-Lite slave for the data_memory.
//              Maintains an internal byte-addressable memory array. On read
//              transactions, returns stored data via HRDATA. On write
//              transactions, stores HWDATA. Supports configurable wait states.
//-----------------------------------------------------------------------------
class data_memory_ahb_driver extends uvm_driver #(data_memory_ahb_sequence_item);
    typedef data_memory_ahb_driver this_type_t;
    `uvm_component_utils(data_memory_ahb_driver)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    virtual data_memory_interface intf;
    data_memory_config            cfg;

    // Byte-addressable slave memory model (associative array)
    bit [7:0] slave_mem [bit [31:0]];

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        if (!uvm_config_db#(virtual data_memory_interface)::get(this, "", "intf", intf))
            `uvm_fatal("data_memory_ahb_driver", {"Virtual interface must be set for ", get_full_name(), ".intf"})
        if (!uvm_config_db#(data_memory_config)::get(this, "", "data_memory_config", cfg))
            `uvm_fatal("data_memory_ahb_driver", {"Configuration must be set for ", get_full_name(), ".cfg"})
    endfunction : build_phase

    task run_phase(uvm_phase phase);
        respond();
    endtask : run_phase

    // Pre-load a word into slave memory (used by scoreboard/test for read-back)
    function void preload_word(bit [31:0] addr, bit [31:0] data);
        bit [31:0] word_addr = {addr[31:2], 2'b00};
        slave_mem[word_addr + 0] = data[ 7: 0];
        slave_mem[word_addr + 1] = data[15: 8];
        slave_mem[word_addr + 2] = data[23:16];
        slave_mem[word_addr + 3] = data[31:24];
    endfunction : preload_word

    // Read a word from slave memory
    function bit [31:0] read_word(bit [31:0] addr);
        bit [31:0] word_addr = {addr[31:2], 2'b00};
        bit [31:0] data;
        data[ 7: 0] = slave_mem.exists(word_addr + 0) ? slave_mem[word_addr + 0] : 8'h00;
        data[15: 8] = slave_mem.exists(word_addr + 1) ? slave_mem[word_addr + 1] : 8'h00;
        data[23:16] = slave_mem.exists(word_addr + 2) ? slave_mem[word_addr + 2] : 8'h00;
        data[31:24] = slave_mem.exists(word_addr + 3) ? slave_mem[word_addr + 3] : 8'h00;
        return data;
    endfunction : read_word

    virtual task respond();
        intf.reset_ahb_inputs();

        // Wait for reset deassertion
        @(posedge intf.i_rst_n);

        forever begin
            @(posedge intf.i_clk);

            // Detect active address phase: HSEL=1 and HTRANS is NONSEQ/SEQ.
            if (intf.HSEL && intf.HTRANS[1]) begin
                // Capture address-phase info
                automatic bit [31:0] txn_addr  = intf.HADDR;
                automatic bit        txn_write = intf.HWRITE;
                automatic bit [ 2:0] txn_size  = intf.HSIZE;
                automatic int unsigned wait_cyc;

                // Randomize wait states
                wait_cyc = $urandom_range(0, cfg.max_ahb_wait_cycles);

                // The data phase is the cycle after this edge (AHB-Lite): respond in it, so
                // HRDATA and HREADY are valid at the edge that ends it. (Waiting one more edge
                // first returned each read's data one cycle late: the DUT took the previous
                // read's HRDATA, VER-029.)
                #1;

                // Insert wait states
                if (wait_cyc > 0) begin
                    intf.HREADY = 1'b0;
                    repeat (wait_cyc) @(posedge intf.i_clk);
                    #1;
                end

                if (txn_write) begin
                    // Write transaction — store HWDATA into slave memory
                    automatic bit [31:0] wdata = intf.HWDATA;
                    automatic bit [31:0] word_addr = {txn_addr[31:2], 2'b00};

                    case (txn_size)
                        3'b000: begin // Byte
                            slave_mem[txn_addr] = wdata[txn_addr[1:0]*8 +: 8];
                        end
                        3'b001: begin // Halfword
                            automatic bit [31:0] half_addr = {txn_addr[31:1], 1'b0};
                            slave_mem[half_addr + 0] = wdata[txn_addr[1]*16 +: 8];
                            slave_mem[half_addr + 1] = wdata[txn_addr[1]*16 + 8 +: 8];
                        end
                        default: begin // Word
                            slave_mem[word_addr + 0] = wdata[ 7: 0];
                            slave_mem[word_addr + 1] = wdata[15: 8];
                            slave_mem[word_addr + 2] = wdata[23:16];
                            slave_mem[word_addr + 3] = wdata[31:24];
                        end
                    endcase

                    `uvm_info("data_memory_ahb_driver", $sformatf(
                        "AHB WRITE: addr=0x%08h size=%0d data=0x%08h wait=%0d",
                        txn_addr, txn_size, wdata, wait_cyc), UVM_HIGH)
                end
                else begin
                    // Read transaction — return data from slave memory
                    automatic bit [31:0] rdata = read_word(txn_addr);
                    intf.HRDATA = rdata;

                    `uvm_info("data_memory_ahb_driver", $sformatf(
                        "AHB READ: addr=0x%08h size=%0d data=0x%08h wait=%0d",
                        txn_addr, txn_size, rdata, wait_cyc), UVM_HIGH)
                end

                // Assert HREADY to complete data phase
                intf.HREADY = 1'b1;
            end
        end
    endtask : respond

endclass : data_memory_ahb_driver
`endif // __DATAMEMORYAHBDRIVER__SVH
