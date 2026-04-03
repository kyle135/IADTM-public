//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module Name:  registers_predictor
// Description:  Pure SystemVerilog golden model that mirrors the registers
//               module behavior. Maintains internal state: GPR file (32 regs),
//               Hi/Lo registers, and pipeline register values. Computes
//               expected outputs for each transaction cycle.
//-----------------------------------------------------------------------------
`ifndef __REGISTERS_PREDICTOR__SVH
    `define __REGISTERS_PREDICTOR__SVH
class registers_predictor extends uvm_subscriber #(registers_sequence_item);
    typedef registers_predictor this_type_t;
    `uvm_component_utils(registers_predictor);
    uvm_analysis_port #(registers_sequence_item) expected_port;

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
    // Hi/Lo registers
    logic [D-1:0] h, l;
    // Pipeline Register State (for stall hold behavior)
    logic [D-1:0] pipe_instruction;
    logic         pipe_instructionValid;
    logic [O-1:0] pipe_a_adr;
    logic [O-1:0] pipe_b_adr;
    logic [O-1:0] pipe_c_adr;
    logic [I-1:0] pipe_Immediate;
    logic [A-1:0] pipe_program_counter;
    logic         pipe_zero;
    logic         pipe_jump;
    logic [T-1:0] pipe_Target;
    logic         pipe_branch;
    // Read Data State (for stall hold behavior)
    logic [D-1:0] pipe_a_dat;
    logic [D-1:0] pipe_b_dat;
    logic [D-1:0] pipe_c_dat;
    logic [D-1:0] pipe_h_dat;
    logic [D-1:0] pipe_l_dat;

    //-------------------------------------------------------------------------
    // Class Methods
    //-------------------------------------------------------------------------
    function new(string name = "registers_predictor", uvm_component parent = null);
        super.new(name, parent);
        // Initialize to reset state
        for (int i = 0; i < R; i++) registers[i] = {D{1'b0}};
        h = {D{1'b0}};
        l = {D{1'b0}};
        pipe_instruction      = {D{1'b0}};
        pipe_instructionValid = 1'b0;
        pipe_a_adr            = {O{1'b0}};
        pipe_b_adr            = {O{1'b0}};
        pipe_c_adr            = {O{1'b0}};
        pipe_Immediate        = {I{1'b0}};
        pipe_program_counter   = {A{1'b0}};
        pipe_zero             = 1'b0;
        pipe_jump             = 1'b0;
        pipe_Target           = {T{1'b0}};
        pipe_branch           = 1'b0;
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
    virtual function void write(registers_sequence_item t);
    registers_sequence_item item;
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin

            //-------------------------------------------------------------
            // 1. Combinational passthrough outputs (always active)
            //-------------------------------------------------------------
            item.out_id_stall = t.rd_stall;
            item.out_id_flush = t.rd_flush;

            //-------------------------------------------------------------
            // 2. Pipeline Register Outputs
            //    RTL: if (~rstn || rd_flush) clear
            //         else if (~rd_stall) latch
            //         else hold
            //    (predictor runs after reset, so rstn is always 1)
            //-------------------------------------------------------------
            if (t.rd_flush) begin
                pipe_instruction      = {D{1'b0}};
                pipe_instructionValid = 1'b0;
                pipe_a_adr            = {O{1'b0}};
                pipe_b_adr            = {O{1'b0}};
                pipe_c_adr            = {O{1'b0}};
                pipe_Immediate        = {I{1'b0}};
                pipe_program_counter   = {A{1'b0}};
                pipe_zero             = 1'b0;
                pipe_jump             = 1'b0;
                pipe_Target           = {T{1'b0}};
                pipe_branch           = 1'b0;
            end
            else if (~t.rd_stall) begin
                pipe_instruction      = t.id_instruction;
                pipe_instructionValid = t.id_instruction_valid;
                pipe_a_adr            = t.id_a_adr;
                pipe_b_adr            = t.id_b_adr;
                pipe_c_adr            = t.id_c_adr;
                pipe_Immediate        = t.id_immediate;
                pipe_program_counter   = t.id_program_counter;
                pipe_zero             = t.id_zero;
                pipe_jump             = t.id_jump;
                pipe_Target           = t.id_target;
                pipe_branch           = t.id_branch;
            end
            // else: stall — hold previous values

            item.out_rd_instruction      = pipe_instruction;
            item.out_rd_instruction_valid = pipe_instructionValid;
            item.out_rd_a_adr            = pipe_a_adr;
            item.out_rd_b_adr            = pipe_b_adr;
            item.out_rd_c_adr            = pipe_c_adr;
            item.out_rd_immediate        = pipe_Immediate;
            item.out_rd_program_counter   = pipe_program_counter;
            item.out_rd_zero             = pipe_zero;
            item.out_rd_jump             = pipe_jump;
            item.out_rd_target           = pipe_Target;
            item.out_rd_branch           = pipe_branch;

            //-------------------------------------------------------------
            // 3. Read Data Outputs
            //    RTL: READ_BLOCK uses async reset (modeled in init)
            //         if (~rd_stall) read from register file
            //         else hold previous values
            //    Reads use CURRENT state (before write-back in step 4)
            //-------------------------------------------------------------
            if (~t.rd_stall) begin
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
            if (t.wb_c_val & ~t.rd_stall & (t.wb_c_adr != {O{1'b0}})) begin
                if (t.wb_c_sel[0]) registers[t.wb_c_adr][ 7: 0] = t.wb_c_dat[ 7: 0];
                if (t.wb_c_sel[1]) registers[t.wb_c_adr][15: 8] = t.wb_c_dat[15: 8];
                if (t.wb_c_sel[2]) registers[t.wb_c_adr][23:16] = t.wb_c_dat[23:16];
                if (t.wb_c_sel[3]) registers[t.wb_c_adr][31:24] = t.wb_c_dat[31:24];
            end
            if (t.wb_h_val & ~t.rd_stall) h = t.wb_h_dat;
            if (t.wb_l_val & ~t.rd_stall) l = t.wb_l_dat;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : registers_predictor
`endif // __REGISTERS_PREDICTOR__SVH
