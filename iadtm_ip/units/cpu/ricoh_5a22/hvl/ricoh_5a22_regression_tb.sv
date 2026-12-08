//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ricoh_5a22_regression_tb.sv
//  Module:      ricoh_5a22_regression_tb
//  Description:
//      Instruction-level regression bench for the 5A22 core. Loads a sparse hex
//      ROM into eight banks of flat memory, runs for a cycle budget, then checks
//      one memory byte. Fails the run if any program/data access reaches a bank at
//      or above +BANKS (default 1: emulation-mode programs never leave bank 0).
//      Driven by sw/run_regression.py.
//
//      Plusargs:
//        +ROM_HEX=<path>    Sparse hex ROM image (required)
//        +CHECK_ADDR=<hex>  24-bit address to inspect after the run (required)
//        +CHECK_VAL=<hex>   Expected byte at CHECK_ADDR (required)
//        +CYCLES=<n>        Cycle budget before the check (default 200)
//        +BANKS=<n>         Banks the program may touch, 1-8 (default 1)
//        +ABORT_ADDR=<hex>  Pulse /ABORT once, during the first data read of this address
//
//      Memory-mapped stimulus (writes with VDA=1):
//        $00DF00  bit 0 = 1 asserts /IRQ, 0 releases it
//        $00DF01  any value pulses /NMI low for three cycles
//        $00DF02  value N asserts /IRQ after N cycles
//        $00DF03  value N pulses /NMI after N cycles
//        +TEST_NAME=<str>   Label for the result line
//        +DUMP              Write a VCD
//        +TRACE             Print one line per bus cycle
//        +PASS_PC=<hex>     Functional-ROM mode: run until the program traps (the same
//                           opcode address fetched 4 times in a row) and pass only if
//                           the trap is at this address; CHECK_* are ignored
//
//  Date:        2026-07-24
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ricoh_5a22_regression_tb;

    // The 6502 suite budgets are per 6502 cycle; this core takes more bus cycles
    // per instruction than the NMOS part (see Gate 7 for cycle-exact timing).
    localparam int CYCLE_SCALE = 4;
    localparam int MEM_BANKS   = 8;

    logic        clk;
    logic        rst_n;
    logic [7:0]  dat_i;
    logic [7:0]  dat_o;
    logic [23:0] adr_o;
    logic        rwb, vda, vpa, vpb, mlb, mx, e;

    logic [7:0]  mem [0:MEM_BANKS*65536-1];
    int          cycle_count;
    int          max_cycles;
    int          check_addr;
    int          check_val;
    int          banks;
    int          bank_violations;
    string       rom_hex;
    string       test_name;
    bit          trace;
    bit          use_pass_pc;
    int          pass_pc;
    bit          trapped;
    int          trap_pc;
    int          last_fetch;
    int          same_fetch;

    logic        irq_n, nmi_n, abort_n;
    int          irq_dly, nmi_dly, nmi_hold;
    bit          abort_armed;
    int          abort_addr;

    rico_5a22 dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_be(1'b1), .i_rdy(1'b1),
        .i_irq_n(irq_n), .i_nmi_n(nmi_n), .i_abort_n(abort_n),
        .i_dat(dat_i), .o_dat(dat_o), .o_adr(adr_o), .o_rd_wr_n(rwb),
        .o_vda(vda), .o_vpa(vpa), .o_vp_n(vpb), .o_ml_n(mlb), .o_mx(mx), .o_e(e)
    );

    assign dat_i = mem[adr_o[18:0]];

    // One-shot abort on the first data read of +ABORT_ADDR.
    wire abort_hit = abort_armed && vda && !vpa && rwb && (int'(adr_o) == abort_addr);
    assign abort_n = !abort_hit;

    always @(posedge clk) begin
        if (!rst_n) begin
            irq_n    <= 1'b1;
            nmi_n    <= 1'b1;
            irq_dly  <= 0;
            nmi_dly  <= 0;
            nmi_hold <= 0;
        end
        else begin
            if (abort_hit) abort_armed <= 1'b0;
            if (irq_dly > 0) begin
                irq_dly <= irq_dly - 1;
                if (irq_dly == 1) irq_n <= 1'b0;
            end
            if (nmi_dly > 0) begin
                nmi_dly <= nmi_dly - 1;
                if (nmi_dly == 1) begin
                    nmi_n    <= 1'b0;
                    nmi_hold <= 3;
                end
            end
            if (nmi_hold > 0) begin
                nmi_hold <= nmi_hold - 1;
                if (nmi_hold == 1) nmi_n <= 1'b1;
            end
            if (!rwb && vda) begin
                case (adr_o)
                    24'h00DF00: irq_n <= !dat_o[0];
                    24'h00DF01: begin nmi_n <= 1'b0; nmi_hold <= 3; end
                    24'h00DF02: irq_dly <= int'(dat_o);
                    24'h00DF03: nmi_dly <= int'(dat_o);
                    default: ;
                endcase
            end
        end
    end

    always @(posedge clk) begin
        if (!rwb) mem[adr_o[18:0]] <= dat_o;
        if (rst_n && (vda || vpa) && int'(adr_o[23:16]) >= banks) bank_violations <= bank_violations + 1;
        if (trace && rst_n)
            $display("TRACE st=%0d adr=%06h %s dat_i=%02h dat_o=%02h pc=%04h c=%04h x=%04h y=%04h s=%04h p=%02h",
                     dut.u_core.r_state, adr_o, rwb ? "R" : "W", dat_i, dat_o, dut.u_core.reg_pc,
                     dut.u_core.reg_c, dut.u_core.reg_x, dut.u_core.reg_y, dut.u_core.reg_s,
                     dut.u_core.reg_p);
    end

    // Detect a self-trap (JMP * / branch-to-self) from repeated opcode fetch addresses.
    always @(posedge clk) begin
        if (rst_n && !trapped && dut.u_core.r_state == 5'd3) begin
            if (int'(adr_o[15:0]) == last_fetch) same_fetch <= same_fetch + 1;
            else                                same_fetch <= 0;
            last_fetch <= int'(adr_o[15:0]);
            if (same_fetch >= 3) begin
                trapped <= 1'b1;
                trap_pc <= int'(adr_o[15:0]);
            end
        end
    end

    initial begin
        clk = 1'b0;
        forever #5 clk = ~clk;
    end

    initial begin
        if (!$value$plusargs("ROM_HEX=%s", rom_hex)) begin
            $display("[FAIL] missing +ROM_HEX");
            $finish(1);
        end
        if (!$value$plusargs("CHECK_ADDR=%h", check_addr)) check_addr = 0;
        if (!$value$plusargs("CHECK_VAL=%h", check_val)) check_val = 0;
        if (!$value$plusargs("CYCLES=%d", max_cycles)) max_cycles = 200;
        if (!$value$plusargs("BANKS=%d", banks)) banks = 1;
        abort_armed = $value$plusargs("ABORT_ADDR=%h", abort_addr);
        if (!$value$plusargs("TEST_NAME=%s", test_name)) test_name = "unnamed";

        for (int i = 0; i < MEM_BANKS * 65536; i++) mem[i] = 8'hEA;   // Untouched memory reads as NOP
        trace = $test$plusargs("TRACE");
        $readmemh(rom_hex, mem);
        if ($test$plusargs("DUMP")) begin
            $dumpfile("ricoh_5a22_regression.vcd");
            $dumpvars(0, ricoh_5a22_regression_tb);
        end

        bank_violations = 0;
        trapped    = 1'b0;
        last_fetch = -1;
        same_fetch = 0;
        use_pass_pc = $value$plusargs("PASS_PC=%h", pass_pc);
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        #1 rst_n = 1'b1;

        for (cycle_count = 0; cycle_count < max_cycles * CYCLE_SCALE && !(use_pass_pc && trapped);
             cycle_count++) @(posedge clk);
        #1;

        if (bank_violations != 0)
            $display("[FAIL] %s: %0d accesses reached bank %0d or above", test_name, bank_violations, banks);
        else if (use_pass_pc) begin
            if (trapped && trap_pc == pass_pc)
                $display("[PASS] %s (trap at %04h after %0d cycles)", test_name, trap_pc, cycle_count);
            else if (trapped)
                $display("[FAIL] %s: trapped at %04h, expected %04h", test_name, trap_pc, pass_pc);
            else
                $display("[FAIL] %s: no trap within %0d cycles (pc=%04h)", test_name, cycle_count,
                         dut.u_core.reg_pc);
        end
        else if (mem[check_addr[18:0]] === check_val[7:0])
            $display("[PASS] %s", test_name);
        else
            $display("[FAIL] %s: mem[%06h]=%02h expected %02h", test_name,
                     check_addr[23:0], mem[check_addr[18:0]], check_val[7:0]);
        $finish;
    end

endmodule

`default_nettype wire
