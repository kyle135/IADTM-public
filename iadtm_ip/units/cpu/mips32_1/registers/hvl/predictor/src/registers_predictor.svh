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
    // Sizes (D/A/I/T/R/O) come from the enclosing registers_hvl_pkg.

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
    logic [registers_hvl_pkg::T-1:0] pipe_Target;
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
        pipe_Target           = {registers_hvl_pkg::T{1'b0}};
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
    //   Monitor captures inputs before posedge i_clk.
    //   This function models what happens at posedge i_clk:
    //   1. Compute pipeline register outputs (flush overrides stall)
    //   2. Compute read data outputs (from current register state)
    //   3. Update register state (write-back for next cycle)
    //-------------------------------------------------------------------------
    virtual function void write(registers_sequence_item t);
    registers_sequence_item item;
    logic [O-1:0] ra, rb, rc;               // Read addresses this cycle
    begin
        if (!$cast(item, t.clone())) begin
            `uvm_fatal(get_type_name(), "Illegal rhs argument (cast failed)")
        end else begin
            // The RTL reads with the ID addresses, or while stalled with the held RD-stage
            // addresses: the values before this cycle's update in step 2.
            ra = t.rd_stall ? pipe_a_adr : t.id_a_adr;
            rb = t.rd_stall ? pipe_b_adr : t.id_b_adr;
            rc = t.rd_stall ? pipe_c_adr : t.id_c_adr;

            //-------------------------------------------------------------
            // 1. Combinational passthrough outputs (always active)
            //-------------------------------------------------------------
            item.out_id_stall = t.rd_stall;
            item.out_id_flush = t.rd_flush;

            //-------------------------------------------------------------
            // 2. Pipeline Register Outputs
            //    RTL: if (~i_rst_n || rd_flush) clear
            //         else if (~rd_stall) latch
            //         else hold
            //    (predictor runs after reset, so i_rst_n is always 1)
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
                pipe_Target           = {registers_hvl_pkg::T{1'b0}};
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
            // 3. Read Data Outputs (READ_BLOCK in registers.sv)
            //    Every cycle, stalled or not, from the addresses above. A write-back to
            //    the same nonzero address in this cycle is forwarded, as are Hi and Lo.
            //-------------------------------------------------------------
            pipe_a_dat = (t.wb_c_val && (t.wb_c_adr != {O{1'b0}}) && (t.wb_c_adr == ra)) ? t.wb_c_dat : registers[ra];
            pipe_b_dat = (t.wb_c_val && (t.wb_c_adr != {O{1'b0}}) && (t.wb_c_adr == rb)) ? t.wb_c_dat : registers[rb];
            pipe_c_dat = (t.wb_c_val && (t.wb_c_adr != {O{1'b0}}) && (t.wb_c_adr == rc)) ? t.wb_c_dat : registers[rc];
            pipe_h_dat = t.wb_h_val ? t.wb_h_dat : h;
            pipe_l_dat = t.wb_l_val ? t.wb_l_dat : l;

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
            if (t.wb_c_val & (t.wb_c_adr != {O{1'b0}})) begin  // a stall does not block it
                if (t.wb_c_sel[0]) registers[t.wb_c_adr][ 7: 0] = t.wb_c_dat[ 7: 0];
                if (t.wb_c_sel[1]) registers[t.wb_c_adr][15: 8] = t.wb_c_dat[15: 8];
                if (t.wb_c_sel[2]) registers[t.wb_c_adr][23:16] = t.wb_c_dat[23:16];
                if (t.wb_c_sel[3]) registers[t.wb_c_adr][31:24] = t.wb_c_dat[31:24];
            end
            if (t.wb_h_val) h = t.wb_h_dat;
            if (t.wb_l_val) l = t.wb_l_dat;

            expected_port.write(item);
        end
    end
    endfunction : write

endclass : registers_predictor
`endif // __REGISTERS_PREDICTOR__SVH
