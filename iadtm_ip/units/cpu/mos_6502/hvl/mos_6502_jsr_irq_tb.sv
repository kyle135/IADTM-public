// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
//  File:        mos_6502_jsr_irq_tb.sv
//  Module:      mos_6502_jsr_irq_tb
//  Description:
//      An interrupt taken at the first fetch boundary after a JSR. The instruction
//      register still holds the JSR opcode there, and the core used to push the
//      subroutine address - 1 (the JSR return-address rule) for the interrupt as well, so
//      RTI resumed one byte early. Castlevania III (MMC5 IRQ during JSR $E2E6) crashed on
//      it. The bench holds IRQ low from the JSR opcode fetch until the vector read and
//      checks: the interrupt pushes $9000 (the subroutine's first byte), RTI resumes at
//      $9000, and the subroutine's RTS returns to $8004 after the JSR.
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module mos_6502_jsr_irq_tb;
    logic        clk, rst_n, irq_n;
    wire  [7:0]  cpu_data_in, cpu_data_out;
    wire  [15:0] cpu_address;
    wire         cpu_read_write_n, cpu_sync;

    logic [7:0]  memory [0:65535];
    logic [15:0] sync_trace [0:31];
    logic [7:0]  push_data [0:2];
    integer      sync_count, push_count, cycles;
    logic        in_irq_push;

    mos_6502 #(.DECIMAL_ENABLE(1'b0)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_phi1(1'b0), .i_m2_ext(1'b1),
        .i_irq_n(irq_n), .i_nmi_n(1'b1), .i_ready_n(1'b1), .i_so_n(1'b1),
        .i_dat(cpu_data_in), .o_dat(cpu_data_out), .o_adr(cpu_address),
        .o_rd_wr_n(cpu_read_write_n), .o_sync(cpu_sync), .o_phi2_stopped()
    );

    assign cpu_data_in = memory[cpu_address];

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!cpu_read_write_n) begin
            memory[cpu_address] <= cpu_data_out;
            // Keep the last three stack writes before the vector read: the interrupt's
            if (in_irq_push && (cpu_address[15:8] == 8'h01)) begin
                push_data[0] = push_data[1];
                push_data[1] = push_data[2];
                push_data[2] = cpu_data_out;
                push_count = push_count + 1;
            end
        end
        // IRQ goes low with the JSR opcode fetch and is released at the vector read
        if (cpu_sync && (cpu_address == 16'h8001)) begin
            irq_n       <= 1'b0;
            in_irq_push <= 1'b1;
        end
        if (cpu_read_write_n && (cpu_address == 16'hFFFE)) begin
            irq_n       <= 1'b1;
            in_irq_push <= 1'b0;
        end
    end

    always @(negedge clk)
        if (cpu_sync && (sync_count < 32)) begin
            sync_trace[sync_count] = cpu_address;
            sync_count = sync_count + 1;
        end

    function automatic bit f_seen_after(input logic [15:0] a, input logic [15:0] b);
        // b appears as the next fetch after the first a
        for (int k = 0; k < sync_count - 1; k++)
            if (sync_trace[k] == a) return sync_trace[k + 1] == b;
        return 1'b0;
    endfunction

    initial begin
        rst_n = 1'b0; irq_n = 1'b1; in_irq_push = 1'b0;
        sync_count = 0; push_count = 0; cycles = 0;
        for (int a = 0; a < 65536; a++) memory[a] = 8'hEA;
        memory[16'hFFFC] = 8'h00; memory[16'hFFFD] = 8'h80;   // reset  $8000
        memory[16'hFFFE] = 8'h00; memory[16'hFFFF] = 8'hA0;   // IRQ    $A000
        memory[16'h8000] = 8'h58;                             // CLI
        memory[16'h8001] = 8'h20;                             // JSR $9000
        memory[16'h8002] = 8'h00; memory[16'h8003] = 8'h90;
        memory[16'h8004] = 8'h4C;                             // JMP $8004
        memory[16'h8005] = 8'h04; memory[16'h8006] = 8'h80;
        memory[16'h9000] = 8'hE8;                             // INX
        memory[16'h9001] = 8'h60;                             // RTS
        memory[16'hA000] = 8'h40;                             // RTI

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        while ((cycles < 200) && !((sync_count > 2) && (sync_trace[sync_count - 1] == 16'h8004))) begin
            @(posedge clk); #1; cycles++;
        end

        if (push_count != 5)
            $fatal(1, "FAIL: expected 5 stack writes (JSR 2, IRQ 3) before the vector, got %0d", push_count);
        // push_data[0..2] = PCH, PCL, P
        if ({push_data[0], push_data[1]} !== 16'h9000)
            $fatal(1, "FAIL: IRQ after JSR pushed PC %02h%02h, expected 9000",
                   push_data[0], push_data[1]);
        if (!f_seen_after(16'hA000, 16'h9000))
            $fatal(1, "FAIL: RTI did not resume at the subroutine's first byte $9000");
        if (!f_seen_after(16'h9001, 16'h8004))
            $fatal(1, "FAIL: RTS did not return to $8004 after the JSR");

        $display("PASS: mos_6502 IRQ after JSR pushes the subroutine address and returns cleanly");
        $finish;
    end
endmodule

`default_nettype wire
