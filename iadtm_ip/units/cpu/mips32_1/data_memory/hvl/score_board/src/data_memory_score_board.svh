`ifndef __DATAMEMORYSCOREBOARD__SVH
    `define __DATAMEMORYSCOREBOARD__SVH
//-----------------------------------------------------------------------------
// Licensing:   It's All Digital To Me (c) 2018 by Kyle D. Gilsdorf is licensed
//              under Creative Commons Attribution 4.0 International.
// Company:     It's All Digital To Me
// Engineer:    Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Description: UVM scoreboard for the data_memory module. Contains a reference
//              memory model that mirrors the AHB slave to predict load results.
//              Verifies:
//                - Sub-word loads with sign/zero extension (LB/LBU/LH/LHU)
//                - Word loads (LW, LL)
//                - Unaligned loads with register merge (LWL/LWR)
//                - Store byte-lane steering (SB/SH/SW/SWL/SWR)
//                - Alignment fault detection
//                - LL/SC atomic pass/fail behaviour
//              Includes functional coverage for all opcodes, byte offsets,
//              alignment faults, SC pass/fail, and AHB wait states.
//-----------------------------------------------------------------------------
`uvm_analysis_imp_decl(_cpu)
`uvm_analysis_imp_decl(_ahb)
class data_memory_score_board extends uvm_scoreboard;
    typedef data_memory_score_board this_type_t;
    `uvm_component_utils(data_memory_score_board)

    //-------------------------------------------------------------------------
    // Class Attributes
    //-------------------------------------------------------------------------
    data_memory_config cfg;
    uvm_analysis_imp_cpu #(data_memory_cpu_sequence_item,  data_memory_score_board) cpu_imp;
    uvm_analysis_imp_ahb #(data_memory_ahb_sequence_item,  data_memory_score_board) ahb_imp;

    // Reference byte-addressable memory (mirrors AHB slave)
    bit [7:0] ref_mem [bit [31:0]];

    // LL/SC reference tracking
    bit          ref_ll_valid;
    bit [29:0]   ref_ll_addr;   // Word-aligned address (addr >> 2)

    // Counters
    int unsigned pass_count;
    int unsigned fail_count;
    int unsigned load_count;
    int unsigned store_count;
    int unsigned fault_count;
    int unsigned sc_fail_count;
    int unsigned sc_pass_count;

    // Coverage sampling variables
    bit [  5:0]  cov_opcode;
    bit [  1:0]  cov_byte_offset;
    bit          cov_align_fault;
    bit          cov_sc_fail;
    bit          cov_is_read;
    bit          cov_is_write;
    int unsigned cov_ahb_wait;

    // Functional Coverage
    covergroup datamemory_coverage;
        // All opcodes exercised
        cp_opcode: coverpoint cov_opcode {
            bins lb_op  = {6'h20};
            bins lbu_op = {6'h24};
            bins lh_op  = {6'h21};
            bins lhu_op = {6'h25};
            bins lw_op  = {6'h23};
            bins ll_op  = {6'h30};
            bins lwl_op = {6'h22};
            bins lwr_op = {6'h26};
            bins sb_op  = {6'h28};
            bins sh_op  = {6'h29};
            bins sw_op  = {6'h2B};
            bins sc_op  = {6'h38};
            bins swl_op = {6'h2A};
            bins swr_op = {6'h2E};
        }
        // Byte offsets within a word
        cp_byte_offset: coverpoint cov_byte_offset {
            bins off_0 = {2'b00};
            bins off_1 = {2'b01};
            bins off_2 = {2'b10};
            bins off_3 = {2'b11};
        }
        // Alignment fault triggered
        cp_align_fault: coverpoint cov_align_fault {
            bins no_fault  = {1'b0};
            bins has_fault = {1'b1};
        }
        // SC outcome
        cp_sc_fail: coverpoint cov_sc_fail {
            bins sc_pass = {1'b0};
            bins sc_fail = {1'b1};
        }
        // Direction
        cp_direction: coverpoint {cov_is_read, cov_is_write} {
            bins load  = {2'b10};
            bins store = {2'b01};
            bins idle  = {2'b00};
        }
        // AHB wait states
        cp_ahb_wait: coverpoint cov_ahb_wait {
            bins zero     = {0};
            bins one      = {1};
            bins two      = {2};
            bins three    = {3};
            bins more     = {[4:$]};
        }
        // Cross coverage: opcode x byte_offset
        cx_op_offset: cross cp_opcode, cp_byte_offset;
    endgroup : datamemory_coverage

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name, uvm_component parent);
        super.new(name, parent);
        datamemory_coverage = new();
    endfunction : new

    function void build_phase(uvm_phase phase);
        super.build_phase(phase);
        cpu_imp = new("cpu_imp", this);
        ahb_imp = new("ahb_imp", this);
        if (!uvm_config_db#(data_memory_config)::get(this, "", "data_memory_config", cfg))
            `uvm_fatal(get_name(), "Failed to get data_memory_config from config_db")
        pass_count    = 0;
        fail_count    = 0;
        load_count    = 0;
        store_count   = 0;
        fault_count   = 0;
        sc_fail_count = 0;
        sc_pass_count = 0;
        ref_ll_valid  = 1'b0;
        ref_ll_addr   = '0;
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // Reference Memory Helpers
    //-------------------------------------------------------------------------
    function void ref_write_byte(bit [31:0] addr, bit [7:0] data);
        ref_mem[addr] = data;
    endfunction : ref_write_byte

    function bit [7:0] ref_read_byte(bit [31:0] addr);
        return ref_mem.exists(addr) ? ref_mem[addr] : 8'h00;
    endfunction : ref_read_byte

    function bit [31:0] ref_read_word(bit [31:0] addr);
        bit [31:0] word_addr = {addr[31:2], 2'b00};
        bit [31:0] data;
        data[ 7: 0] = ref_read_byte(word_addr + 0);
        data[15: 8] = ref_read_byte(word_addr + 1);
        data[23:16] = ref_read_byte(word_addr + 2);
        data[31:24] = ref_read_byte(word_addr + 3);
        return data;
    endfunction : ref_read_word

    function void ref_write_word(bit [31:0] addr, bit [31:0] data);
        bit [31:0] word_addr = {addr[31:2], 2'b00};
        ref_write_byte(word_addr + 0, data[ 7: 0]);
        ref_write_byte(word_addr + 1, data[15: 8]);
        ref_write_byte(word_addr + 2, data[23:16]);
        ref_write_byte(word_addr + 3, data[31:24]);
    endfunction : ref_write_word

    //-------------------------------------------------------------------------
    // Predict expected load result based on opcode, address, reg_data
    //-------------------------------------------------------------------------
    function bit [31:0] predict_load(
        bit [5:0]  opcode,
        bit [31:0] addr,
        bit [31:0] reg_data
    );
        bit [31:0] mem_word = ref_read_word(addr);
        bit [1:0]  byte_off = addr[1:0];
        bit [31:0] result   = 32'h0;

        case (opcode)
            6'h20: begin // LB — sign-extend
                case (byte_off)
                    2'b00: result = {{24{mem_word[ 7]}}, mem_word[ 7: 0]};
                    2'b01: result = {{24{mem_word[15]}}, mem_word[15: 8]};
                    2'b10: result = {{24{mem_word[23]}}, mem_word[23:16]};
                    2'b11: result = {{24{mem_word[31]}}, mem_word[31:24]};
                endcase
            end
            6'h24: begin // LBU — zero-extend
                case (byte_off)
                    2'b00: result = {24'b0, mem_word[ 7: 0]};
                    2'b01: result = {24'b0, mem_word[15: 8]};
                    2'b10: result = {24'b0, mem_word[23:16]};
                    2'b11: result = {24'b0, mem_word[31:24]};
                endcase
            end
            6'h21: begin // LH — sign-extend
                case (byte_off[1])
                    1'b0: result = {{16{mem_word[15]}}, mem_word[15: 0]};
                    1'b1: result = {{16{mem_word[31]}}, mem_word[31:16]};
                endcase
            end
            6'h25: begin // LHU — zero-extend
                case (byte_off[1])
                    1'b0: result = {16'b0, mem_word[15: 0]};
                    1'b1: result = {16'b0, mem_word[31:16]};
                endcase
            end
            6'h23, 6'h30: begin // LW, LL
                result = mem_word;
            end
            6'h22: begin // LWL — merge upper bytes
                case (byte_off)
                    2'b00: result = {mem_word[ 7: 0], reg_data[23:0]};
                    2'b01: result = {mem_word[15: 0], reg_data[15:0]};
                    2'b10: result = {mem_word[23: 0], reg_data[ 7:0]};
                    2'b11: result =  mem_word[31: 0];
                endcase
            end
            6'h26: begin // LWR — merge lower bytes
                case (byte_off)
                    2'b00: result =  mem_word[31: 0];
                    2'b01: result = {reg_data[31:24], mem_word[31: 8]};
                    2'b10: result = {reg_data[31:16], mem_word[31:16]};
                    2'b11: result = {reg_data[31: 8], mem_word[31:24]};
                endcase
            end
            default:
                result = mem_word;
        endcase

        return result;
    endfunction : predict_load

    //-------------------------------------------------------------------------
    // Apply store to reference memory (mirrors DUT byte-lane steering + AHB slave)
    //-------------------------------------------------------------------------
    function void apply_store(
        bit [5:0]  opcode,
        bit [31:0] addr,
        bit [31:0] write_data
    );
        bit [1:0]  byte_off  = addr[1:0];
        bit [31:0] word_addr = {addr[31:2], 2'b00};

        case (opcode)
            6'h28: begin // SB
                ref_write_byte(addr, write_data[7:0]);
            end
            6'h29: begin // SH
                bit [31:0] half_addr = {addr[31:1], 1'b0};
                ref_write_byte(half_addr + 0, write_data[ 7:0]);
                ref_write_byte(half_addr + 1, write_data[15:8]);
            end
            6'h2B: begin // SW
                ref_write_word(addr, write_data);
            end
            6'h38: begin // SC (successful store)
                ref_write_word(addr, write_data);
            end
            6'h2A: begin // SWL — store upper reg bytes to addressed byte and below
                case (byte_off)
                    2'b00: begin
                        ref_write_byte(word_addr + 0, write_data[31:24]);
                    end
                    2'b01: begin
                        ref_write_byte(word_addr + 0, write_data[23:16]);
                        ref_write_byte(word_addr + 1, write_data[31:24]);
                    end
                    2'b10: begin
                        ref_write_byte(word_addr + 0, write_data[15: 8]);
                        ref_write_byte(word_addr + 1, write_data[23:16]);
                        ref_write_byte(word_addr + 2, write_data[31:24]);
                    end
                    2'b11: begin
                        ref_write_byte(word_addr + 0, write_data[ 7: 0]);
                        ref_write_byte(word_addr + 1, write_data[15: 8]);
                        ref_write_byte(word_addr + 2, write_data[23:16]);
                        ref_write_byte(word_addr + 3, write_data[31:24]);
                    end
                endcase
            end
            6'h2E: begin // SWR — store lower reg bytes from addressed byte and above
                case (byte_off)
                    2'b00: begin
                        ref_write_byte(word_addr + 0, write_data[ 7: 0]);
                        ref_write_byte(word_addr + 1, write_data[15: 8]);
                        ref_write_byte(word_addr + 2, write_data[23:16]);
                        ref_write_byte(word_addr + 3, write_data[31:24]);
                    end
                    2'b01: begin
                        ref_write_byte(word_addr + 1, write_data[ 7: 0]);
                        ref_write_byte(word_addr + 2, write_data[15: 8]);
                        ref_write_byte(word_addr + 3, write_data[23:16]);
                    end
                    2'b10: begin
                        ref_write_byte(word_addr + 2, write_data[ 7: 0]);
                        ref_write_byte(word_addr + 3, write_data[15: 8]);
                    end
                    2'b11: begin
                        ref_write_byte(word_addr + 3, write_data[ 7: 0]);
                    end
                endcase
            end
            default:
                ref_write_word(addr, write_data);
        endcase
    endfunction : apply_store

    //-------------------------------------------------------------------------
    // Check alignment fault expectation
    //-------------------------------------------------------------------------
    function bit expect_align_fault(bit [5:0] opcode, bit [31:0] addr);
        case (opcode)
            6'h21, 6'h25, 6'h29: // LH, LHU, SH
                return addr[0];
            6'h23, 6'h2B, 6'h30, 6'h38: // LW, SW, LL, SC
                return |addr[1:0];
            default:
                return 1'b0;
        endcase
    endfunction : expect_align_fault

    //-------------------------------------------------------------------------
    // CPU-side analysis port write — verify load results and fault behaviour
    //-------------------------------------------------------------------------
    function void write_cpu(data_memory_cpu_sequence_item item);
        bit          exp_fault;
        bit [31:0]   exp_rdata;
        bit          exp_sc_fail;

        // Sample coverage
        cov_opcode      = item.opcode;
        cov_byte_offset = item.address[1:0];
        cov_is_read     = item.is_read;
        cov_is_write    = item.is_write;
        cov_align_fault = item.align_fault;

        // Check alignment fault
        exp_fault = expect_align_fault(item.opcode, item.address);

        if (item.align_fault) begin
            fault_count++;
            if (exp_fault) begin
                `uvm_info(get_name(), $sformatf(
                    "PASS FAULT: op=0x%02h addr=0x%08h (expected alignment fault)",
                    item.opcode, item.address), UVM_HIGH)
                pass_count++;
            end else begin
                `uvm_error(get_name(), $sformatf(
                    "FAIL FAULT: op=0x%02h addr=0x%08h (unexpected alignment fault)",
                    item.opcode, item.address))
                fail_count++;
            end
            cov_sc_fail = 1'b0;
            datamemory_coverage.sample();
            return;
        end else if (exp_fault && !item.align_fault) begin
            `uvm_error(get_name(), $sformatf(
                "FAIL NO_FAULT: op=0x%02h addr=0x%08h (expected fault but none asserted)",
                item.opcode, item.address))
            fail_count++;
            cov_sc_fail = 1'b0;
            datamemory_coverage.sample();
            return;
        end

        // Check SC fail
        if (item.is_write && item.opcode == 6'h38) begin // SC_OP
            exp_sc_fail = ~ref_ll_valid | (ref_ll_addr != item.address[31:2]);
            cov_sc_fail = item.sc_fail;

            if (item.sc_fail) begin
                sc_fail_count++;
                if (exp_sc_fail) begin
                    `uvm_info(get_name(), $sformatf(
                        "PASS SC_FAIL: addr=0x%08h (expected: ll_valid=%0b ll_addr=0x%08h)",
                        item.address, ref_ll_valid, {ref_ll_addr, 2'b00}), UVM_HIGH)
                    pass_count++;
                end else begin
                    `uvm_error(get_name(), $sformatf(
                        "FAIL SC_FAIL: addr=0x%08h SC failed but expected success (ll_valid=%0b ll_addr=0x%08h)",
                        item.address, ref_ll_valid, {ref_ll_addr, 2'b00}))
                    fail_count++;
                end
                // SC fail: no store performed, but any store invalidates link in DUT
                // However sc_fail means the store was suppressed, so link stays
                datamemory_coverage.sample();
                return;
            end else begin
                sc_pass_count++;
                if (exp_sc_fail) begin
                    `uvm_error(get_name(), $sformatf(
                        "FAIL SC_PASS: addr=0x%08h SC passed but expected fail (ll_valid=%0b ll_addr=0x%08h)",
                        item.address, ref_ll_valid, {ref_ll_addr, 2'b00}))
                    fail_count++;
                    datamemory_coverage.sample();
                    return;
                end else begin
                    `uvm_info(get_name(), $sformatf(
                        "PASS SC_PASS: addr=0x%08h (link valid, address match)",
                        item.address), UVM_HIGH)
                    pass_count++;
                end
                // Successful SC: apply store and invalidate link
                apply_store(item.opcode, item.address, item.write_data);
                ref_ll_valid = 1'b0;
                datamemory_coverage.sample();
                return;
            end
        end else begin
            cov_sc_fail = 1'b0;
        end

        // Handle loads
        if (item.is_read) begin
            load_count++;
            exp_rdata = predict_load(item.opcode, item.address, item.reg_data);

            if (item.read_data !== exp_rdata) begin
                `uvm_error(get_name(), $sformatf(
                    "FAIL LOAD: op=0x%02h addr=0x%08h got=0x%08h exp=0x%08h reg=0x%08h",
                    item.opcode, item.address, item.read_data, exp_rdata, item.reg_data))
                fail_count++;
            end else begin
                `uvm_info(get_name(), $sformatf(
                    "PASS LOAD: op=0x%02h addr=0x%08h data=0x%08h",
                    item.opcode, item.address, item.read_data), UVM_HIGH)
                pass_count++;
            end

            // LL sets the link
            if (item.opcode == 6'h30) begin // LL_OP
                ref_ll_valid = 1'b1;
                ref_ll_addr  = item.address[31:2];
            end
        end

        // Handle stores (non-SC)
        if (item.is_write && item.opcode != 6'h38) begin
            store_count++;
            apply_store(item.opcode, item.address, item.write_data);

            // Any successful store invalidates the LL link
            ref_ll_valid = 1'b0;

            `uvm_info(get_name(), $sformatf(
                "STORE: op=0x%02h addr=0x%08h data=0x%08h (applied to ref model)",
                item.opcode, item.address, item.write_data), UVM_HIGH)
            pass_count++;
        end

        datamemory_coverage.sample();
    endfunction : write_cpu

    //-------------------------------------------------------------------------
    // AHB-side analysis port write — sample AHB coverage and protocol checks
    //-------------------------------------------------------------------------
    function void write_ahb(data_memory_ahb_sequence_item item);
        cov_ahb_wait = item.wait_cycles;

        // Basic protocol check: HSEL should be asserted
        if (!item.hsel) begin
            `uvm_error(get_name(), "AHB TXN received but HSEL was not asserted")
            fail_count++;
        end

        // HTRANS should indicate an active transfer (NONSEQ/SEQ)
        if (item.htrans[1] != 1'b1) begin
            `uvm_error(get_name(), $sformatf(
                "AHB TXN HTRANS=0x%01h (expected active transfer: NONSEQ/SEQ)", item.htrans))
            fail_count++;
        end

        `uvm_info(get_name(), $sformatf(
            "AHB TXN: addr=0x%08h write=%0b size=%0d wait=%0d",
            item.haddr, item.hwrite, item.hsize, item.wait_cycles), UVM_HIGH)
    endfunction : write_ahb

    //-------------------------------------------------------------------------
    // Report Phase — Final Summary
    //-------------------------------------------------------------------------
    function void report_phase(uvm_phase phase);
        super.report_phase(phase);
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        `uvm_info(get_name(), "        data_memory SCOREBOARD SUMMARY                       ", UVM_LOW)
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Total Loads:          %0d", load_count),          UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Total Stores:         %0d", store_count),         UVM_LOW)
        `uvm_info(get_name(), $sformatf("  Alignment Faults:     %0d", fault_count),         UVM_LOW)
        `uvm_info(get_name(), $sformatf("  SC Failures:          %0d", sc_fail_count),       UVM_LOW)
        `uvm_info(get_name(), $sformatf("  SC Successes:         %0d", sc_pass_count),       UVM_LOW)
        `uvm_info(get_name(), $sformatf("  PASS:                 %0d", pass_count),          UVM_LOW)
        `uvm_info(get_name(), $sformatf("  FAIL:                 %0d", fail_count),          UVM_LOW)
        `uvm_info(get_name(), $sformatf("  TOTAL CHECKED:        %0d", pass_count + fail_count), UVM_LOW)
        `uvm_info(get_name(), "============================================================", UVM_LOW)
        // A run that checks nothing must not pass (as instruction_memory and VER-040).
        if (fail_count > 0)
            `uvm_error(get_name(), $sformatf("TEST FAILED with %0d errors", fail_count))
        else if (load_count == 0 || store_count == 0)
            `uvm_error(get_name(), "TEST FAILED: no load or no store was checked")
        else
            `uvm_info(get_name(), "TEST PASSED", UVM_LOW)
    endfunction : report_phase

endclass : data_memory_score_board
`endif // __DATAMEMORYSCOREBOARD__SVH
