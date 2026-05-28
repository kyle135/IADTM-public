//-----------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2018 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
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
    bit clk;
    initial forever #5 clk = ~clk;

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
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // alu Passive Interface (observes alu input/output signals)
    //-------------------------------------------------------------------------
    alu_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) alu_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // program_counter Passive Interface (observes PC signals)
    //-------------------------------------------------------------------------
    program_counter_interface #(
        .A ( A )
    ) pc_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // instruction_decoder Passive Interface (observes ID pipeline signals)
    //-------------------------------------------------------------------------
    instruction_decoder_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) idec_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // registers Passive Interface (observes register file signals)
    //-------------------------------------------------------------------------
    registers_interface #(
        .D ( D ),
        .A ( A ),
        .I ( I ),
        .T ( T ),
        .R ( R ),
        .O ( O )
    ) reg_intf (
        .clk ( clk )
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
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // coprocessor_1 Passive Interface (observes CP1 FPR and control regs)
    //-------------------------------------------------------------------------
    coprocessor_1_interface #(
        .D ( D ),
        .O ( O )
    ) cp1_intf (
        .clk ( clk )
    );

    //-------------------------------------------------------------------------
    // Instruction MMU Passive Interface (u_immu — IF stage address translation)
    //-------------------------------------------------------------------------
    // memory_management_unit_if's rstn lives internally (driven via driver_cb
    // in standalone mode). Here it's only a passive observer of u_immu/u_dmmu,
    // so we mirror the parent CPU's rstn onto dut_if.rstn via an always_comb
    // below; no `.rstn` port connection at instance time.
    memory_management_unit_if #(
        .A ( A )
    ) immu_intf (
        .clk  ( clk            )
    );

    //-------------------------------------------------------------------------
    // Data MMU Passive Interface (u_dmmu — MEM stage address translation)
    //-------------------------------------------------------------------------
    memory_management_unit_if #(
        .A ( A )
    ) dmmu_intf (
        .clk  ( clk            )
    );

    // Mirror the parent CPU's reset into the (now internally-declared) rstn
    // of each MMU interface so passive monitors / assertions see the same
    // reset event the DUT sees.
    always_comb begin
        immu_intf.rstn = mips_intf.rstn;
        dmmu_intf.rstn = mips_intf.rstn;
    end

    // Interface variants without ports keep clk as an internal signal.
    always_comb begin
        datamem_intf.clk = clk;
        instrmem_intf.clk = clk;
    end

    // Bridge top-level UVM interface signals to the split memory interfaces
    // connected to the DUT.
    assign mips_intf.i_HSEL   = instrmem_intf.HSEL;
    assign mips_intf.i_HWRITE = instrmem_intf.HWRITE;
    assign mips_intf.i_HTRANS = instrmem_intf.HTRANS;
    assign mips_intf.i_HSIZE  = instrmem_intf.HSIZE;
    assign mips_intf.i_HPROT  = instrmem_intf.HPROT;
    assign mips_intf.i_HADDR  = instrmem_intf.HADDR;
    assign mips_intf.i_HWDATA = instrmem_intf.HWDATA;
    assign instrmem_intf.HRDATA = mips_intf.i_HRDATA;
    assign instrmem_intf.HREADY = mips_intf.i_HREADY;

    assign mips_intf.d_HSEL   = datamem_intf.HSEL;
    assign mips_intf.d_HWRITE = datamem_intf.HWRITE;
    assign mips_intf.d_HTRANS = datamem_intf.HTRANS;
    assign mips_intf.d_HSIZE  = datamem_intf.HSIZE;
    assign mips_intf.d_HPROT  = datamem_intf.HPROT;
    assign mips_intf.d_HADDR  = datamem_intf.HADDR;
    assign mips_intf.d_HWDATA = datamem_intf.HWDATA;
    assign datamem_intf.HRDATA = mips_intf.d_HRDATA;
    assign datamem_intf.HREADY = mips_intf.d_HREADY;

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
        .clk                ( clk                   ),
        .rstn               ( mips_intf.rstn        ),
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
        .i_HREADY           ( instrmem_intf.HREADY  ),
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
        .d_HREADY           ( datamem_intf.HREADY   )
    );

    //=========================================================================
    // Passive Interface Connections — coprocessor_0
    // Observes the EX-stage CP0 pipeline registers and the CP0 output signals.
    //=========================================================================
    assign cp0_intf.rstn         = mips_intf.rstn;
    assign cp0_intf.cp0_en       = u_dut.ex_cp0_en;
    assign cp0_intf.cp0_we       = u_dut.ex_cp0_we;
    assign cp0_intf.cp0_addr     = u_dut.ex_cp0_adr;
    assign cp0_intf.cp0_wdata    = u_dut.ex_cp0_wdata;
    assign cp0_intf.cp0_tlbop   = u_dut.ex_cp0_tlbop;
    assign cp0_intf.cp0_rdata    = u_dut.cp0_rdata;
    assign cp0_intf.cp0_ready    = u_dut.cp0_ready;
    assign cp0_intf.cp0_usable   = u_dut.cp0_usable;
    assign cp0_intf.tlb_we       = u_dut.tlb_we;
    assign cp0_intf.tlb_index    = u_dut.tlb_index;
    assign cp0_intf.tlb_entry_hi = u_dut.tlb_entry_hi;
    assign cp0_intf.tlb_entry_lo = u_dut.tlb_entry_lo;
    assign cp0_intf.tlb_asid     = u_dut.tlb_asid;

    //=========================================================================
    // Passive Interface Connections — coprocessor_1
    // Observes the EX-stage CP1 pipeline registers, FPR outputs, and CP1
    // control-register interface (CFC1/CTC1 path).
    //=========================================================================
    assign cp1_intf.rstn           = mips_intf.rstn;
    assign cp1_intf.cp1_en         = u_dut.ex_cp1_en;
    assign cp1_intf.cp1_we         = u_dut.ex_cp1_we;
    assign cp1_intf.cp1_addr       = u_dut.ex_cp1_adr;
    assign cp1_intf.cp1_wdata      = u_dut.ex_cp1_wdata;
    assign cp1_intf.cp1_rdata      = u_dut.cp1_rdata;
    assign cp1_intf.cp1_ready      = u_dut.cp1_ready;
    assign cp1_intf.cp1_usable     = u_dut.cp1_usable;
    assign cp1_intf.cp1_ctrl_we    = u_dut.ex_cp1_ctrl_we;
    assign cp1_intf.cp1_ctrl_addr  = u_dut.ex_cp1_ctrl_adr;
    assign cp1_intf.cp1_ctrl_wdata = u_dut.ex_cp1_ctrl_wdata;
    assign cp1_intf.cp1_ctrl_rdata = u_dut.cp1_ctrl_rdata;

    //=========================================================================
    // Passive Interface Connections — Instruction MMU (u_immu)
    // The IMMU always receives a valid request (vaddr_valid=1) and is never
    // a store (is_store=0).  tlb_modified is not generated by the IMMU.
    //=========================================================================
    assign immu_intf.vaddr        = u_dut.if_program_counter;
    assign immu_intf.vaddr_valid  = 1'b1;
    assign immu_intf.is_store     = 1'b0;
    assign immu_intf.asid         = u_dut.tlb_asid;
    assign immu_intf.paddr        = u_dut.if_phys_pc;
    assign immu_intf.paddr_valid  = u_dut.i_paddr_valid;
    assign immu_intf.tlb_miss     = u_dut.i_tlb_miss;
    assign immu_intf.tlb_invalid  = u_dut.i_tlb_invalid;
    assign immu_intf.tlb_modified = 1'b0;
    assign immu_intf.tlb_we       = u_dut.tlb_we;
    assign immu_intf.tlb_index    = u_dut.tlb_index;
    assign immu_intf.tlb_entry_hi = u_dut.tlb_entry_hi;
    assign immu_intf.tlb_entry_lo = u_dut.tlb_entry_lo;

    //=========================================================================
    // Passive Interface Connections — Data MMU (u_dmmu)
    // vaddr_valid mirrors the OR of memory_read/memory_write; is_store mirrors
    // memory_write.  TLB management wires are shared with IMMU.
    //=========================================================================
    assign dmmu_intf.vaddr        = u_dut.memory_address;
    assign dmmu_intf.vaddr_valid  = u_dut.memory_read | u_dut.memory_write;
    assign dmmu_intf.is_store     = u_dut.memory_write;
    assign dmmu_intf.asid         = u_dut.tlb_asid;
    assign dmmu_intf.paddr        = u_dut.memory_phys_address;
    assign dmmu_intf.paddr_valid  = u_dut.d_paddr_valid;
    assign dmmu_intf.tlb_miss     = u_dut.d_tlb_miss;
    assign dmmu_intf.tlb_invalid  = u_dut.d_tlb_invalid;
    assign dmmu_intf.tlb_modified = u_dut.d_tlb_modified;
    assign dmmu_intf.tlb_we       = u_dut.tlb_we;
    assign dmmu_intf.tlb_index    = u_dut.tlb_index;
    assign dmmu_intf.tlb_entry_hi = u_dut.tlb_entry_hi;
    assign dmmu_intf.tlb_entry_lo = u_dut.tlb_entry_lo;

    //=========================================================================
    assign alu_intf.rstn                = mips_intf.rstn;
    // alu Inputs (from RD stage → alu)
    assign alu_intf.rd_instruction      = u_dut.rd_instruction;
    assign alu_intf.rd_instruction_valid = u_dut.rd_instruction_valid;
    assign alu_intf.rd_a_adr            = u_dut.rd_a_adr;
    assign alu_intf.rd_b_adr            = u_dut.rd_b_adr;
    assign alu_intf.rd_c_adr            = u_dut.rd_c_adr;
    assign alu_intf.rd_immediate        = u_dut.rd_immediate;
    assign alu_intf.rd_program_counter   = u_dut.rd_program_counter;
    assign alu_intf.rd_zero             = u_dut.rd_zero;
    assign alu_intf.rd_jump             = u_dut.rd_jump;
    assign alu_intf.rd_target           = u_dut.rd_target;
    assign alu_intf.rd_branch           = u_dut.rd_branch;
    assign alu_intf.rd_a_dat            = u_dut.rd_a_dat;
    assign alu_intf.rd_b_dat            = u_dut.rd_b_dat;
    assign alu_intf.rd_c_dat            = u_dut.rd_c_dat;
    assign alu_intf.rd_h_dat            = u_dut.rd_h_dat;
    assign alu_intf.ex_o_val            = u_dut.ex_o_val;
    assign alu_intf.ex_z_val            = u_dut.ex_z_val;

    //=========================================================================
    // Passive Interface Connections — program_counter
    // Connects program_counter_interface signals to DUT internal PC signals.
    //=========================================================================
    assign pc_intf.rstn                 = mips_intf.rstn;
    // PC Inputs (control signals from RD stage)
    assign pc_intf.instruction          = u_dut.rd_instruction;
    assign pc_intf.zero                 = u_dut.rd_zero;  // Branch comparator output from DUT
    assign pc_intf.jump                 = u_dut.rd_jump;
    assign pc_intf.branch               = u_dut.rd_branch;
    assign pc_intf.jump_target          = u_dut.rd_a_dat;
    assign idec_intf.rstn               = mips_intf.rstn;
    // Pipeline Control
    assign idec_intf.if_stall           = u_dut.if_stall;
    assign idec_intf.if_flush           = u_dut.if_flush;
    assign idec_intf.rd_stall           = u_dut.rd_stall;
    assign idec_intf.rd_flush           = u_dut.rd_flush;
    // IF Stage Inputs
    assign idec_intf.if_instruction     = u_dut.if_instruction;
    assign idec_intf.if_instruction_valid= u_dut.if_instruction_valid;
    assign idec_intf.if_program_counter  = u_dut.if_program_counter;
    // ID Stage Decoded Outputs
    assign idec_intf.id_instruction     = u_dut.id_instruction;
    assign idec_intf.id_instruction_valid= u_dut.id_instruction_valid;
    assign idec_intf.id_a_adr           = u_dut.id_a_adr;
    assign idec_intf.id_b_adr           = u_dut.id_b_adr;
    assign idec_intf.id_c_adr           = u_dut.id_c_adr;
    assign idec_intf.id_immediate       = u_dut.id_immediate;
    assign idec_intf.id_program_counter  = u_dut.id_program_counter;
    assign idec_intf.id_zero            = u_dut.id_zero;
    assign idec_intf.id_jump            = u_dut.id_jump;
    assign idec_intf.id_target          = u_dut.id_target;
    assign idec_intf.id_branch          = u_dut.id_branch;

    //=========================================================================
    // Passive Interface Connections — registers
    // Connects registers_interface to DUT internal register file signals.
    //=========================================================================
    assign reg_intf.rstn                = mips_intf.rstn;
    // Pipeline Control (registers outputs: id_stall/id_flush → DUT: rd_stall/rd_flush)
    assign reg_intf.id_stall            = u_dut.rd_stall;
    assign reg_intf.id_flush            = u_dut.rd_flush;
    // Pipeline Control (registers inputs: rd_stall/rd_flush ← DUT: ex_stall/ex_flush)
    assign reg_intf.rd_stall            = u_dut.ex_stall;
    assign reg_intf.rd_flush            = u_dut.ex_flush;
    // Decoded instruction Inputs (from instruction_decoder → registers)
    assign reg_intf.id_instruction      = u_dut.id_instruction;
    assign reg_intf.id_instruction_valid = u_dut.id_instruction_valid;
    assign reg_intf.id_a_adr            = u_dut.id_a_adr;
    assign reg_intf.id_b_adr            = u_dut.id_b_adr;
    assign reg_intf.id_c_adr            = u_dut.id_c_adr;
    assign reg_intf.id_immediate        = u_dut.id_immediate;
    assign reg_intf.id_program_counter   = u_dut.id_program_counter;
    assign reg_intf.id_zero             = u_dut.id_zero;
    assign reg_intf.id_jump             = u_dut.id_jump;
    assign reg_intf.id_target           = u_dut.id_target;
    assign reg_intf.id_branch           = u_dut.id_branch;
    // Pipeline Register Outputs (registers → RD stage)
    assign reg_intf.rd_instruction      = u_dut.rd_instruction;
    assign reg_intf.rd_instruction_valid = u_dut.rd_instruction_valid;
    assign reg_intf.rd_a_adr            = u_dut.rd_a_adr;
    assign reg_intf.rd_b_adr            = u_dut.rd_b_adr;
    assign reg_intf.rd_c_adr            = u_dut.rd_c_adr;
    assign reg_intf.rd_immediate        = u_dut.rd_immediate;
    assign reg_intf.rd_program_counter   = u_dut.rd_program_counter;
    assign reg_intf.rd_zero             = u_dut.rd_zero;
    assign reg_intf.rd_jump             = u_dut.rd_jump;
    assign reg_intf.rd_target           = u_dut.rd_target;
    assign reg_intf.rd_branch           = u_dut.rd_branch;
    // Register Read Data Outputs
    assign reg_intf.rd_a_dat            = u_dut.rd_a_dat;
    assign reg_intf.rd_b_dat            = u_dut.rd_b_dat;
    assign reg_intf.rd_c_dat            = u_dut.rd_c_dat;
    assign reg_intf.rd_h_dat            = u_dut.rd_h_dat;
    assign reg_intf.rd_l_dat            = u_dut.rd_l_dat;
    // Write-Back Inputs (EX/WB stage → registers)
    assign reg_intf.wb_c_adr            = u_dut.wb_c_adr;
    assign reg_intf.wb_c_dat            = u_dut.wb_c_dat;
    assign reg_intf.wb_c_val            = u_dut.wb_c_val;
    assign reg_intf.wb_c_sel            = u_dut.wb_c_sel;
    assign reg_intf.wb_h_dat            = u_dut.wb_h_dat;
    assign reg_intf.wb_h_val            = u_dut.wb_h_val;
    assign reg_intf.wb_l_dat            = u_dut.wb_l_dat;
    assign reg_intf.wb_l_val            = u_dut.wb_l_val;

    //=========================================================================
    // Reset Generation
    //=========================================================================
    initial begin
        mips_intf.rstn = 1'b0;
        repeat(20) @(posedge clk);
        mips_intf.rstn = 1'b1;
    end

    //=========================================================================
    // UVM Configuration and Test Launch
    //=========================================================================
    initial begin : UVM_LAUNCH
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
        run_test("mips32_1_test");
    end : UVM_LAUNCH

    // UVM pass/fail summary
    final begin : UVM_FINAL_REPORT
        uvm_report_server svr = uvm_report_server::get_server();
        int unsigned n_err = svr.get_severity_count(UVM_ERROR);
        int unsigned n_fat = svr.get_severity_count(UVM_FATAL);
        $display("[mips32_1_tb] UVM Summary: Errors=%0d  Fatals=%0d", n_err, n_fat);
        if (n_err + n_fat == 0)
            $display("[mips32_1_tb] SIMULATION PASS");
        else
            $display("[mips32_1_tb] SIMULATION FAIL — %0d error(s)", n_err + n_fat);
    end : UVM_FINAL_REPORT

endmodule : mips32_1_tb

