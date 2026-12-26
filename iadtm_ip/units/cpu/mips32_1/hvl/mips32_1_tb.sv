//-----------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Module Name:  mips32_1_tb
// Description:  UVM Testbench for mips32_1 top-level CPU verification.
//               Instantiates the DUT and connects:
//                 - mips32_1_interface (active — AHB bus stimulus & monitoring)
//                 - alu_interface (passive — observe alu internals)
//                 - program_counter_interface (passive — observe PC internals)
//                 - instruction_decoder_interface (passive — observe ID internals)
//                 - registers_interface (passive — observe register file internals)
//                 - coprocessor_0_interface (passive — observe CP0 reg-file & TLB)
//                 - coprocessor_1_interface (passive — observe CP1 FPR & FCSR)
//                 - memory_management_unit_if immu_intf (passive — IMMU)
//                 - memory_management_unit_if dmmu_intf (passive — DMMU)
//               All sub-module interfaces are connected via continuous assignments
//               to the DUT's internal signals using hierarchical references.
//-----------------------------------------------------------------------------
`timescale 1ns/1ns
module mips32_1_tb;

    import uvm_pkg::*;
    `include "uvm_macros.svh"
    import mips32_1_hdl_pkg::*;
    import mips32_1_hvl_pkg::*;
    import data_memory_hdl_pkg::*;
    import instruction_memory_hdl_pkg::*;

    //-------------------------------------------------------------------------
    // Parameters
    //-------------------------------------------------------------------------
    localparam int A = 32;
    localparam int D = 32;
    localparam int I = 16;
    localparam int T = 26;
    localparam int R = 32;
    localparam int O = $clog2(R);
    // CP0 cp0_addr is an 8-bit {rd[4:0], sel[2:0]} composite — wider than the
    // 5-bit GPR/FPR address O used by every other passive interface here.
    localparam int OC = 8;

    //-------------------------------------------------------------------------
    // Clock Generation
    //-------------------------------------------------------------------------
    bit i_clk;
    initial forever #5 i_clk = ~i_clk;

    //=========================================================================
    // Interface Instantiations
    //=========================================================================

    //-------------------------------------------------------------------------
    // Top-level mips32_1 Interface (ACTIVE — drives AHB slave responses)
    //-------------------------------------------------------------------------
    mips32_1_interface #(
        .D ( D ),
        .A ( A )
    ) mips_intf (
        .i_clk ( i_clk )
    );
    initial mips_intf.hw_irq = 6'b000000;

    //-------------------------------------------------------------------------
    // alu Passive Interface (observes alu input/output signals)
    //-------------------------------------------------------------------------
    alu_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R )    // O follows from R; overriding it gives a type the virtual handles reject
    ) alu_intf (
        .i_clk ( i_clk )
    );

    //-------------------------------------------------------------------------
    // program_counter Passive Interface (observes PC signals)
    //-------------------------------------------------------------------------
    program_counter_interface #(
        .A ( A )
    ) pc_intf (
        .i_clk ( i_clk )
    );

    //-------------------------------------------------------------------------
    // instruction_decoder Passive Interface (observes ID pipeline signals)
    //-------------------------------------------------------------------------
    instruction_decoder_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R )    // O follows from R; overriding it gives a type the virtual handles reject
    ) idec_intf (
        .i_clk ( i_clk )
    );

    //-------------------------------------------------------------------------
    // registers Passive Interface (observes register file signals)
    //-------------------------------------------------------------------------
    registers_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R )    // O follows from R; overriding it gives a type the virtual handles reject
    ) reg_intf (
        .i_clk ( i_clk )
    );

    //-------------------------------------------------------------------------
    // data_memory Interface (ACTIVE — drives AHB slave responses)
    //-------------------------------------------------------------------------
    data_memory_interface #( .A ( A ), .D ( D ) ) datamem_intf ();

    //-------------------------------------------------------------------------
    // instruction_memory Interface (ACTIVE — drives AHB slave responses)
    //-------------------------------------------------------------------------
    instruction_memory_interface
    #(  //------------------------------------//-----------------------------------------
        // Parameters                        //
        //------------------------------------//-----------------------------------------
        .A          ( A ),
        .D          ( D ))
    instrmem_intf ();

    //-------------------------------------------------------------------------
    // coprocessor_0 Passive Interface (observes CP0 register-file signals)
    //-------------------------------------------------------------------------
    coprocessor_0_interface #(
        .D ( D ),
        .O ( OC )
    ) cp0_intf (
        .i_clk ( i_clk )
    );

    //-------------------------------------------------------------------------
    // coprocessor_1 Passive Interface (observes CP1 FPR and control regs)
    //-------------------------------------------------------------------------
    coprocessor_1_interface #(
        .D ( D ),
        .O ( O )
    ) cp1_intf (
        .i_clk ( i_clk )
    );

    //-------------------------------------------------------------------------
    // Instruction MMU Passive Interface (u_immu — IF stage address translation)
    //-------------------------------------------------------------------------
    // memory_management_unit_if's i_rst_n lives internally (driven via driver_cb
    // in standalone mode). Here it's only a passive observer of u_immu/u_dmmu,
    // so we mirror the parent CPU's i_rst_n onto dut_if.i_rst_n via an always_comb
    // below; no `.i_rst_n` port connection at instance time.
    memory_management_unit_if #(
        .A ( A )
    ) immu_intf (
        .i_clk  ( i_clk            )
    );

    //-------------------------------------------------------------------------
    // Data MMU Passive Interface (u_dmmu — MEM stage address translation)
    //-------------------------------------------------------------------------
    memory_management_unit_if #(
        .A ( A )
    ) dmmu_intf (
        .i_clk  ( i_clk            )
    );

    // Mirror the parent CPU's reset into the (now internally-declared) i_rst_n
    // of each MMU interface so passive monitors / assertions see the same
    // reset event the DUT sees.
    assign immu_intf.i_rst_n = mips_intf.i_rst_n;
    assign dmmu_intf.i_rst_n = mips_intf.i_rst_n;

    // Interface variants without ports keep i_clk as an internal signal.
    always_comb begin
        datamem_intf.i_clk = i_clk;
        instrmem_intf.i_clk = i_clk;
    end

    // Bridge top-level UVM interface signals to the split memory interfaces
    // connected to the DUT.
    always_comb begin
        mips_intf.i_HSEL     = instrmem_intf.HSEL;
        mips_intf.i_HWRITE   = instrmem_intf.HWRITE;
        mips_intf.i_HTRANS   = instrmem_intf.HTRANS;
        mips_intf.i_HSIZE    = instrmem_intf.HSIZE;
        mips_intf.i_HPROT    = instrmem_intf.HPROT;
        mips_intf.i_HADDR    = instrmem_intf.HADDR;
        mips_intf.i_HWDATA   = instrmem_intf.HWDATA;
        instrmem_intf.HRDATA = mips_intf.i_HRDATA;
        instrmem_intf.HREADY = mips_intf.i_HREADY;

        mips_intf.d_HSEL     = datamem_intf.HSEL;
        mips_intf.d_HWRITE   = datamem_intf.HWRITE;
        mips_intf.d_HTRANS   = datamem_intf.HTRANS;
        mips_intf.d_HSIZE    = datamem_intf.HSIZE;
        mips_intf.d_HPROT    = datamem_intf.HPROT;
        mips_intf.d_HADDR    = datamem_intf.HADDR;
        mips_intf.d_HWDATA   = datamem_intf.HWDATA;
        datamem_intf.HRDATA  = mips_intf.d_HRDATA;
        datamem_intf.HREADY  = mips_intf.d_HREADY;

        mips_intf.wb_c_adr   = u_dut.wb_c_adr;
        mips_intf.wb_c_dat   = u_dut.wb_c_dat;
        mips_intf.wb_c_val   = u_dut.wb_c_val;
    end

    //=========================================================================
    // Commit and exception observation (VER-036)
    // An instruction executes in EX and writes back from there. It commits at the edge
    // where it leaves EX (no memory stall) if no exception or ERET redirect is taken in
    // that cycle; an exception cancels it (an interrupted instruction runs again after
    // ERET). EX holds no instruction word, so tb_ex_instr shadows rd_instruction on the
    // same condition as ex_pc and ex_valid. The records are registered at the edge, so
    // the monitor reads, after an edge, what the cycle before it did.
    //=========================================================================
    logic [D-1:0] tb_ex_instr;
    always @(posedge i_clk) begin : COMMIT_OBSERVE
        if (!mips_intf.i_rst_n) begin
            tb_ex_instr                 <= '0;
            mips_intf.commit_valid      <= 1'b0;
            mips_intf.commit_pc         <= '0;
            mips_intf.commit_instr      <= '0;
            mips_intf.commit_wb_val     <= 1'b0;
            mips_intf.commit_wb_adr     <= '0;
            mips_intf.commit_wb_dat     <= '0;
            mips_intf.exc_valid         <= 1'b0;
            mips_intf.eret_valid        <= 1'b0;
            mips_intf.exc_code          <= '0;
            mips_intf.exc_epc           <= '0;
            mips_intf.exc_bd            <= 1'b0;
            mips_intf.exc_bad_vaddr_we  <= 1'b0;
            mips_intf.exc_bad_vaddr     <= '0;
        end
        else begin
            // ex_hold: a memory access or a divide (alu_divide) still holds EX
            mips_intf.commit_valid      <= u_dut.ex_valid && !u_dut.ex_hold && !u_dut.exception_taken;
            mips_intf.commit_pc         <= u_dut.ex_pc;
            mips_intf.commit_instr      <= tb_ex_instr;
            // The GPR write of the committing instruction is the one in its last EX cycle
            // (a load holds wb_c_val through its stall while the data arrives).
            mips_intf.commit_wb_val     <= u_dut.wb_c_val && (u_dut.wb_c_adr != 5'd0);
            mips_intf.commit_wb_adr     <= u_dut.wb_c_adr;
            mips_intf.commit_wb_dat     <= u_dut.wb_c_dat;
            mips_intf.exc_valid         <= u_dut.exception_req;
            mips_intf.eret_valid        <= u_dut.eret_req;
            mips_intf.exc_code          <= u_dut.exc_code;
            mips_intf.exc_epc           <= u_dut.exc_epc;
            mips_intf.exc_bd            <= u_dut.exc_bd;
            mips_intf.exc_bad_vaddr_we  <= u_dut.exc_bad_vaddr_we;
            mips_intf.exc_bad_vaddr     <= u_dut.exc_bad_vaddr;
            if (u_dut.ex_flush)
                tb_ex_instr <= '0;
            else if (!u_dut.ex_hold)
                tb_ex_instr <= u_dut.rd_instruction;
        end
    end : COMMIT_OBSERVE

    //=========================================================================
    // DUT Instantiation
    //=========================================================================
    mips32_1
    #(  .A ( A ),
        .D ( D ),
        .I ( I ),
        .R ( R ),
        .O ( O )
    ) u_dut (
        //---------------------------------------------------------------------
        // Global Signals
        //---------------------------------------------------------------------
        .i_clk                ( i_clk                   ),
        .i_rst_n               ( mips_intf.i_rst_n        ),
        .ll_invalidate         ( 1'b0                     ),
        //---------------------------------------------------------------------
        // AHB-Lite instruction Interface
        //---------------------------------------------------------------------
        .i_HSEL             ( instrmem_intf.HSEL    ),
        .i_HWRITE           ( instrmem_intf.HWRITE  ),
        .i_HTRANS           ( instrmem_intf.HTRANS  ),
        .i_HSIZE            ( instrmem_intf.HSIZE   ),
        .i_HPROT            ( instrmem_intf.HPROT   ),
        .i_HADDR            ( instrmem_intf.HADDR   ),
        .i_HWDATA           ( instrmem_intf.HWDATA  ),
        .i_HRDATA           ( instrmem_intf.HRDATA  ),
        .i_HREADY           ( instrmem_intf.HREADY  ), .i_HRESP(1'b0),
        //---------------------------------------------------------------------
        // AHB-Lite Data Memory Interface
        //---------------------------------------------------------------------
        .d_HSEL             ( datamem_intf.HSEL     ),
        .d_HWRITE           ( datamem_intf.HWRITE   ),
        .d_HTRANS           ( datamem_intf.HTRANS   ),
        .d_HSIZE            ( datamem_intf.HSIZE    ),
        .d_HPROT            ( datamem_intf.HPROT    ),
        .d_HADDR            ( datamem_intf.HADDR    ),
        .d_HWDATA           ( datamem_intf.HWDATA   ),
        .d_HRDATA           ( datamem_intf.HRDATA   ),
        .d_HREADY           ( datamem_intf.HREADY  ), .d_HRESP(1'b0),
        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq             ( mips_intf.hw_irq     ), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .i_iline_hit        ( 1'b0                 ),
        .i_iline_data       ( '0                   ),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

    //=========================================================================
    // Passive Interface Connections — coprocessor_0
    // Observes the EX-stage CP0 pipeline registers and the CP0 output signals.
    //=========================================================================
    always_comb begin
        cp0_intf.i_rst_n         = mips_intf.i_rst_n;
        cp0_intf.cp0_en         = u_dut.ex_cp0_en;
        cp0_intf.cp0_we         = u_dut.ex_cp0_we;
        cp0_intf.cp0_addr       = u_dut.ex_cp0_adr;
        cp0_intf.cp0_wdata      = u_dut.ex_cp0_wdata;
        cp0_intf.cp0_tlbop      = u_dut.ex_cp0_tlbop;
        cp0_intf.cp0_rdata      = u_dut.cp0_rdata;
        cp0_intf.cp0_ready      = u_dut.cp0_ready;
        cp0_intf.cp0_usable     = u_dut.cp0_usable;
        cp0_intf.tlb_we         = u_dut.tlb_we;
        cp0_intf.tlb_index      = u_dut.tlb_index;
        cp0_intf.tlb_entry_hi   = u_dut.tlb_entry_hi;
        cp0_intf.tlb_entry_lo   = u_dut.tlb_entry_lo0;
        cp0_intf.tlb_asid       = u_dut.tlb_asid;
    end

    //=========================================================================
    // Passive Interface Connections — coprocessor_1
    // Observes the EX-stage CP1 pipeline registers, FPR outputs, and CP1
    // control-register interface (CFC1/CTC1 path).
    //=========================================================================
    always_comb begin
        cp1_intf.i_rst_n           = mips_intf.i_rst_n;
        cp1_intf.cp1_en           = u_dut.ex_cp1_en;
        cp1_intf.cp1_we           = u_dut.ex_cp1_we;
        cp1_intf.cp1_addr         = u_dut.ex_cp1_adr;
        cp1_intf.cp1_wdata        = u_dut.ex_cp1_wdata;
        cp1_intf.cp1_rdata        = u_dut.cp1_rdata;
        cp1_intf.cp1_ready        = u_dut.cp1_ready;
        cp1_intf.cp1_usable       = u_dut.cp1_usable;
        cp1_intf.cp1_ctrl_we      = u_dut.ex_cp1_ctrl_we;
        cp1_intf.cp1_ctrl_addr    = u_dut.ex_cp1_ctrl_adr;
        cp1_intf.cp1_ctrl_wdata   = u_dut.ex_cp1_ctrl_wdata;
        cp1_intf.cp1_ctrl_rdata   = u_dut.cp1_ctrl_rdata;
    end

    //=========================================================================
    // Passive Interface Connections — MMUs (u_immu/u_dmmu)
    // Drive via always_comb (not continuous assign) to avoid structural+
    // procedural mixed-driver warnings with interface clocking-block outputs.
    //=========================================================================
    always_comb begin
        // Instruction MMU mirror
        immu_intf.vaddr        = u_dut.if_program_counter;
        immu_intf.vaddr_valid  = 1'b1;
        immu_intf.is_store     = 1'b0;
        immu_intf.asid         = u_dut.tlb_asid;
        immu_intf.paddr        = u_dut.if_phys_pc;
        immu_intf.paddr_valid  = u_dut.i_paddr_valid;
        immu_intf.tlb_miss     = u_dut.i_tlb_miss;
        immu_intf.tlb_invalid  = u_dut.i_tlb_invalid;
        immu_intf.tlb_modified = 1'b0;
        immu_intf.tlb_wcheck   = u_dut.tlb_we;          // TLBWI/TLBWR in EX
        immu_intf.tlb_wdup     = u_dut.tlb_wdup;        // would make two entries match
        immu_intf.tlb_we       = u_dut.tlb_we_commit;   // the write that happens
        immu_intf.tlb_index    = u_dut.tlb_index;
        immu_intf.tlb_entry_hi = u_dut.tlb_entry_hi;
        immu_intf.tlb_entry_lo0 = u_dut.tlb_entry_lo0;
        immu_intf.tlb_entry_lo1 = u_dut.tlb_entry_lo1;
        immu_intf.tlb_page_mask = u_dut.tlb_page_mask;

        // Data MMU mirror
        dmmu_intf.vaddr        = u_dut.memory_address;
        dmmu_intf.vaddr_valid  = u_dut.memory_read | u_dut.memory_write;
        dmmu_intf.is_store     = u_dut.memory_write;
        dmmu_intf.asid         = u_dut.tlb_asid;
        dmmu_intf.paddr        = u_dut.memory_phys_address;
        dmmu_intf.paddr_valid  = u_dut.d_paddr_valid;
        dmmu_intf.tlb_miss     = u_dut.d_tlb_miss;
        dmmu_intf.tlb_invalid  = u_dut.d_tlb_invalid;
        dmmu_intf.tlb_modified = u_dut.d_tlb_modified;
        dmmu_intf.tlb_wcheck   = u_dut.tlb_we;          // TLBWI/TLBWR in EX
        dmmu_intf.tlb_wdup     = u_dut.tlb_wdup;        // would make two entries match
        dmmu_intf.tlb_we       = u_dut.tlb_we_commit;   // the write that happens
        dmmu_intf.tlb_index    = u_dut.tlb_index;
        dmmu_intf.tlb_entry_hi = u_dut.tlb_entry_hi;
        dmmu_intf.tlb_entry_lo0 = u_dut.tlb_entry_lo0;
        dmmu_intf.tlb_entry_lo1 = u_dut.tlb_entry_lo1;
        dmmu_intf.tlb_page_mask = u_dut.tlb_page_mask;
    end

    //=========================================================================
    always_comb begin
        alu_intf.i_rst_n                 = mips_intf.i_rst_n;
        // alu Inputs (from RD stage → alu)
        alu_intf.rd_instruction         = u_dut.rd_instruction;
        alu_intf.rd_instruction_valid   = u_dut.rd_instruction_valid;
        alu_intf.rd_a_adr               = u_dut.rd_a_adr;
        alu_intf.rd_b_adr               = u_dut.rd_b_adr;
        alu_intf.rd_c_adr               = u_dut.rd_c_adr;
        alu_intf.rd_immediate           = u_dut.rd_immediate;
        alu_intf.rd_program_counter     = u_dut.rd_program_counter;
        alu_intf.rd_zero                = u_dut.rd_zero;
        alu_intf.rd_jump                = u_dut.rd_jump;
        alu_intf.rd_target              = u_dut.rd_target;
        alu_intf.rd_branch              = u_dut.rd_branch;
        alu_intf.rd_a_dat               = u_dut.rd_a_dat;
        alu_intf.rd_b_dat               = u_dut.rd_b_dat;
        alu_intf.rd_c_dat               = u_dut.rd_c_dat;
        alu_intf.rd_h_dat               = u_dut.rd_h_dat;
        alu_intf.ex_o_val               = u_dut.ex_o_val;
        alu_intf.ex_z_val               = u_dut.ex_z_val;
    end

    //=========================================================================
    // Passive Interface Connections — program_counter
    // Connects program_counter_interface signals to DUT internal PC signals.
    //=========================================================================
    always_comb begin
        pc_intf.i_rst_n                 = mips_intf.i_rst_n;
        // The ports of u_program_counter
        pc_intf.instruction            = u_dut.u_program_counter.instruction;
        pc_intf.branch_pc              = u_dut.u_program_counter.branch_pc;
        pc_intf.jump                   = u_dut.u_program_counter.jump;
        pc_intf.redirect_fire          = u_dut.u_program_counter.redirect_fire;
        pc_intf.redirect_target        = u_dut.u_program_counter.redirect_target;
        pc_intf.jump_target            = u_dut.u_program_counter.jump_target;
        pc_intf.stall                  = u_dut.u_program_counter.stall;
        pc_intf.exception_taken        = u_dut.u_program_counter.exception_taken;
        pc_intf.exception_vector       = u_dut.u_program_counter.exception_vector;
        pc_intf.branch_target          = u_dut.u_program_counter.branch_target;
        pc_intf.program_counter        = u_dut.u_program_counter.o_program_counter;

        idec_intf.i_rst_n              = mips_intf.i_rst_n;
        // Pipeline Control
        idec_intf.if_stall            = u_dut.if_stall;
        idec_intf.if_flush            = u_dut.if_flush;
        idec_intf.rd_stall            = u_dut.rd_stall;
        idec_intf.rd_flush            = u_dut.rd_flush;
        // IF Stage Inputs
        idec_intf.if_instruction      = u_dut.if_instruction;
        idec_intf.if_instruction_valid= u_dut.if_instruction_valid;
        idec_intf.if_program_counter  = u_dut.if_program_counter;
        // ID Stage Decoded Outputs
        idec_intf.id_instruction      = u_dut.id_instruction;
        idec_intf.id_instruction_valid= u_dut.id_instruction_valid;
        idec_intf.id_a_adr            = u_dut.id_a_adr;
        idec_intf.id_b_adr            = u_dut.id_b_adr;
        idec_intf.id_c_adr            = u_dut.id_c_adr;
        idec_intf.id_immediate        = u_dut.id_immediate;
        idec_intf.id_program_counter  = u_dut.id_program_counter;
        idec_intf.id_zero             = u_dut.id_zero;
        idec_intf.id_jump             = u_dut.id_jump;
        idec_intf.id_target           = u_dut.id_target;
        idec_intf.id_branch           = u_dut.id_branch;
    end

    //=========================================================================
    // Passive Interface Connections — registers
    // Connects registers_interface to DUT internal register file signals.
    //=========================================================================
    always_comb begin
        reg_intf.i_rst_n                 = mips_intf.i_rst_n;
        // Pipeline Control (registers outputs: id_stall/id_flush → DUT: rd_stall/rd_flush)
        reg_intf.id_stall               = u_dut.rd_stall;
        reg_intf.id_flush               = u_dut.rd_flush;
        // Pipeline Control (registers inputs: rd_stall/rd_flush ← DUT: ex_stall/ex_flush)
        reg_intf.rd_stall               = u_dut.ex_stall;
        reg_intf.rd_flush               = u_dut.ex_flush;
        // Decoded instruction Inputs (from instruction_decoder → registers)
        reg_intf.id_instruction         = u_dut.id_instruction;
        reg_intf.id_instruction_valid   = u_dut.id_instruction_valid;
        reg_intf.id_a_adr               = u_dut.id_a_adr;
        reg_intf.id_b_adr               = u_dut.id_b_adr;
        reg_intf.id_c_adr               = u_dut.id_c_adr;
        reg_intf.id_immediate           = u_dut.id_immediate;
        reg_intf.id_program_counter     = u_dut.id_program_counter;
        reg_intf.id_zero                = u_dut.id_zero;
        reg_intf.id_jump                = u_dut.id_jump;
        reg_intf.id_target              = u_dut.id_target;
        reg_intf.id_branch              = u_dut.id_branch;
        // Pipeline Register Outputs (registers → RD stage)
        reg_intf.rd_instruction         = u_dut.rd_instruction;
        reg_intf.rd_instruction_valid   = u_dut.rd_instruction_valid;
        reg_intf.rd_a_adr               = u_dut.rd_a_adr;
        reg_intf.rd_b_adr               = u_dut.rd_b_adr;
        reg_intf.rd_c_adr               = u_dut.rd_c_adr;
        reg_intf.rd_immediate           = u_dut.rd_immediate;
        reg_intf.rd_program_counter     = u_dut.rd_program_counter;
        reg_intf.rd_zero                = u_dut.rd_zero;
        reg_intf.rd_jump                = u_dut.rd_jump;
        reg_intf.rd_target              = u_dut.rd_target;
        reg_intf.rd_branch              = u_dut.rd_branch;
        // Register Read Data Outputs
        reg_intf.rd_a_dat               = u_dut.rd_a_dat;
        reg_intf.rd_b_dat               = u_dut.rd_b_dat;
        reg_intf.rd_c_dat               = u_dut.rd_c_dat;
        reg_intf.rd_h_dat               = u_dut.rd_h_dat;
        reg_intf.rd_l_dat               = u_dut.rd_l_dat;
        // Write-Back Inputs (EX/WB stage → registers)
        reg_intf.wb_c_adr               = u_dut.wb_c_adr;
        reg_intf.wb_c_dat               = u_dut.wb_c_dat;
        reg_intf.wb_c_val               = u_dut.wb_c_val;
        reg_intf.wb_c_sel               = u_dut.wb_c_sel;
        reg_intf.wb_h_dat               = u_dut.wb_h_dat;
        reg_intf.wb_h_val               = u_dut.wb_h_val;
        reg_intf.wb_l_dat               = u_dut.wb_l_dat;
        reg_intf.wb_l_val               = u_dut.wb_l_val;
    end

    //=========================================================================
    // Reset Generation
    //=========================================================================
    initial begin
        mips_intf.i_rst_n = 1'b0;
        repeat(20) @(posedge i_clk);
        mips_intf.i_rst_n = 1'b1;
    end

    //=========================================================================
    // UVM Configuration and Test Launch
    //=========================================================================
    initial begin : UVM_LAUNCH
        string test_name;
        //---------------------------------------------------------------------
        // Waveform Dump
        //---------------------------------------------------------------------
        $dumpfile("mips32_1.vcd");
        $dumpvars(0, mips32_1_tb);
        $dumpon;

        //---------------------------------------------------------------------
        // Set Virtual Interfaces in config_db
        //---------------------------------------------------------------------
        // Top-level active interface
        uvm_config_db#(virtual mips32_1_interface)::set(
            null, "*", "mips_intf", mips_intf);
        // Passive sub-module interfaces
        uvm_config_db#(virtual alu_interface)::set(
            null, "*", "alu_intf", alu_intf);
        uvm_config_db#(virtual program_counter_interface)::set(
            null, "*", "pc_intf", pc_intf);
        uvm_config_db#(virtual instruction_decoder_interface)::set(
            null, "*", "id_intf", idec_intf);
        uvm_config_db#(virtual registers_interface)::set(
            null, "*", "reg_intf", reg_intf);
        // data_memory and instruction_memory interfaces for UVM agents
        uvm_config_db#(virtual data_memory_interface)::set(
            null, "*", "datamem_intf", datamem_intf);
        uvm_config_db#(virtual instruction_memory_interface)::set(
            null, "*", "instrmem_intf", instrmem_intf);
        // Passive coprocessor interfaces
        uvm_config_db#(virtual coprocessor_0_interface)::set(
            null, "*", "cp0_intf", cp0_intf);
        uvm_config_db#(virtual coprocessor_1_interface)::set(
            null, "*", "cp1_intf", cp1_intf);
        // Passive MMU interfaces — distinct keys so the environment can route
        // each to its specific agent scope (both monitors look for key "vif")
        uvm_config_db#(virtual memory_management_unit_if)::set(
            null, "*", "immu_vif", immu_intf);
        uvm_config_db#(virtual memory_management_unit_if)::set(
            null, "*", "dmmu_vif", dmmu_intf);

        //---------------------------------------------------------------------
        // Launch UVM Test
        //---------------------------------------------------------------------
        if (!$value$plusargs("UVM_TESTNAME=%s", test_name)) begin
            test_name = "mips32_1_test";
        end
        run_test(test_name);
    end : UVM_LAUNCH

    // Pass/fail verdict is emitted by mips32_1_test::report_phase (a real UVM
    // phase with the report server populated). An SV `final` block cannot be
    // used for this: uvm_report_server::get_server() returns 0 counts there and
    // would print a false "SIMULATION PASS" even with active UVM_ERRORs.

endmodule : mips32_1_tb

