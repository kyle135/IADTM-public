//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  mips32_1_sequence_random
// Description:  Generates random instruction programs to stress-test the
//               mips32_1 CPU pipeline. Builds random sequences of R-type,
//               I-type, and J-type instructions and executes them.
//-----------------------------------------------------------------------------
`ifndef __MIPS32_1_SEQUENCE_RANDOM__SVH
    `define __MIPS32_1_SEQUENCE_RANDOM__SVH
class mips32_1_sequence_random extends uvm_sequence #(mips32_1_sequence_item);
    typedef mips32_1_sequence_random this_type_t;
    `uvm_object_utils(mips32_1_sequence_random)

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam logic [31:0] BASE_ADDR   = 32'h1FC0_0200; // Reset vector
    localparam int          NUM_PROGRAMS = 5;             // Number of random programs
    localparam int          PROG_LENGTH  = 16;            // instructions per program

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "mips32_1_sequence_random");
        super.new(name);
    endfunction : new

    //-------------------------------------------------------------------------
    // Helper: Generate a random R-type alu instruction
    //-------------------------------------------------------------------------
    function logic [31:0] rand_r_type();
        logic [4:0] rs, rt, rd, shamt;
        logic [5:0] func;
        int func_idx;
        logic [5:0] func_pool [10] = '{
            ADD_FUNC, ADDU_FUNC, SUB_FUNC, SUBU_FUNC,
            AND_FUNC, OR_FUNC,   XOR_FUNC, NOR_FUNC,
            SLT_FUNC, SLTU_FUNC
        };
    begin
        rs  = $urandom_range(1, 15);   // Avoid $zero as source sometimes
        rt  = $urandom_range(1, 15);
        rd  = $urandom_range(1, 15);   // Avoid writing $zero
        shamt = 5'd0;
        func_idx = $urandom_range(0, 9);
        func = func_pool[func_idx];
        return {SPECIAL_OP, rs, rt, rd, shamt, func};
    end
    endfunction : rand_r_type

    //-------------------------------------------------------------------------
    // Helper: Generate a random I-type alu instruction
    //-------------------------------------------------------------------------
    function logic [31:0] rand_i_type();
        logic [4:0]  rs, rt;
        logic [5:0]  op;
        logic [15:0] imm;
        int op_idx;
        logic [5:0] op_pool [6] = '{
            ADDIU_OP, ANDI_OP, ORI_OP, XORI_OP, SLTI_OP, SLTIU_OP
        };
    begin
        rs     = $urandom_range(0, 15);
        rt     = $urandom_range(1, 15); // Destination — avoid $zero
        op_idx = $urandom_range(0, 5);
        op     = op_pool[op_idx];
        imm    = $urandom;
        return {op, rs, rt, imm};
    end
    endfunction : rand_i_type

    //-------------------------------------------------------------------------
    // Helper: Generate a random shift instruction
    //-------------------------------------------------------------------------
    function logic [31:0] rand_shift();
        logic [4:0] rt, rd, shamt;
        logic [5:0] func;
        int func_idx;
        logic [5:0] func_pool [3] = '{SLL_FUNC, SRL_FUNC, SRA_FUNC};
    begin
        rt       = $urandom_range(1, 15);
        rd       = $urandom_range(1, 15);
        shamt    = $urandom_range(0, 31);
        func_idx = $urandom_range(0, 2);
        func     = func_pool[func_idx];
        return {SPECIAL_OP, 5'd0, rt, rd, shamt, func};
    end
    endfunction : rand_shift

    task body();
    mips32_1_sequence_item item;
    logic [31:0] program_mem [$];
    logic [31:0] addr;
    int instr_type;
    begin
        repeat (NUM_PROGRAMS) begin
            program_mem.delete();

            //-------------------------------------------------------------
            // Seed registers with known values (LUI + ORI patterns)
            //-------------------------------------------------------------
            // The immediate must be 16 bits: $urandom_range is 32, so the unsized
            // concatenation kept only the random value and the "LUI"/"ORI" words
            // were random SPECIAL instructions (VER-036).
            // Load $1 with a random value
            program_mem.push_back({LUI_OP, 5'd0, 5'd1, 16'($urandom_range(16'hFFFF, 16'h0000))});
            program_mem.push_back({ORI_OP, 5'd1, 5'd1, 16'($urandom_range(16'hFFFF, 16'h0000))});
            // Load $2 with a random value
            program_mem.push_back({LUI_OP, 5'd0, 5'd2, 16'($urandom_range(16'hFFFF, 16'h0000))});
            program_mem.push_back({ORI_OP, 5'd2, 5'd2, 16'($urandom_range(16'hFFFF, 16'h0000))});
            // Load $3 with a small value for shift amounts
            program_mem.push_back({ADDIU_OP, 5'd0, 5'd3, 16'd7});

            //-------------------------------------------------------------
            // Generate random instructions
            //-------------------------------------------------------------
            for (int i = 0; i < PROG_LENGTH; i++) begin
                instr_type = $urandom_range(0, 2);
                case (instr_type)
                    0: program_mem.push_back(rand_r_type());
                    1: program_mem.push_back(rand_i_type());
                    2: program_mem.push_back(rand_shift());
                endcase
            end

            // Trailing NOP
            program_mem.push_back(32'h0000_0000);

            //-------------------------------------------------------------
            // Load instructions into driver's IMEM
            //-------------------------------------------------------------
            addr = BASE_ADDR;
            foreach (program_mem[i]) begin
                item = mips32_1_sequence_item::type_id::create("item");
                start_item(item);
                item.op      = MIPS_OP_LOAD_IMEM;
                item.address = addr;
                item.data    = program_mem[i];
                finish_item(item);
                addr = addr + 4;
            end

            //-------------------------------------------------------------
            // Execute program
            //-------------------------------------------------------------
            item = mips32_1_sequence_item::type_id::create("run_item");
            start_item(item);
            item.op         = MIPS_OP_RUN;
            item.run_cycles = program_mem.size() * 4 + 30;
            finish_item(item);

            `uvm_info("mips32_1_sequence_random",
                $sformatf("Completed random program (%0d instructions)", program_mem.size()),
                UVM_MEDIUM)
        end
    end
    endtask : body

endclass : mips32_1_sequence_random
`endif // __MIPS32_1_SEQUENCE_RANDOM__SVH
