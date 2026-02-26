//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed 
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  ProgramCounter_Predictor
// Description:  Pure SystemVerilog golden model that mirrors the ProgramCounter
//               next-PC logic. Maintains internal state (expected_pc) and
//               computes the expected next PC for each transaction.
//               No DPI-C needed — the logic is straightforward.
//-----------------------------------------------------------------------------
`ifndef __PROGRAMCOUNTER_PREDICTOR__SVH
    `define __PROGRAMCOUNTER_PREDICTOR__SVH
class ProgramCounter_Predictor extends uvm_subscriber #(ProgramCounter_SequenceItem);
    typedef ProgramCounter_Predictor this_type_t;
    `uvm_component_utils(ProgramCounter_Predictor);
    uvm_analysis_port #(ProgramCounter_SequenceItem) expected_port;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer A = 32;
    localparam [A-1:0] PC_INCREMENT = {{(A-3){1'b0}}, 3'b100};
    localparam [A-1:0] RESET_VECTOR = 'h1FC00000;

    //-------------------------------------------------------------------------
    // Internal State — mirrors the DUT's ProgramCounter register
    //-------------------------------------------------------------------------
    logic [A-1:0] expected_pc;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "ProgramCounter_Predictor", uvm_component parent = null);
        super.new(name, parent);
        expected_pc = RESET_VECTOR;
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // write — computes expected next PC from inputs and internal state
    //
    // Timing model:
    //   Input monitor captures inputs at cycle N (before posedge).
    //   This function computes nextPC from expected_pc and those inputs.
    //   The expected_pc represents the PC that was loaded at the LAST posedge.
    //   The nextPC will be compared against the DUT output at cycle N+1.
    //-------------------------------------------------------------------------
    virtual function void write(ProgramCounter_SequenceItem t);
    ProgramCounter_SequenceItem item;
    logic [A-1:0] nextPC;
    logic [A-1:0] IncrementedPC;
    logic [A-1:0] SignExtendOffset;
    logic [A-1:0] PCOffset;
    logic [A-1:0] BranchAddress;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            //-------------------------------------------------------------
            // Compute next PC — mirrors RTL exactly
            //-------------------------------------------------------------
            IncrementedPC    = expected_pc + PC_INCREMENT;
            SignExtendOffset = {{(A-16){item.Instruction[15]}}, item.Instruction[15:0]};
            PCOffset         = SignExtendOffset << 2;
            BranchAddress    = IncrementedPC + PCOffset;

            if (item.Branch && item.Zero)
                nextPC = BranchAddress;
            else if (item.Jump && ((item.Instruction[31:26] == J_OP) || (item.Instruction[31:26] == JAL_OP)))
                // MIPS32 spec: JumpAddr = {PC+4[31:28], target[25:0], 2'b00}
                nextPC = {IncrementedPC[A-1:A-4], item.Instruction[25:0], 2'b00};
            else if (item.Jump) // JR / JALR — register-based jump
                nextPC = item.JumpTarget;
            else
                nextPC = IncrementedPC;

            // Set expected output and advance internal state
            item.pc_out  = nextPC;
            expected_pc  = nextPC;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : ProgramCounter_Predictor
`endif // __PROGRAMCOUNTER_PREDICTOR__SVH
