//----------------------------------------------------------------------------- 
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  instruction_decoder_predictor
//----------------------------------------------------------------------------- 
`ifndef __INSTRUCTION_DECODER_PREDICTOR__SVH
    `define __INSTRUCTION_DECODER_PREDICTOR__SVH
class instruction_decoder_predictor extends uvm_subscriber #(instruction_decoder_sequence_item);
    typedef instruction_decoder_predictor this_type_t;
    `uvm_component_utils(instruction_decoder_predictor);
    uvm_analysis_port #(instruction_decoder_sequence_item) expected_port;
    instruction_decoder_sequence_item held;   // Last predicted outputs: a stall holds them

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "instruction_decoder_predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    // Golden model restored from e7a9a0092 (e9f0f445 left a placeholder), with current field names.
    virtual function void write(instruction_decoder_sequence_item t);
    instruction_decoder_sequence_item item;
    Op_t   op;
    Func_t func;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            op   = Op_t'(item.instruction[31:26]);
            func = Func_t'(item.instruction[5:0]);

            //-------------------------------------------------------------
            // Handle pipeline control
            //-------------------------------------------------------------
            if (item.rd_flush) begin
                // Flush: all outputs go to reset state
                item.id_instruction      = '0;
                item.id_instruction_valid = 1'b0;
                item.id_a_adr            = '0;
                item.id_b_adr            = '0;
                item.id_c_adr            = '0;
                item.id_immediate        = '0;
                item.id_program_counter   = '0;
                item.id_zero             = 1'b1;
                item.id_jump             = 1'b0;
                item.id_target           = '0;
                item.id_branch           = 1'b0;
            end else if (!item.rd_stall) begin
                // Normal decode
                item.id_instruction      = item.instruction;
                item.id_instruction_valid = item.instruction_valid;
                item.id_a_adr            = item.instruction[25:21];
                item.id_b_adr            = item.instruction[20:16];
                // RegDst mux: R-type writes to rd [15:11]; I-type writes to rt [20:16]; JAL writes to $ra
                case (op)
                    SPECIAL, SPECIAL2: item.id_c_adr = item.instruction[15:11]; // rd field
                    // SPECIAL3: BSHFL (WSBH, SEB, SEH) writes rd; EXT and INS write rt
                    6'h1F:             item.id_c_adr = (item.instruction[5:0] == 6'h20)
                                                       ? item.instruction[15:11] : item.instruction[20:16];
                    JAL:               item.id_c_adr = 5'd31;                   // $ra
                    default:           item.id_c_adr = item.instruction[20:16]; // rt field (I-type)
                endcase
                item.id_immediate        = item.instruction[15:0];
                item.id_program_counter   = item.program_counter;
                item.id_zero             = (item.instruction == 32'b0) ? 1'b1 : 1'b0;

                // Jump decode — matches RTL enum comparisons exactly
                item.id_jump = (op == J)   ||
                               (op == JAL) ||
                               ((op == SPECIAL) && (func == JR))   ||
                               ((op == SPECIAL) && (func == JALR)) ? 1'b1 : 1'b0;

                item.id_target = item.instruction[25:0];

                // Branch decode — matches RTL enum comparisons exactly
                item.id_branch = (op == BEQ)   ||
                                 (op == BNE)   ||
                                 (op == BLEZ)  ||
                                 (op == BGTZ)  ||
                                 ((op == REGIMM) && (item.instruction[19:18] == 2'b00)) ||  // BLTZ/BGEZ and L/AL/ALL forms; not traps, SYNCI or reserved rt (BUG-054)
                                 (op == BEQL)  ||
                                 (op == BNEL)  ||
                                 (op == BLEZL) ||
                                 (op == BGTZL) ? 1'b1 : 1'b0;
            end
            else if (held != null) begin
                // Stall: the ID/RD register holds its last value
                item.id_instruction       = held.id_instruction;
                item.id_instruction_valid = held.id_instruction_valid;
                item.id_a_adr             = held.id_a_adr;
                item.id_b_adr             = held.id_b_adr;
                item.id_c_adr             = held.id_c_adr;
                item.id_immediate         = held.id_immediate;
                item.id_program_counter   = held.id_program_counter;
                item.id_zero              = held.id_zero;
                item.id_jump              = held.id_jump;
                item.id_target            = held.id_target;
                item.id_branch            = held.id_branch;
            end else begin
                // Stall before any instruction: the reset state, which is the flush state
                item.id_instruction       = '0;
                item.id_instruction_valid = 1'b0;
                item.id_a_adr             = '0;
                item.id_b_adr             = '0;
                item.id_c_adr             = '0;
                item.id_immediate         = '0;
                item.id_program_counter   = '0;
                item.id_zero              = 1'b1;
                item.id_jump              = 1'b0;
                item.id_target            = '0;
                item.id_branch            = 1'b0;
            end
            held = item;

            // Stall/Flush passthrough
            item.id_if_stall = item.rd_stall;
            item.id_if_flush = item.rd_flush;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : instruction_decoder_predictor
`endif // __INSTRUCTION_DECODER_PREDICTOR__SVH
