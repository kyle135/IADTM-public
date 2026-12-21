//---------------------------------------------------------------------------------------
// Licensing:    Copyright (c) 2018 Kyle D. Gilsdorf (It's All Digital To Me).
//               SPDX-License-Identifier: CERN-OHL-P-2.0
// Company:      It's All Digital To Me
// Author:       Kyle D. Gilsdorf
// Module Name:  mips32_1_assert_tb
// Description:  Assertion-oriented directed smoke testbench for environments
//               without SV verification randomization/constraint features.
//---------------------------------------------------------------------------------------
`timescale 1ns/1ns
`default_nettype wire

module mips32_1_assert_tb;
    import coprocessor_0_hdl_pkg::*;

    localparam int A = 32;
    localparam int D = 32;

    logic         i_clk;
    logic         i_rst_n;

    logic         i_HSEL;
    logic         i_HWRITE;
    logic [  1:0] i_HTRANS;
    logic [  2:0] i_HSIZE;
    logic [  3:0] i_HPROT;
    logic [A-1:0] i_HADDR;
    logic [D-1:0] i_HWDATA;
    logic [D-1:0] i_HRDATA;
    logic         i_HREADY;

    logic         d_HSEL;
    logic         d_HWRITE;
    logic [  1:0] d_HTRANS;
    logic [  2:0] d_HSIZE;
    logic [  3:0] d_HPROT;
    logic [A-1:0] d_HADDR;
    logic [D-1:0] d_HWDATA;
    logic [D-1:0] d_HRDATA;
    logic         d_HREADY;

    logic [  5:0] hw_irq;
    int           fail_count;
    logic [4:0]   f_exc_code;
    logic [A-1:0] f_exc_epc;
    logic         f_exc_bd;
    logic         f_exc_bad_vaddr_we;
    logic [A-1:0] f_exc_bad_vaddr;
    logic         f_exc_tlb_refill;

    // 100 MHz equivalent clock.
    initial i_clk = 1'b0;
    always #5ns i_clk = ~i_clk;

    task automatic clear_exl;
    begin
        force u_dut.eret_req      = 1'b1;
        @(posedge i_clk);
        #1step;
        force u_dut.eret_req      = 1'b0;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b0) begin
            $display("[mips32_1_assert_tb] FAIL: EXL clear after ERET");
            fail_count++;
        end
    end
    endtask

    task automatic inject_exception_check(
        input string      name,
        input logic [4:0] code,
        input logic       badv_we,
        input logic [A-1:0] badv,
        input logic       tlb_refill
    );
        logic [A-1:0] epc;
        int           case_fail_start;
    begin
        epc = 32'h8000_1000 + {27'h0, code};
        case_fail_start = fail_count;

        clear_exl();

        f_exc_code         = code;
        f_exc_epc          = epc;
        f_exc_bd           = 1'b0;
        f_exc_bad_vaddr_we = badv_we;
        f_exc_bad_vaddr    = badv;
        f_exc_tlb_refill   = tlb_refill;

        force u_dut.exc_code         = f_exc_code;
        force u_dut.exc_epc          = f_exc_epc;
        force u_dut.exc_bd           = f_exc_bd;
        force u_dut.exc_bad_vaddr_we = f_exc_bad_vaddr_we;
        force u_dut.exc_bad_vaddr    = f_exc_bad_vaddr;
        force u_dut.exc_tlb_refill   = f_exc_tlb_refill;
        force u_dut.exception_req    = 1'b1;

        @(posedge i_clk);
        #1step;

        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: %s EXL not set", name);
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== code) begin
            $display("[mips32_1_assert_tb] FAIL: %s ExcCode mismatch (got %0d exp %0d)",
                     name,
                     u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB],
                     code);
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_epc !== epc) begin
            $display("[mips32_1_assert_tb] FAIL: %s EPC mismatch (got 0x%08x exp 0x%08x)",
                     name,
                     u_dut.g_cp0.u_coprocessor_0.r_cp0.r_epc,
                     epc);
            fail_count++;
        end
        if (badv_we && (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_badvaddr !== badv)) begin
            $display("[mips32_1_assert_tb] FAIL: %s BadVAddr mismatch (got 0x%08x exp 0x%08x)",
                     name,
                     u_dut.g_cp0.u_coprocessor_0.r_cp0.r_badvaddr,
                     badv);
            fail_count++;
        end

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: %s", name);

        force u_dut.exception_req    = 1'b0;
        release u_dut.exc_tlb_refill;
        release u_dut.exc_bad_vaddr;
        release u_dut.exc_bad_vaddr_we;
        release u_dut.exc_bd;
        release u_dut.exc_epc;
        release u_dut.exc_code;

        @(posedge i_clk);
    end
    endtask

    task automatic check_mfhc1_mthc1;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Hold EX-stage CP1 controls while we drive directed writes/reads. Status.FR = 1
        // (64-bit FPRs): MTHC1/MFHC1 use the high lane of FPR[fs].
        force u_dut.cp0_status_fr  = 1'b1;
        force u_dut.ex_cp1_en      = 1'b1;
        force u_dut.ex_cp1_we      = 1'b0;
        force u_dut.ex_cp1_hi_we   = 1'b0;
        force u_dut.ex_cp1_hi_read = 1'b0;
        force u_dut.ex_cp1_adr     = 5'd7;
        force u_dut.ex_cp1_wdata   = 32'h0000_0000;

        // MTC1 low-half write.
        force u_dut.ex_cp1_wdata = 32'h1122_3344;
        force u_dut.ex_cp1_we    = 1'b1;
        @(posedge i_clk);
        #1step;

        // MTHC1 upper-half write.
        force u_dut.ex_cp1_we    = 1'b0;
        force u_dut.ex_cp1_hi_we = 1'b1;
        force u_dut.ex_cp1_wdata = 32'hAABB_CCDD;
        @(posedge i_clk);
        #1step;

        // MFC1 read (low half).
        force u_dut.ex_cp1_hi_we   = 1'b0;
        force u_dut.ex_cp1_hi_read = 1'b0;
        #1step;
        if (u_dut.cp1_rdata !== 32'h1122_3344) begin
            $display("[mips32_1_assert_tb] FAIL: MFC1 low-half read mismatch (got 0x%08x exp 0x11223344)",
                     u_dut.cp1_rdata);
            fail_count++;
        end

        // MFHC1 read (upper half).
        force u_dut.ex_cp1_hi_read = 1'b1;
        #1step;
        if (u_dut.cp1_rdata !== 32'hAABB_CCDD) begin
            $display("[mips32_1_assert_tb] FAIL: MFHC1 upper-half read mismatch (got 0x%08x exp 0xAABBCCDD)",
                     u_dut.cp1_rdata);
            fail_count++;
        end

        // Return to low-half read and verify low-half remained intact.
        force u_dut.ex_cp1_hi_read = 1'b0;
        #1step;
        if (u_dut.cp1_rdata !== 32'h1122_3344) begin
            $display("[mips32_1_assert_tb] FAIL: MTHC1 clobbered low half (got 0x%08x exp 0x11223344)",
                     u_dut.cp1_rdata);
            fail_count++;
        end

        // Status.FR = 0 (even/odd pairs): MTHC1 $f6 writes FPR[7], MFHC1 $f6 reads it, and
        // the high lane of FPR[6] and FPR[7] is not touched.
        force u_dut.cp0_status_fr = 1'b0;
        force u_dut.ex_cp1_adr    = 5'd6;
        force u_dut.ex_cp1_wdata  = 32'h5566_7788;
        force u_dut.ex_cp1_hi_we  = 1'b1;
        @(posedge i_clk);
        #1step;
        force u_dut.ex_cp1_hi_we   = 1'b0;
        force u_dut.ex_cp1_hi_read = 1'b1;
        #1step;
        if (u_dut.cp1_rdata !== 32'h5566_7788 || u_dut.u_coprocessor_1.fpr[7] !== 32'h5566_7788) begin
            $display("[mips32_1_assert_tb] FAIL: FR=0 MTHC1/MFHC1 $f6 -> FPR[7] (read 0x%08x, FPR[7] 0x%08x)",
                     u_dut.cp1_rdata, u_dut.u_coprocessor_1.fpr[7]);
            fail_count++;
        end
        if (u_dut.u_coprocessor_1.fpr_hi[7] !== 32'hAABB_CCDD || u_dut.u_coprocessor_1.fpr_hi[6] !== 32'h0) begin
            $display("[mips32_1_assert_tb] FAIL: FR=0 MTHC1 wrote a high lane (hi[6] 0x%08x, hi[7] 0x%08x)",
                     u_dut.u_coprocessor_1.fpr_hi[6], u_dut.u_coprocessor_1.fpr_hi[7]);
            fail_count++;
        end

        release u_dut.cp0_status_fr;
        release u_dut.ex_cp1_wdata;
        release u_dut.ex_cp1_adr;
        release u_dut.ex_cp1_hi_read;
        release u_dut.ex_cp1_hi_we;
        release u_dut.ex_cp1_we;
        release u_dut.ex_cp1_en;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: MFHC1/MTHC1 upper-half semantics (FR = 1 and FR = 0)");
    end
    endtask

    task automatic check_bc1t_bc1f;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Drive RD-stage COP1 BC format directly to validate branch condition logic.
        force u_dut.rd_jump              = 1'b0;
        force u_dut.rd_instruction_valid = 1'b1;

        // BC1T cc=0, FCC0=1 -> taken.
        force u_dut.cp1_fcc         = 8'b0000_0001;
        force u_dut.rd_instruction   = {6'b010001, 5'b01000, 5'b00001, 16'h0004};
        #1step;
        if (u_dut.rd_branch_zero !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: BC1T condition eval expected taken");
            fail_count++;
        end

        // BC1F cc=0, FCC0=0 -> taken.
        force u_dut.cp1_fcc         = 8'b0000_0000;
        force u_dut.rd_instruction   = {6'b010001, 5'b01000, 5'b00000, 16'h0004};
        #1step;
        if (u_dut.rd_branch_zero !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: BC1F condition eval expected taken");
            fail_count++;
        end

        // BC1T cc=0, FCC0=0 -> not taken.
        force u_dut.cp1_fcc         = 8'b0000_0000;
        force u_dut.rd_instruction   = {6'b010001, 5'b01000, 5'b00001, 16'h0004};
        #1step;
        if (u_dut.rd_branch_zero !== 1'b0) begin
            $display("[mips32_1_assert_tb] FAIL: BC1T condition eval expected not taken");
            fail_count++;
        end

        release u_dut.rd_instruction;
        release u_dut.cp1_fcc;
        release u_dut.rd_instruction_valid;
        release u_dut.rd_jump;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: BC1T/BC1F branch condition decode");
    end
    endtask

    task automatic check_jal_link;
        int          case_fail_start;
    begin
        case_fail_start = fail_count;

        // Drive RD-stage JAL shape directly and verify committed link write semantics.
        force u_dut.rd_instruction_valid = 1'b1;
        force u_dut.rd_instruction       = {6'b000011, 26'h0000000};
        // ALU boundary observes rd_program_counter one word ahead of rd_instruction.
        force u_dut.rd_program_counter   = 32'hBFC0_0204;
        force u_dut.rd_c_adr             = 5'd31;

        // Keep higher-priority WB sources idle for deterministic observation.
        force u_dut.ex_cp0_mfc      = 1'b0;
        force u_dut.ex_cp1_mfc      = 1'b0;
        force u_dut.ex_cp1_ctrl_mfc = 1'b0;
        force u_dut.ex_lui          = 1'b0;
        force u_dut.ex_mem_read     = 1'b0;
        force u_dut.exception_taken = 1'b0;

        @(posedge i_clk);
        #1step;

        if (u_dut.ex_c_val !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: JAL did not assert ex_c_val");
            fail_count++;
        end
        if (u_dut.ex_c_adr !== 5'd31) begin
            $display("[mips32_1_assert_tb] FAIL: JAL ex_c_adr mismatch (got %0d exp 31)",
                     u_dut.ex_c_adr);
            fail_count++;
        end
        if (u_dut.ex_c_dat !== 32'hBFC0_0208) begin
            $display("[mips32_1_assert_tb] FAIL: JAL ex_c_dat mismatch (got 0x%08x exp 0xBFC00208)",
                     u_dut.ex_c_dat);
            fail_count++;
        end
        if (u_dut.wb_c_val !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: JAL did not assert wb_c_val");
            fail_count++;
        end
        if (u_dut.wb_c_adr !== 5'd31) begin
            $display("[mips32_1_assert_tb] FAIL: JAL wb_c_adr mismatch (got %0d exp 31)",
                     u_dut.wb_c_adr);
            fail_count++;
        end
        if (u_dut.wb_c_dat !== 32'hBFC0_0208) begin
            $display("[mips32_1_assert_tb] FAIL: JAL wb_c_dat mismatch (got 0x%08x exp 0xBFC00208)",
                     u_dut.wb_c_dat);
            fail_count++;
        end

        release u_dut.exception_taken;
        release u_dut.ex_mem_read;
        release u_dut.ex_lui;
        release u_dut.ex_cp1_ctrl_mfc;
        release u_dut.ex_cp1_mfc;
        release u_dut.ex_cp0_mfc;
        release u_dut.rd_c_adr;
        release u_dut.rd_program_counter;
        release u_dut.rd_instruction;
        release u_dut.rd_instruction_valid;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: JAL link write semantics ($ra=PC+8)");
    end
    endtask

    task automatic check_lwc1_swc1;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Prime CP1 register 9 low half with a known value.
        force u_dut.ex_cp1_en      = 1'b1;
        force u_dut.ex_cp1_we      = 1'b1;
        force u_dut.ex_cp1_hi_we   = 1'b0;
        force u_dut.ex_cp1_hi_read = 1'b0;
        force u_dut.ex_cp1_adr     = 5'd9;
        force u_dut.ex_cp1_wdata   = 32'hCAFE_BABE;
        force u_dut.ex_cp1_lwc1    = 1'b0;
        force u_dut.ex_cp1_swc1    = 1'b0;
        @(posedge i_clk);
        #1step;

        // LWC1 path: memory_read_data should be written into CP1 register 9.
        force u_dut.ex_cp1_we      = 1'b0;
        force u_dut.ex_cp1_lwc1    = 1'b1;
        force u_dut.ex_mem_read    = 1'b1;
        force u_dut.memory_stall   = 1'b0;
        force u_dut.exception_taken = 1'b0;
        force u_dut.memory_read_data = 32'hDEAD_BEEF;
        force u_dut.ex_cp0_mfc     = 1'b0;
        force u_dut.ex_cp1_mfc     = 1'b0;
        force u_dut.ex_cp1_ctrl_mfc = 1'b0;
        force u_dut.ex_c_val       = 1'b0;
        #1step;
        if (u_dut.wb_c_val !== 1'b0) begin
            $display("[mips32_1_assert_tb] FAIL: LWC1 should not assert GPR writeback");
            fail_count++;
        end
        @(posedge i_clk);
        #1step;
        force u_dut.ex_cp1_lwc1    = 1'b0;
        force u_dut.ex_cp1_hi_read = 1'b0;
        #1step;
        if (u_dut.cp1_rdata !== 32'hDEAD_BEEF) begin
            $display("[mips32_1_assert_tb] FAIL: LWC1 writeback mismatch (got 0x%08x exp 0xDEADBEEF)",
                     u_dut.cp1_rdata);
            fail_count++;
        end

        // SWC1 path: memory write data should source from CP1 register 9.
        force u_dut.ex_cp1_swc1    = 1'b1;
        force u_dut.ex_mem_write   = 1'b1;
        #1step;
        if (u_dut.memory_write_data !== 32'hDEAD_BEEF) begin
            $display("[mips32_1_assert_tb] FAIL: SWC1 store data mismatch (got 0x%08x exp 0xDEADBEEF)",
                     u_dut.memory_write_data);
            fail_count++;
        end

        release u_dut.ex_mem_write;
        release u_dut.ex_mem_read;
        release u_dut.memory_read_data;
        release u_dut.exception_taken;
        release u_dut.memory_stall;
        release u_dut.ex_c_val;
        release u_dut.ex_cp1_ctrl_mfc;
        release u_dut.ex_cp1_mfc;
        release u_dut.ex_cp0_mfc;
        release u_dut.ex_cp1_swc1;
        release u_dut.ex_cp1_lwc1;
        release u_dut.ex_cp1_wdata;
        release u_dut.ex_cp1_adr;
        release u_dut.ex_cp1_hi_read;
        release u_dut.ex_cp1_hi_we;
        release u_dut.ex_cp1_we;
        release u_dut.ex_cp1_en;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: LWC1/SWC1 CP1 memory datapath");
    end
    endtask

    task automatic check_lui;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Drive EX-stage LUI writeback path directly.
        force u_dut.exception_taken = 1'b0;
        force u_dut.ex_cp0_mfc      = 1'b0;
        force u_dut.ex_cp1_mfc      = 1'b0;
        force u_dut.ex_cp1_ctrl_mfc = 1'b0;
        force u_dut.ex_mem_read     = 1'b0;
        force u_dut.ex_c_val        = 1'b0;

        force u_dut.ex_lui          = 1'b1;
        force u_dut.ex_lui_adr      = 5'd14;
        force u_dut.ex_lui_dat      = 32'hDEAD_0000;
        #1step;

        if (u_dut.wb_c_val !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: LUI wb_c_val not asserted");
            fail_count++;
        end
        if (u_dut.wb_c_adr !== 5'd14) begin
            $display("[mips32_1_assert_tb] FAIL: LUI wb_c_adr mismatch (got %0d exp 14)",
                     u_dut.wb_c_adr);
            fail_count++;
        end
        if (u_dut.wb_c_dat !== 32'hDEAD_0000) begin
            $display("[mips32_1_assert_tb] FAIL: LUI wb_c_dat mismatch (got 0x%08x exp 0xDEAD0000)",
                     u_dut.wb_c_dat);
            fail_count++;
        end

        release u_dut.ex_lui_dat;
        release u_dut.ex_lui_adr;
        release u_dut.ex_lui;
        release u_dut.ex_c_val;
        release u_dut.ex_mem_read;
        release u_dut.ex_cp1_ctrl_mfc;
        release u_dut.ex_cp1_mfc;
        release u_dut.ex_cp0_mfc;
        release u_dut.exception_taken;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: LUI execute/writeback path");
    end
    endtask

    task automatic check_external_interrupt;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        clear_exl();

        // Enable global interrupts and unmask all IP lines.
        force u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_IE_BIT] = 1'b1;
        force u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB] = 8'hFF;

        // Raise HW0 interrupt and check EX-stage encoder sees INT.
        hw_irq = 6'b000001;
        #1step;
        if (u_dut.cp0_interrupt_pending !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: cp0_interrupt_pending not asserted");
            fail_count++;
        end

        // Commit an INT exception once pending is visible.
        force u_dut.exc_code         = CP0_EXC_INT;
        force u_dut.exc_epc          = 32'h8000_2000;
        force u_dut.exc_bd           = 1'b0;
        force u_dut.exc_bad_vaddr_we = 1'b0;
        force u_dut.exc_bad_vaddr    = 32'h0000_0000;
        force u_dut.exc_tlb_refill   = 1'b0;
        force u_dut.exception_req    = 1'b1;
        #1step;
        if (u_dut.exc_code !== CP0_EXC_INT) begin
            $display("[mips32_1_assert_tb] FAIL: interrupt ExcCode drive mismatch (got %0d exp %0d)",
                     u_dut.exc_code,
                     CP0_EXC_INT);
            fail_count++;
        end

        // Let exception commit into CP0 state.
        @(posedge i_clk);
        #1step;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: interrupt did not set EXL");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_INT) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause.ExcCode not INT after interrupt");
            fail_count++;
        end

        hw_irq = 6'b000000;
        force u_dut.exception_req = 1'b0;
        release u_dut.exc_tlb_refill;
        release u_dut.exc_bad_vaddr;
        release u_dut.exc_bad_vaddr_we;
        release u_dut.exc_bd;
        release u_dut.exc_epc;
        release u_dut.exc_code;
        release u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_IM_MSB:CP0_STATUS_IM_LSB];
        release u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_IE_BIT];

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: external interrupt exception path");
    end
    endtask

    task automatic check_mmu_exception_wiring;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Scenario 1: instruction-side TLB miss drives TLBL + refill + IF BadVAddr.
        clear_exl();
        force u_dut.i_tlb_miss     = 1'b1;
        force u_dut.i_tlb_invalid  = 1'b0;
        force u_dut.d_tlb_miss     = 1'b0;
        force u_dut.d_tlb_invalid  = 1'b0;
        force u_dut.d_tlb_modified = 1'b0;
        force u_dut.ex_mem_read    = 1'b0;
        force u_dut.ex_mem_write   = 1'b0;
        force u_dut.if_program_counter = 32'h0040_1234;
        #1step;

        if (u_dut.exc_code !== CP0_EXC_TLBL) begin
            $display("[mips32_1_assert_tb] FAIL: IMMU miss did not encode TLBL");
            fail_count++;
        end
        if (u_dut.exc_bad_vaddr !== 32'h0040_1234) begin
            $display("[mips32_1_assert_tb] FAIL: IMMU miss BadVAddr not sourced from IF PC");
            fail_count++;
        end
        if (u_dut.exc_tlb_refill !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: IMMU miss did not assert refill");
            fail_count++;
        end

        force u_dut.exc_epc       = 32'h8000_3000;
        force u_dut.exc_bd        = 1'b0;
        force u_dut.exception_req = 1'b1;
        @(posedge i_clk);
        #1step;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_TLBL) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause not TLBL for IMMU miss");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_badvaddr !== 32'h0040_1234) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 BadVAddr mismatch for IMMU miss");
            fail_count++;
        end

        // Scenario 2: data-side store to D=0 page drives MOD without refill.
        force u_dut.exception_req = 1'b0;
        clear_exl();
        force u_dut.i_tlb_miss      = 1'b0;
        force u_dut.i_tlb_invalid   = 1'b0;
        force u_dut.d_tlb_miss      = 1'b0;
        force u_dut.d_tlb_invalid   = 1'b0;
        force u_dut.d_tlb_modified  = 1'b1;
        force u_dut.ex_mem_read     = 1'b0;
        force u_dut.ex_mem_write    = 1'b1;
        force u_dut.ex_mem_address  = 32'h1000_0008;
        #1step;

        if (u_dut.exc_code !== CP0_EXC_MOD) begin
            $display("[mips32_1_assert_tb] FAIL: DMMU modified fault did not encode MOD");
            fail_count++;
        end
        if (u_dut.exc_bad_vaddr !== 32'h1000_0008) begin
            $display("[mips32_1_assert_tb] FAIL: DMMU modified BadVAddr not sourced from EX address");
            fail_count++;
        end
        if (u_dut.exc_tlb_refill !== 1'b0) begin
            $display("[mips32_1_assert_tb] FAIL: MOD incorrectly asserted refill");
            fail_count++;
        end

        force u_dut.exc_epc       = 32'h8000_3004;
        force u_dut.exc_bd        = 1'b0;
        force u_dut.exception_req = 1'b1;
        @(posedge i_clk);
        #1step;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_MOD) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause not MOD for DMMU modified fault");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_badvaddr !== 32'h1000_0008) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 BadVAddr mismatch for DMMU modified fault");
            fail_count++;
        end

        force u_dut.exception_req = 1'b0;
        release u_dut.exc_bd;
        release u_dut.exc_epc;
        release u_dut.ex_mem_address;
        release u_dut.ex_mem_write;
        release u_dut.ex_mem_read;
        release u_dut.d_tlb_modified;
        release u_dut.d_tlb_invalid;
        release u_dut.d_tlb_miss;
        release u_dut.i_tlb_invalid;
        release u_dut.i_tlb_miss;
        release u_dut.if_program_counter;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: MMU exception wiring (TLBL/MOD)");
    end
    endtask

    task automatic check_overflow_exception_source;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        clear_exl();

        // Isolate the overflow source so OV is the selected exception code.
        force u_dut.cp0_interrupt_pending = 1'b0;
        force u_dut.i_tlb_miss            = 1'b0;
        force u_dut.i_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_miss            = 1'b0;
        force u_dut.d_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_modified        = 1'b0;
        force u_dut.ex_mem_read           = 1'b0;
        force u_dut.ex_mem_write          = 1'b0;
        force u_dut.memory_align_fault    = 1'b0;
        force u_dut.ex_syscall            = 1'b0;
        force u_dut.ex_break              = 1'b0;
        force u_dut.ex_trap               = 1'b0;
        force u_dut.cp1_fp_except         = 1'b0;
        force u_dut.ex_reserved_instr     = 1'b0;
        force u_dut.ex_o_val              = 1'b1;
        #1step;

        if (u_dut.exc_code !== CP0_EXC_OV) begin
            $display("[mips32_1_assert_tb] FAIL: ALU overflow did not encode OV");
            fail_count++;
        end

        force u_dut.exc_epc       = 32'h8000_3010;
        force u_dut.exc_bd        = 1'b0;
        force u_dut.exception_req = 1'b1;
        @(posedge i_clk);
        #1step;

        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: ALU overflow did not set EXL");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_OV) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause not OV for ALU overflow");
            fail_count++;
        end

        force u_dut.exception_req = 1'b0;
        release u_dut.exc_bd;
        release u_dut.exc_epc;
        release u_dut.ex_o_val;
        release u_dut.ex_reserved_instr;
        release u_dut.cp1_fp_except;
        release u_dut.ex_trap;
        release u_dut.ex_break;
        release u_dut.ex_syscall;
        release u_dut.memory_align_fault;
        release u_dut.ex_mem_write;
        release u_dut.ex_mem_read;
        release u_dut.d_tlb_modified;
        release u_dut.d_tlb_invalid;
        release u_dut.d_tlb_miss;
        release u_dut.i_tlb_invalid;
        release u_dut.i_tlb_miss;
        release u_dut.cp0_interrupt_pending;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: ALU overflow exception source");
    end
    endtask

    task automatic check_trap_exception_source;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Let the DUT drive exception_req naturally for this source-generation check.
        release u_dut.exception_req;

        clear_exl();

        // Isolate trap source, then drive TEQ(rs,rt) with equal operands.
        force u_dut.cp0_interrupt_pending = 1'b0;
        force u_dut.i_tlb_miss            = 1'b0;
        force u_dut.i_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_miss            = 1'b0;
        force u_dut.d_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_modified        = 1'b0;
        force u_dut.ex_mem_read           = 1'b0;
        force u_dut.ex_mem_write          = 1'b0;
        force u_dut.memory_align_fault    = 1'b0;
        force u_dut.ex_syscall            = 1'b0;
        force u_dut.ex_break              = 1'b0;
        force u_dut.ex_o_val              = 1'b0;
        force u_dut.cp1_fp_except         = 1'b0;
        force u_dut.ex_reserved_instr     = 1'b0;

        force u_dut.rd_instruction_valid  = 1'b1;
        force u_dut.rd_instruction        = {6'b000000, 5'd1, 5'd2, 5'd0, 5'd0, 6'b110100}; // TEQ
        force u_dut.fwd_a_dat             = 32'h1234_5678;
        force u_dut.fwd_b_dat             = 32'h1234_5678;
        #1step;

        if (u_dut.rd_trap_cond !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: TEQ trap condition did not assert in RD");
            fail_count++;
        end

        // Advance TEQ into EX and check trap exception selection.
        @(posedge i_clk);
        #1step;
        if (u_dut.ex_trap !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: trap condition did not propagate to EX");
            fail_count++;
        end
        if (u_dut.exc_code !== CP0_EXC_TRAP) begin
            $display("[mips32_1_assert_tb] FAIL: trap source did not encode TRAP");
            fail_count++;
        end

        // Hold TEQ one more cycle so CP0 commit samples TRAP through exception_req.
        @(posedge i_clk);
        #1step;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: trap did not set EXL");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_TRAP) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause not TRAP for TEQ condition");
            fail_count++;
        end

        release u_dut.fwd_b_dat;
        release u_dut.fwd_a_dat;
        release u_dut.rd_instruction;
        release u_dut.rd_instruction_valid;
        release u_dut.ex_reserved_instr;
        release u_dut.cp1_fp_except;
        release u_dut.ex_o_val;
        release u_dut.ex_break;
        release u_dut.ex_syscall;
        release u_dut.memory_align_fault;
        release u_dut.ex_mem_write;
        release u_dut.ex_mem_read;
        release u_dut.d_tlb_modified;
        release u_dut.d_tlb_invalid;
        release u_dut.d_tlb_miss;
        release u_dut.i_tlb_invalid;
        release u_dut.i_tlb_miss;
        release u_dut.cp0_interrupt_pending;
        force u_dut.exception_req = 1'b0;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: trap exception source (TEQ)");
    end
    endtask

    task automatic check_fpe_exception_source;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Let the DUT drive exception_req naturally for this source-generation check.
        release u_dut.exception_req;

        clear_exl();

        // Isolate FPE source selection in the EX-stage encoder.
        force u_dut.cp0_interrupt_pending = 1'b0;
        force u_dut.i_tlb_miss            = 1'b0;
        force u_dut.i_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_miss            = 1'b0;
        force u_dut.d_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_modified        = 1'b0;
        force u_dut.ex_mem_read           = 1'b0;
        force u_dut.ex_mem_write          = 1'b0;
        force u_dut.memory_align_fault    = 1'b0;
        force u_dut.ex_syscall            = 1'b0;
        force u_dut.ex_break              = 1'b0;
        force u_dut.ex_o_val              = 1'b0;
        force u_dut.ex_trap               = 1'b0;
        force u_dut.ex_reserved_instr     = 1'b0;
        force u_dut.cp1_fp_except         = 1'b1;
        #1step;

        if (u_dut.exc_code !== CP0_EXC_FPE) begin
            $display("[mips32_1_assert_tb] FAIL: cp1_fp_except did not encode FPE");
            fail_count++;
        end

        // Commit one cycle and verify CP0 captures FPE cause.
        @(posedge i_clk);
        #1step;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: FPE did not set EXL");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_FPE) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause not FPE for cp1_fp_except");
            fail_count++;
        end

        release u_dut.cp1_fp_except;
        release u_dut.ex_reserved_instr;
        release u_dut.ex_trap;
        release u_dut.ex_o_val;
        release u_dut.ex_break;
        release u_dut.ex_syscall;
        release u_dut.memory_align_fault;
        release u_dut.ex_mem_write;
        release u_dut.ex_mem_read;
        release u_dut.d_tlb_modified;
        release u_dut.d_tlb_invalid;
        release u_dut.d_tlb_miss;
        release u_dut.i_tlb_invalid;
        release u_dut.i_tlb_miss;
        release u_dut.cp0_interrupt_pending;
        force u_dut.exception_req = 1'b0;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: FPE exception source");
    end
    endtask

    task automatic check_ri_exception_source;
        int case_fail_start;
    begin
        case_fail_start = fail_count;

        // Let the DUT drive exception_req naturally for this source-generation check.
        release u_dut.exception_req;

        clear_exl();

        // Isolate RI source, then drive an unsupported major opcode.
        force u_dut.cp0_interrupt_pending = 1'b0;
        force u_dut.i_tlb_miss            = 1'b0;
        force u_dut.i_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_miss            = 1'b0;
        force u_dut.d_tlb_invalid         = 1'b0;
        force u_dut.d_tlb_modified        = 1'b0;
        force u_dut.ex_mem_read           = 1'b0;
        force u_dut.ex_mem_write          = 1'b0;
        force u_dut.memory_align_fault    = 1'b0;
        force u_dut.ex_syscall            = 1'b0;
        force u_dut.ex_break              = 1'b0;
        force u_dut.ex_o_val              = 1'b0;
        force u_dut.ex_trap               = 1'b0;
        force u_dut.cp1_fp_except         = 1'b0;

        force u_dut.rd_instruction_valid  = 1'b1;
        force u_dut.rd_instruction        = 32'hFC00_0000; // opcode[31:26]=6'b111111 => reserved
        #1step;

        if (u_dut.rd_is_reserved_instr !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: reserved-instruction detect did not assert in RD");
            fail_count++;
        end

        // Advance into EX and validate exception selection.
        @(posedge i_clk);
        #1step;
        if (u_dut.ex_reserved_instr !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: reserved-instruction did not propagate to EX");
            fail_count++;
        end
        if (u_dut.exc_code !== CP0_EXC_RI) begin
            $display("[mips32_1_assert_tb] FAIL: reserved-instruction source did not encode RI");
            fail_count++;
        end

        // Hold for commit and verify CP0 captures RI cause.
        @(posedge i_clk);
        #1step;
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_status[CP0_STATUS_EXL_BIT] !== 1'b1) begin
            $display("[mips32_1_assert_tb] FAIL: RI did not set EXL");
            fail_count++;
        end
        if (u_dut.g_cp0.u_coprocessor_0.r_cp0.r_cause[CP0_CAUSE_EXCCODE_MSB:CP0_CAUSE_EXCCODE_LSB] !== CP0_EXC_RI) begin
            $display("[mips32_1_assert_tb] FAIL: CP0 Cause not RI for reserved-instruction");
            fail_count++;
        end

        release u_dut.rd_instruction;
        release u_dut.rd_instruction_valid;
        release u_dut.cp1_fp_except;
        release u_dut.ex_trap;
        release u_dut.ex_o_val;
        release u_dut.ex_break;
        release u_dut.ex_syscall;
        release u_dut.memory_align_fault;
        release u_dut.ex_mem_write;
        release u_dut.ex_mem_read;
        release u_dut.d_tlb_modified;
        release u_dut.d_tlb_invalid;
        release u_dut.d_tlb_miss;
        release u_dut.i_tlb_invalid;
        release u_dut.i_tlb_miss;
        release u_dut.cp0_interrupt_pending;
        force u_dut.exception_req = 1'b0;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: RI exception source");
    end
    endtask

    task automatic check_sync_barrier_decode;
        int case_fail_start;
    begin
        case_fail_start = fail_count;
        clear_exl();

        force u_dut.rd_instruction       = 32'h0000_000F;
        force u_dut.rd_instruction_valid = 1'b1;
        #1step;

        if (u_dut.rd_is_reserved_instr !== 1'b0) begin
            $display("[mips32_1_assert_tb] FAIL: SYNC decoded as reserved instruction");
            fail_count++;
        end
        if (u_dut.rd_mem_read !== 1'b0 || u_dut.rd_mem_write !== 1'b0) begin
            $display("[mips32_1_assert_tb] FAIL: SYNC issued an unexpected memory request");
            fail_count++;
        end

        release u_dut.rd_instruction_valid;
        release u_dut.rd_instruction;

        if (fail_count == case_fail_start)
            $display("[mips32_1_assert_tb] PASS: SYNC barrier decode");
    end
    endtask

    // Directed, deterministic stimulus only.
    initial begin
        fail_count = 0;
        i_rst_n   = 1'b0;
        i_HRDATA = 32'h0000_0000; // NOP stream on instruction bus
        i_HREADY = 1'b1;
        d_HRDATA = 32'h0000_0000;
        d_HREADY = 1'b1;
        hw_irq   = 6'b0;

        repeat (20) @(posedge i_clk);
        @(negedge i_clk);
        i_rst_n = 1'b1;

        // Quiesce background control so only directed exception pulses drive CP0.
        force u_dut.exception_req = 1'b0;
        force u_dut.eret_req      = 1'b0;
        repeat (2) @(posedge i_clk);

        if ($test$plusargs("SYNC_ONLY")) begin
            check_sync_barrier_decode();
            release u_dut.eret_req;
            release u_dut.exception_req;
            if (fail_count == 0) begin
                $display("[mips32_1_assert_tb] PASS: SYNC-only directed check completed");
                $finish;
            end
            else begin
                $fatal(1, "[mips32_1_assert_tb] FAIL: SYNC-only directed check failed");
            end
        end

        // Directed CP1 upper-half move checks (MFHC1/MTHC1).
        check_lui();
        check_jal_link();
        check_mfhc1_mthc1();
        check_bc1t_bc1f();
        check_lwc1_swc1();
        check_external_interrupt();
        check_mmu_exception_wiring();
        check_overflow_exception_source();
        check_trap_exception_source();
        check_fpe_exception_source();
        check_ri_exception_source();
        check_sync_barrier_decode();

        // Directed per-exception checks (no randomization/constraints).
        inject_exception_check("INT",  CP0_EXC_INT,  1'b0, 32'h0000_0000, 1'b0);
        inject_exception_check("TLBL", CP0_EXC_TLBL, 1'b1, 32'h1000_0000, 1'b1);
        inject_exception_check("TLBS", CP0_EXC_TLBS, 1'b1, 32'h1000_0004, 1'b1);
        inject_exception_check("MOD",  CP0_EXC_MOD,  1'b1, 32'h1000_0008, 1'b0);
        inject_exception_check("ADEL", CP0_EXC_ADEL, 1'b1, 32'h8000_0001, 1'b0);
        inject_exception_check("ADES", CP0_EXC_ADES, 1'b1, 32'h8000_0002, 1'b0);
        inject_exception_check("SYS",  CP0_EXC_SYS,  1'b0, 32'h0000_0000, 1'b0);
        inject_exception_check("BP",   CP0_EXC_BP,   1'b0, 32'h0000_0000, 1'b0);
        inject_exception_check("RI",   CP0_EXC_RI,   1'b0, 32'h0000_0000, 1'b0);
        inject_exception_check("OV",   CP0_EXC_OV,   1'b0, 32'h0000_0000, 1'b0);
        inject_exception_check("TRAP", CP0_EXC_TRAP, 1'b0, 32'h0000_0000, 1'b0);
        inject_exception_check("FPE",  CP0_EXC_FPE,  1'b0, 32'h0000_0000, 1'b0);

        if (fail_count == 0) begin
            $display("[mips32_1_assert_tb] PASS: all directed exception checks completed");
            release u_dut.eret_req;
            release u_dut.exception_req;
            $finish;
        end else begin
            release u_dut.eret_req;
            release u_dut.exception_req;
            $fatal(1, "[mips32_1_assert_tb] FAIL: %0d directed exception checks failed", fail_count);
        end
    end

    // Simple protocol sanity checks for driven AHB outputs.
    always_ff @(posedge i_clk) begin
        if (i_rst_n) begin
            if (i_HSEL) begin
                assert (^i_HADDR !== 1'bx)
                    else $fatal(1, "i_HADDR contains X while i_HSEL=1");
                assert (^i_HTRANS !== 1'bx)
                    else $fatal(1, "i_HTRANS contains X while i_HSEL=1");
            end
            if (d_HSEL) begin
                assert (^d_HADDR !== 1'bx)
                    else $fatal(1, "d_HADDR contains X while d_HSEL=1");
                assert (^d_HTRANS !== 1'bx)
                    else $fatal(1, "d_HTRANS contains X while d_HSEL=1");
            end
        end
    end

    mips32_1 #(
        .A ( A ),
        .D ( D )
    ) u_dut (
        .i_clk    ( i_clk ),
        .i_rst_n   ( i_rst_n ),
        .ll_invalidate ( 1'b0 ),

        .i_HSEL   ( i_HSEL ),
        .i_HWRITE ( i_HWRITE ),
        .i_HTRANS ( i_HTRANS ),
        .i_HSIZE  ( i_HSIZE ),
        .i_HPROT  ( i_HPROT ),
        .i_HADDR  ( i_HADDR ),
        .i_HWDATA ( i_HWDATA ),
        .i_HRDATA ( i_HRDATA ),
        .i_HREADY ( i_HREADY ), .i_HRESP(1'b0),

        .d_HSEL   ( d_HSEL ),
        .d_HWRITE ( d_HWRITE ),
        .d_HTRANS ( d_HTRANS ),
        .d_HSIZE  ( d_HSIZE ),
        .d_HPROT  ( d_HPROT ),
        .d_HADDR  ( d_HADDR ),
        .d_HWDATA ( d_HWDATA ),
        .d_HRDATA ( d_HRDATA ),
        .d_HREADY ( d_HREADY ), .d_HRESP(1'b0),

        .nmi(1'b0), .dint(1'b0), .soft_reset(1'b0), .eic_ss(4'd0), .eic_local(), .eic_ack(), .perf_ext(4'h0), .hw_irq   ( hw_irq ), .i_cache_cm_we(1'b0), .i_cache_cm(1'b0), .i_cache_perr(1'b0),
        .i_cop2_rdat(32'h0), .i_cop2_busy(1'b0), .i_cop2_cond(8'h0),   // no CP2
        .i_iline_hit  ( 1'b0 ),
        .i_iline_data ( '0 ),
        .ej_tck(1'b0), .ej_tms(1'b0), .ej_tdi(1'b0), .ej_trst_n(1'b0), // no EJTAG probe (FEAT-086)
        .ej_tdo(), .ej_tdo_oe(), .ej_prrst(), .ej_perrst()
    );

endmodule : mips32_1_assert_tb

`default_nettype wire
