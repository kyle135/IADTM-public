//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  InstructionDecoder_Predictor
// Description:  Pure SystemVerilog golden model that mirrors the InstructionDecoder
//               decode logic. No DPI-C needed — the decode is straightforward.
//-----------------------------------------------------------------------------
`ifndef __INSTRUCTIONDECODER_PREDICTOR__SVH
    `define __INSTRUCTIONDECODER_PREDICTOR__SVH
class InstructionDecoder_Predictor extends uvm_subscriber #(InstructionDecoder_SequenceItem);
    typedef InstructionDecoder_Predictor this_type_t;
    `uvm_component_utils(InstructionDecoder_Predictor);
    uvm_analysis_port #(InstructionDecoder_SequenceItem) expected_port;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "InstructionDecoder_Predictor", uvm_component parent = null);
        super.new(name, parent);
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    virtual function void write(InstructionDecoder_SequenceItem t);
    InstructionDecoder_SequenceItem item;
    Op_t   op;
    Func_t func;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            op   = Op_t'(item.Instruction[31:26]);
            func = Func_t'(item.Instruction[5:0]);

            //-------------------------------------------------------------
            // Handle pipeline control
            //-------------------------------------------------------------
            if (item.rd_Flush) begin
                // Flush: all outputs go to reset state
                item.id_Instruction      = '0;
                item.id_InstructionValid = 1'b0;
                item.id_a_adr            = '0;
                item.id_b_adr            = '0;
                item.id_c_adr            = '0;
                item.id_Immediate        = '0;
                item.id_ProgramCounter   = '0;
                item.id_Zero             = 1'b1;
                item.id_Jump             = 1'b0;
                item.id_Target           = '0;
                item.id_Branch           = 1'b0;
            end else if (!item.rd_Stall) begin
                // Normal decode
                item.id_Instruction      = item.Instruction;
                item.id_InstructionValid = item.InstructionValid;
                item.id_a_adr            = item.Instruction[25:21];
                item.id_b_adr            = item.Instruction[20:16];
                // RegDst mux: R-type writes to rd [15:11]; I-type writes to rt [20:16]; JAL writes to $ra
                case (op)
                    SPECIAL, SPECIAL2: item.id_c_adr = item.Instruction[15:11]; // rd field
                    JAL:               item.id_c_adr = 5'd31;                   // $ra
                    default:           item.id_c_adr = item.Instruction[20:16]; // rt field (I-type)
                endcase
                item.id_Immediate        = item.Instruction[15:0];
                item.id_ProgramCounter   = item.ProgramCounter;
                item.id_Zero             = (item.Instruction == 32'b0) ? 1'b1 : 1'b0;

                // Jump decode — matches RTL enum comparisons exactly
                item.id_Jump = (op == J)   ||
                               (op == JAL) ||
                               ((op == SPECIAL) && (func == JR))   ||
                               ((op == SPECIAL) && (func == JALR)) ? 1'b1 : 1'b0;

                item.id_Target = item.Instruction[25:0];

                // Branch decode — matches RTL enum comparisons exactly
                item.id_Branch = (op == BEQ)   ||
                                 (op == BNE)   ||
                                 (op == BLEZ)  ||
                                 (op == BGTZ)  ||
                                 (op == REGIMM)||  // BGEZ, BLTZ, BGEZAL, BLTZAL
                                 (op == BEQL)  ||
                                 (op == BNEL)  ||
                                 (op == BLEZL) ||
                                 (op == BGTZL) ? 1'b1 : 1'b0;
            end
            // If rd_Stall: outputs hold — predictor doesn't update (scoreboard 
            // handles this by not comparing during stall)

            // Stall/Flush passthrough
            item.id_if_Stall = item.rd_Stall;
            item.id_if_Flush = item.rd_Flush;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : InstructionDecoder_Predictor
`endif // __INSTRUCTIONDECODER_PREDICTOR__SVH
