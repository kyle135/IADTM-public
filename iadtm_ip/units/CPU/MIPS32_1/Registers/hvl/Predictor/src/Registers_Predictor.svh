//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  Registers_Predictor
// Description:  Pure SystemVerilog golden model that mirrors the Registers
//               module behavior. Maintains internal state: GPR file (32 regs),
//               Hi/Lo registers, and pipeline register values. Computes
//               expected outputs for each transaction cycle.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_PREDICTOR__SVH
    `define __REGISTERS_PREDICTOR__SVH
class Registers_Predictor extends uvm_subscriber #(Registers_SequenceItem);
    typedef Registers_Predictor this_type_t;
    `uvm_component_utils(Registers_Predictor);
    uvm_analysis_port #(Registers_SequenceItem) expected_port;

    //-------------------------------------------------------------------------
    // Class Parameters
    //-------------------------------------------------------------------------
    parameter integer D = 32;
    parameter integer A = 32;
    parameter integer I = 16;
    parameter integer T = 26;
    parameter integer R = 32;
    parameter integer O = $clog2(R);

    //-------------------------------------------------------------------------
    // Internal State — mirrors the DUT
    //-------------------------------------------------------------------------
    // GPR File
    logic [D-1:0] registers [R-1:0];
    // Hi/Lo Registers
    logic [D-1:0] h, l;
    // Pipeline Register State (for stall hold behavior)
    logic [D-1:0] pipe_Instruction;
    logic         pipe_InstructionValid;
    logic [O-1:0] pipe_a_adr;
    logic [O-1:0] pipe_b_adr;
    logic [O-1:0] pipe_c_adr;
    logic [I-1:0] pipe_Immediate;
    logic [A-1:0] pipe_ProgramCounter;
    logic         pipe_Zero;
    logic         pipe_Jump;
    logic [T-1:0] pipe_Target;
    logic         pipe_Branch;
    // Read Data State (for stall hold behavior)
    logic [D-1:0] pipe_a_dat;
    logic [D-1:0] pipe_b_dat;
    logic [D-1:0] pipe_c_dat;
    logic [D-1:0] pipe_h_dat;
    logic [D-1:0] pipe_l_dat;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "Registers_Predictor", uvm_component parent = null);
        super.new(name, parent);
        // Initialize to reset state
        for (int i = 0; i < R; i++) registers[i] = {D{1'b0}};
        h = {D{1'b0}};
        l = {D{1'b0}};
        pipe_Instruction      = {D{1'b0}};
        pipe_InstructionValid = 1'b0;
        pipe_a_adr            = {O{1'b0}};
        pipe_b_adr            = {O{1'b0}};
        pipe_c_adr            = {O{1'b0}};
        pipe_Immediate        = {I{1'b0}};
        pipe_ProgramCounter   = {A{1'b0}};
        pipe_Zero             = 1'b0;
        pipe_Jump             = 1'b0;
        pipe_Target           = {T{1'b0}};
        pipe_Branch           = 1'b0;
        pipe_a_dat            = {D{1'b0}};
        pipe_b_dat            = {D{1'b0}};
        pipe_c_dat            = {D{1'b0}};
        pipe_h_dat            = {D{1'b0}};
        pipe_l_dat            = {D{1'b0}};
    endfunction : new

    virtual function void build_phase(uvm_phase phase);
    begin
        expected_port = new("expected_port", this);
    end
    endfunction : build_phase

    //-------------------------------------------------------------------------
    // write — computes expected outputs from inputs and internal state
    //
    // Timing model:
    //   Monitor captures inputs before posedge clk.
    //   This function models what happens at posedge clk:
    //   1. Compute pipeline register outputs (flush overrides stall)
    //   2. Compute read data outputs (from current register state)
    //   3. Update register state (write-back for next cycle)
    //-------------------------------------------------------------------------
    virtual function void write(Registers_SequenceItem t);
    Registers_SequenceItem item;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin

            //-------------------------------------------------------------
            // 1. Combinational passthrough outputs (always active)
            //-------------------------------------------------------------
            item.out_id_Stall = t.rd_Stall;
            item.out_id_Flush = t.rd_Flush;

            //-------------------------------------------------------------
            // 2. Pipeline Register Outputs
            //    RTL: if (~rstn || rd_Flush) clear
            //         else if (~rd_Stall) latch
            //         else hold
            //    (predictor runs after reset, so rstn is always 1)
            //-------------------------------------------------------------
            if (t.rd_Flush) begin
                pipe_Instruction      = {D{1'b0}};
                pipe_InstructionValid = 1'b0;
                pipe_a_adr            = {O{1'b0}};
                pipe_b_adr            = {O{1'b0}};
                pipe_c_adr            = {O{1'b0}};
                pipe_Immediate        = {I{1'b0}};
                pipe_ProgramCounter   = {A{1'b0}};
                pipe_Zero             = 1'b0;
                pipe_Jump             = 1'b0;
                pipe_Target           = {T{1'b0}};
                pipe_Branch           = 1'b0;
            end
            else if (~t.rd_Stall) begin
                pipe_Instruction      = t.id_Instruction;
                pipe_InstructionValid = t.id_InstructionValid;
                pipe_a_adr            = t.id_a_adr;
                pipe_b_adr            = t.id_b_adr;
                pipe_c_adr            = t.id_c_adr;
                pipe_Immediate        = t.id_Immediate;
                pipe_ProgramCounter   = t.id_ProgramCounter;
                pipe_Zero             = t.id_Zero;
                pipe_Jump             = t.id_Jump;
                pipe_Target           = t.id_Target;
                pipe_Branch           = t.id_Branch;
            end
            // else: stall — hold previous values

            item.out_rd_Instruction      = pipe_Instruction;
            item.out_rd_InstructionValid = pipe_InstructionValid;
            item.out_rd_a_adr            = pipe_a_adr;
            item.out_rd_b_adr            = pipe_b_adr;
            item.out_rd_c_adr            = pipe_c_adr;
            item.out_rd_Immediate        = pipe_Immediate;
            item.out_rd_ProgramCounter   = pipe_ProgramCounter;
            item.out_rd_Zero             = pipe_Zero;
            item.out_rd_Jump             = pipe_Jump;
            item.out_rd_Target           = pipe_Target;
            item.out_rd_Branch           = pipe_Branch;

            //-------------------------------------------------------------
            // 3. Read Data Outputs
            //    RTL: READ_BLOCK uses async reset (modeled in init)
            //         if (~rd_Stall) read from register file
            //         else hold previous values
            //    Reads use CURRENT state (before write-back in step 4)
            //-------------------------------------------------------------
            if (~t.rd_Stall) begin
                pipe_a_dat = registers[t.id_a_adr];
                pipe_b_dat = registers[t.id_b_adr];
                pipe_c_dat = registers[t.id_c_adr];
                pipe_h_dat = h;
                pipe_l_dat = l;
            end
            // else: stall — hold previous values

            item.out_rd_a_dat = pipe_a_dat;
            item.out_rd_b_dat = pipe_b_dat;
            item.out_rd_c_dat = pipe_c_dat;
            item.out_rd_h_dat = pipe_h_dat;
            item.out_rd_l_dat = pipe_l_dat;

            //-------------------------------------------------------------
            // 4. Write-Back — update state for NEXT cycle
            //    Order after read ensures reads get old value (matches
            //    non-blocking assignment semantics in RTL)
            //-------------------------------------------------------------
            if (t.wb_c_val & ~t.rd_Stall & (t.wb_c_adr != {O{1'b0}})) begin
                if (t.wb_c_sel[0]) registers[t.wb_c_adr][ 7: 0] = t.wb_c_dat[ 7: 0];
                if (t.wb_c_sel[1]) registers[t.wb_c_adr][15: 8] = t.wb_c_dat[15: 8];
                if (t.wb_c_sel[2]) registers[t.wb_c_adr][23:16] = t.wb_c_dat[23:16];
                if (t.wb_c_sel[3]) registers[t.wb_c_adr][31:24] = t.wb_c_dat[31:24];
            end
            if (t.wb_h_val & ~t.rd_Stall) h = t.wb_h_dat;
            if (t.wb_l_val & ~t.rd_Stall) l = t.wb_l_dat;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : Registers_Predictor
`endif // __REGISTERS_PREDICTOR__SVH
