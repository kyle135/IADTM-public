//------------------------------------------------------------------------------
// Licensing:    It's All Digital To Me © 2026 by Kyle D. Gilsdorf is licensed
//               under Creative Commons Attribution 4.0 International.
// Company:      It's All Digital To Me
// Engineer:     Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
// Module:       mos_6502_klaus_tb
// Description:
//   Long-run compatibility testbench for running Klaus Dormann style 6502 ROMs.
//   PASS is detected when PC holds at PASS_PC for LOOP_HOLD consecutive cycles.
//
//   Plusargs:
//     +ROM_HEX=<path>       Sparse hex ROM image (required)
//     +PASS_PC=<HHHH>       Pass loop PC address (required)
//     +FAIL_PC=<HHHH>       Optional known fail-loop address
//     +RESTORE_FFFE=<HH>    Optional byte to restore at $FFFE after reset
//     +CYCLES=<N>           Cycle budget (default: 2000000)
//     +LOOP_HOLD=<N>        Consecutive PASS_PC cycles needed (default: 64)
//     +TEST_NAME=<string>   Label for output (default: klaus)
//     +DUMP                 Enable VCD dump
//------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype wire
module mos_6502_klaus_tb;

    localparam int A = 16;
    localparam int D = 8;

    reg          clk;
    reg          rst_n;
    reg          m2;
    reg          irq_n;
    reg          nmi_n;
    wire [D-1:0] dat_i;
    wire [D-1:0] dat_o;
    wire [A-1:0] adr_o;
    wire         rd_wr_n_o;

    reg  [7:0]  mem [0:65535];
    integer     cycle_count;
    bit         done = 1'b0;
    integer     max_cycles;
    integer     loop_hold;
    integer     pass_pc_int;
    integer     fail_pc_int;
    integer     pass_hits;
    integer     fail_hold;
    integer     fail_hits;
    integer     i;
    integer     restore_fffe_int;
    bit         have_fail_pc;
    bit         have_restore_fffe;
    bit         dbg_1754;
    bit         dbg_1b82;
    bit         dbg_29d8;
    bit         dbg_2ab8;
    bit         dbg_2e2f;
    bit         dbg_35d4;
    bit         dbg_36c8;
    bit         dbg_brk;
    bit         dbg_brk_pre;
    integer     dbg_brk_countdown;
    bit         dbg_pc0200;
    string      rom_hex_path;
    string      test_name;

    mos_6502 #(
        .A (A),
        .D (D)
    ) dut (
        .i_clk         (clk),
        .i_rst_n        (rst_n),
        .i_phi1        (1'b0),
        .i_m2_ext      (m2),
        .i_ready_n     (1'b1),
        .i_so_n        (1'b1),
        .i_irq_n       (irq_n),
        .i_nmi_n       (nmi_n),
        .i_dat         (dat_i),
        .o_dat         (dat_o),
        .o_adr         (adr_o),
        .o_rd_wr_n     (rd_wr_n_o),
        .o_sync        (),
        .o_phi2_stopped()
    );

    assign dat_i = mem[adr_o];

    always @(posedge clk) begin
        if (!rd_wr_n_o)
            mem[adr_o] <= dat_o;
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        rst_n = 1'b0;
        m2    = 1'b1;
        irq_n = 1'b1;
        nmi_n = 1'b1;
        cycle_count = 0;
        pass_hits = 0;
        fail_hits = 0;

        if (!$value$plusargs("ROM_HEX=%s", rom_hex_path))
            $fatal(1, "ROM_HEX plusarg required");
        if (!$value$plusargs("PASS_PC=%h", pass_pc_int))
            $fatal(1, "PASS_PC plusarg required");
        have_fail_pc = $value$plusargs("FAIL_PC=%h", fail_pc_int);
        if (!$value$plusargs("FAIL_HOLD=%d", fail_hold))
            fail_hold = 1;
        have_restore_fffe = $value$plusargs("RESTORE_FFFE=%h", restore_fffe_int);
        dbg_1754 = $test$plusargs("DBG_1754");
        dbg_1b82 = $test$plusargs("DBG_1B82");
        dbg_29d8 = $test$plusargs("DBG_29D8");
        dbg_2ab8 = $test$plusargs("DBG_2AB8");
        dbg_2e2f = $test$plusargs("DBG_2E2F");
        dbg_35d4 = $test$plusargs("DBG_35D4");
        dbg_36c8 = $test$plusargs("DBG_36C8");
        dbg_brk  = $test$plusargs("DBG_BRK");
        dbg_brk_pre = $test$plusargs("DBG_BRK");
        dbg_brk_countdown = -1;
        dbg_pc0200 = $test$plusargs("DBG_PC0200");
        if (!$value$plusargs("CYCLES=%d", max_cycles))
            max_cycles = 2000000;
        if (!$value$plusargs("LOOP_HOLD=%d", loop_hold))
            loop_hold = 64;
        if (!$value$plusargs("TEST_NAME=%s", test_name))
            test_name = "klaus";

        for (i = 0; i < 65536; i = i + 1)
            mem[i] = 8'hEA;

        $readmemh(rom_hex_path, mem);

        if ($test$plusargs("DUMP")) begin
            $dumpfile("mos_6502_klaus_tb.vcd");
            $dumpvars(0, mos_6502_klaus_tb);
        end

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // The Klaus runner injects a reset trampoline at $FFFC using 3 bytes,
        // which temporarily overwrites $FFFE. Restore the original IRQ vector
        // low byte once the initial JMP has consumed its operand bytes.
        if (have_restore_fffe) begin
            // Trace each preamble cycle individually to see JMP execution
            begin : preamble_loop
                integer p;
                for (p = 0; p < 8; p = p + 1) begin
                    @(posedge clk);
                    if (dbg_pc0200) begin
                        $display("[PREAM%0d] pc=%04h st=%02h ir=%02h a=%02h p=%02h sp=%02h adr=%04h din=%02h",
                                 p+1, dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode,
                                 dut.w_reg_a_q, dut.w_reg_p_q, dut.w_reg_sp_q,
                                 adr_o, dat_i);
                    end
                end
            end
            mem[16'hFFFE] = restore_fffe_int[7:0];
        end

        repeat (max_cycles) begin
            @(posedge clk);
            cycle_count = cycle_count + 1;

            if (dut.w_pc_q == pass_pc_int[A-1:0])
                pass_hits = pass_hits + 1;

            if (dbg_1754 && (dut.w_pc_q >= 16'h1748) && (dut.w_pc_q <= 16'h1756)) begin
                $display("[DBG1754] pc=%04h st=%02h ir=%02h a=%02h x=%02h y=%02h p=%02h sp=%02h adr=%04h rw=%0d din=%02h dout=%02h op=%02h%02h ind=%02h%02h eff=%04h",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q,
                         adr_o, rd_wr_n_o, dat_i, dat_o,
                         dut.w_op_hi, dut.w_op_lo,
                         dut.w_ind_hi, dut.w_ind_lo,
                         dut.w_eff_addr_final);
            end

            if (dbg_1b82 && (dut.w_pc_q >= 16'h1B70) && (dut.w_pc_q <= 16'h1B86)) begin
                $display("[DBG1B82] pc=%04h st=%02h ir=%02h decop=%01h decam=%01h decdst=%01h a=%02h x=%02h y=%02h p=%02h sp=%02h adr=%04h rw=%0d din=%02h dout=%02h bus=%02h alu=%02h wea=%0d wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode,
                         dut.w_dec_alu_op, dut.w_dec_addr_mode, dut.w_dec_reg_dest,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q,
                         adr_o, rd_wr_n_o, dat_i, dat_o,
                         dut.w_bus_rdata, dut.w_alu_y,
                         dut.w_ctrl_we_a, dut.w_ctrl_we_p);
            end

            if (dbg_29d8 && (dut.w_pc_q >= 16'h29BC) && (dut.w_pc_q <= 16'h29DD)) begin
                $display("[DBG29D8] pc=%04h st=%02h ir=%02h decop=%01h a=%02h x=%02h y=%02h p=%02h sp=%02h adr=%04h rw=%0d din=%02h dout=%02h bus=%02h alu=%02h wea=%0d wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode,
                         dut.w_dec_alu_op,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q,
                         adr_o, rd_wr_n_o, dat_i, dat_o,
                         dut.w_bus_rdata, dut.w_alu_y,
                         dut.w_ctrl_we_a, dut.w_ctrl_we_p);
            end

            if (dbg_2ab8 && (dut.w_pc_q >= 16'h2AA4) && (dut.w_pc_q <= 16'h2AB8)) begin
                $display("[DBG2AB8] pc=%04h st=%02h ir=%02h decop=%01h a=%02h x=%02h p=%02h sp=%02h adr=%04h rw=%0d din=%02h dout=%02h bus=%02h alu=%02h wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode, dut.w_dec_alu_op,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_p_q, dut.w_reg_sp_q,
                         adr_o, rd_wr_n_o, dat_i, dat_o,
                         dut.w_bus_rdata, dut.w_alu_y, dut.w_ctrl_we_p);
            end

            if (dbg_2e2f && (dut.w_pc_q >= 16'h2E21) && (dut.w_pc_q <= 16'h2E39)) begin
                $display("[DBG2E2F] pc=%04h st=%02h ir=%02h decop=%01h a=%02h x=%02h p=%02h sp=%02h adr=%04h rw=%0d din=%02h dout=%02h bus=%02h alu=%02h wea=%0d wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode, dut.w_dec_alu_op,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_p_q, dut.w_reg_sp_q,
                         adr_o, rd_wr_n_o, dat_i, dat_o,
                         dut.w_bus_rdata, dut.w_alu_y,
                         dut.w_ctrl_we_a, dut.w_ctrl_we_p);
            end

            if (dbg_35d4 && (dut.w_pc_q >= 16'h35CB) && (dut.w_pc_q <= 16'h3670)) begin
                $display("[DBG35D4] pc=%04h st=%02h ir=%02h decop=%01h a=%02h p=%02h sp=%02h C=%0d D=%0d ad1=%02h sb2=%02h adrl=%02h adrf=%02h adr=%04h rw=%0d din=%02h bus=%02h alu=%02h wea=%0d wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode, dut.w_dec_alu_op,
                         dut.w_reg_a_q, dut.w_reg_p_q, dut.w_reg_sp_q,
                         dut.w_reg_p_q[0], dut.w_reg_p_q[3],
                         mem[16'h000D], mem[16'h0012], mem[16'h000F], mem[16'h0011],
                         adr_o, rd_wr_n_o, dat_i, dut.w_bus_rdata, dut.w_alu_y,
                         dut.w_ctrl_we_a, dut.w_ctrl_we_p);
            end

            if (dbg_36c8 && (dut.w_pc_q >= 16'h36C8) && (dut.w_pc_q <= 16'h36E0)) begin
                $display("[DBG36C8] pc=%04h st=%02h ir=%02h decop=%01h a=%02h p=%02h sp=%02h C=%0d D=%0d x=%02h y=%02h ad1=%02h adrl=%02h adrf=%02h adr=%04h rw=%0d din=%02h bus=%02h alu=%02h wea=%0d wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode, dut.w_dec_alu_op,
                         dut.w_reg_a_q, dut.w_reg_p_q, dut.w_reg_sp_q,
                         dut.w_reg_p_q[0], dut.w_reg_p_q[3],
                         dut.w_reg_x_q, dut.w_reg_y_q,
                         mem[16'h000D], mem[16'h000F], mem[16'h0011],
                         adr_o, rd_wr_n_o, dat_i, dut.w_bus_rdata, dut.w_alu_y,
                         dut.w_ctrl_we_a, dut.w_ctrl_we_p);
            end

            // BRK test: trace the BRK instruction at 0x09C5-0x09CF and
            // the irq_trap handler entry at 0x37AB-0x37B6 to check A on arrival.
            if (dbg_brk && ((dut.w_pc_q >= 16'h09C5 && dut.w_pc_q <= 16'h09D3) ||
                            (dut.w_pc_q >= 16'h37AB && dut.w_pc_q <= 16'h37B8))) begin
                $display("[DBGBRK] pc=%04h st=%02h ir=%02h a=%02h x=%02h y=%02h p=%02h sp=%02h adr=%04h rw=%0d din=%02h bus=%02h alu=%02h wea=%0d wep=%0d",
                         dut.w_pc_q, dut.w_ctrl_state, dut.w_ir_opcode,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q,
                         adr_o, rd_wr_n_o, dat_i, dut.w_bus_rdata, dut.w_alu_y,
                         dut.w_ctrl_we_a, dut.w_ctrl_we_p);
            end

            // On first entry to irq_trap: print BRK return address from stack
            // to identify which instruction triggered the unexpected dispatch.
            if (dbg_brk_pre && dut.w_pc_q == 16'h37AB && dbg_brk_countdown < 0) begin
                dbg_brk_countdown = 0;
                // BRK pushes PCH@sp+3, PCL@sp+2, P@sp+1 (sp=0xFA -> pushed at 0xFD,0xFC,0xFB)
                $display("[BRKDISP] irq_trap entered: a=%02h x=%02h y=%02h sp=%02h  stack[sp+3:sp+1]=%02h%02h P=%02h  brk_ret_pc=%04h",
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q, dut.w_reg_sp_q,
                         mem[16'h0100 + dut.w_reg_sp_q + 8'd3],
                         mem[16'h0100 + dut.w_reg_sp_q + 8'd2],
                         mem[16'h0100 + dut.w_reg_sp_q + 8'd1],
                         {mem[16'h0100 + dut.w_reg_sp_q + 8'd3],
                          mem[16'h0100 + dut.w_reg_sp_q + 8'd2]});
            end

            // Watch for fetch in 0x01F0-0x0210 range - catch any entry into the stack page
            if (dbg_pc0200 && dut.w_pc_q >= 16'h0100 && dut.w_pc_q <= 16'h0210 && dut.w_ctrl_state == 5'd2) begin
                $display("[PC0200] pc=%04h ir_prev=%02h a=%02h x=%02h y=%02h p=%02h sp=%02h din=%02h cycle=%0d",
                         dut.w_pc_q, dut.w_ir_opcode,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q, dat_i, cycle_count);
                if (dut.w_pc_q == 16'h0200) $finish;
            end
            // Catch transition into page 1 (0x0100-0x01FF) from any outside address
            if (dbg_pc0200 && dut.w_pc_q == 16'h0100 && dut.w_ctrl_state == 5'd2) begin
                $display("[FIRSTP1] FIRST ENTRY to page1: pc=%04h st=%02h a=%02h x=%02h y=%02h p=%02h sp=%02h ir=%02h adr=%04h rw=%0d din=%02h cycle=%0d",
                         dut.w_pc_q, dut.w_ctrl_state,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q, dut.w_ir_opcode,
                         adr_o, rd_wr_n_o, dat_i, cycle_count);
                $finish;
            end

            // Print all cycles 1-30 to verify reset vector execution
            if (dbg_pc0200 && cycle_count >= 1 && cycle_count <= 30) begin
                $display("[PRERUN] pc=%04h st=%02h a=%02h x=%02h y=%02h p=%02h sp=%02h ir=%02h adr=%04h rw=%0d din=%02h cycle=%0d",
                         dut.w_pc_q, dut.w_ctrl_state,
                         dut.w_reg_a_q, dut.w_reg_x_q, dut.w_reg_y_q,
                         dut.w_reg_p_q, dut.w_reg_sp_q, dut.w_ir_opcode,
                         adr_o, rd_wr_n_o, dat_i, cycle_count);
            end
            if (pass_hits >= loop_hold) begin
                $display("[PASS] %s: PC visited %04h at least %0d times (cycle %0d)", test_name, pass_pc_int[15:0], loop_hold, cycle_count);
                done = 1'b1;
                break;
            end

            if (have_fail_pc) begin
                if (dut.w_pc_q == fail_pc_int[A-1:0])
                    fail_hits = fail_hits + 1;
                else
                    fail_hits = 0;

                if (fail_hits >= fail_hold) begin
                    $display("[FAIL] %s: PC reached fail loop at %04h for %0d consecutive cycles",
                             test_name, fail_pc_int[15:0], fail_hold);
                    done = 1'b1;
                    break;
                end
            end
        end

        // This process keeps running after $finish under Verilator, so a pass or fail leaves the
        // loop instead, and the timeout is reported only when neither happened.
        if (!done)
            $display("[FAIL] %s: timeout after %0d cycles (last PC=%04h)", test_name, max_cycles, dut.w_pc_q);
        $finish;
    end

endmodule : mos_6502_klaus_tb
`default_nettype wire
