// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none

module mos_6502_bus_cycle_tb;
    logic clk;
    logic rst_n;
    logic irq_n;
    logic nmi_n;
    wire [7:0] cpu_data_in;
    wire [7:0] cpu_data_out;
    wire [15:0] cpu_address;
    wire cpu_read_write_n;
    wire cpu_sync;

    logic [7:0] memory [0:65535];
    logic [7:0] rmw_write_data [0:1];
    logic [15:0] page_trace [0:7];
    logic [15:0] branch_trace [0:7];
    logic [15:0] branch_cross_trace [0:7];
    integer rmw_write_count;
    integer page_trace_count;
    logic capture_page_trace;
    logic capture_branch_trace;
    logic capture_branch_cross_trace;
    integer branch_trace_count;
    integer branch_cross_trace_count;
    logic saw_nmi_vector_lo;
    logic saw_nmi_vector_hi;
    logic saw_hardware_status_push;
    integer cycles;

    mos_6502 #(.DECIMAL_ENABLE(1'b0)) dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_phi1(1'b0), .i_m2_ext(1'b1),
        .i_irq_n(irq_n), .i_nmi_n(nmi_n), .i_ready_n(1'b1), .i_so_n(1'b1),
        .i_dat(cpu_data_in), .o_dat(cpu_data_out), .o_adr(cpu_address),
        .o_rd_wr_n(cpu_read_write_n), .o_sync(cpu_sync), .o_phi2_stopped()
    );

    assign cpu_data_in = memory[cpu_address];

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (!cpu_read_write_n) begin
            memory[cpu_address] <= cpu_data_out;
            if (cpu_address == 16'hC100) begin
                if (rmw_write_count < 2)
                    rmw_write_data[rmw_write_count] = cpu_data_out;
                rmw_write_count = rmw_write_count + 1;
            end
            if ((cpu_address[15:8] == 8'h01) && ((cpu_data_out & 8'h10) == 0))
                saw_hardware_status_push = 1'b1;
        end
        if (cpu_read_write_n && (cpu_address == 16'hFFFA))
            saw_nmi_vector_lo = 1'b1;
        if (cpu_read_write_n && (cpu_address == 16'hFFFB))
            saw_nmi_vector_hi = 1'b1;
    end

    always @(negedge clk) begin
        if (cpu_sync && (cpu_address == 16'h8002)) begin
            capture_page_trace = 1'b1;
            page_trace_count = 0;
        end else if (capture_page_trace && cpu_sync) begin
            capture_page_trace = 1'b0;
        end

        if (capture_page_trace) begin
            if (page_trace_count < 8)
                page_trace[page_trace_count] = cpu_address;
            page_trace_count = page_trace_count + 1;
        end

        if (cpu_sync && (cpu_address == 16'h8005)) begin
            capture_branch_trace = 1'b1;
            branch_trace_count = 0;
        end else if (capture_branch_trace && cpu_sync) begin
            capture_branch_trace = 1'b0;
        end
        if (capture_branch_trace) begin
            branch_trace[branch_trace_count] = cpu_address;
            branch_trace_count = branch_trace_count + 1;
        end

        if (cpu_sync && (cpu_address == 16'h90FD)) begin
            capture_branch_cross_trace = 1'b1;
            branch_cross_trace_count = 0;
        end else if (capture_branch_cross_trace && cpu_sync) begin
            capture_branch_cross_trace = 1'b0;
        end
        if (capture_branch_cross_trace) begin
            branch_cross_trace[branch_cross_trace_count] = cpu_address;
            branch_cross_trace_count = branch_cross_trace_count + 1;
        end
    end

    initial begin
        rst_n = 1'b0;
        irq_n = 1'b1;
        nmi_n = 1'b1;
        rmw_write_count = 0;
        page_trace_count = 0;
        capture_page_trace = 1'b0;
        capture_branch_trace = 1'b0;
        capture_branch_cross_trace = 1'b0;
        branch_trace_count = 0;
        branch_cross_trace_count = 0;
        saw_nmi_vector_lo = 1'b0;
        saw_nmi_vector_hi = 1'b0;
        saw_hardware_status_push = 1'b0;
        cycles = 0;
        for (int address = 0; address < 65536; address = address + 1)
            memory[address] = 8'hEA;

        memory[16'hFFFC] = 8'h00;
        memory[16'hFFFD] = 8'h80;
        memory[16'hFFFA] = 8'hFD;
        memory[16'hFFFB] = 8'h90;
        memory[16'h8000] = 8'hA2; // LDX #$01
        memory[16'h8001] = 8'h01;
        memory[16'h8002] = 8'hBD; // LDA $C0FF,X
        memory[16'h8003] = 8'hFF;
        memory[16'h8004] = 8'hC0;
        memory[16'h8005] = 8'hD0; // BNE $8009, taken without crossing
        memory[16'h8006] = 8'h02;
        memory[16'h8007] = 8'hEA;
        memory[16'h8008] = 8'hEA;
        memory[16'h8009] = 8'h0E; // ASL $C100
        memory[16'h800A] = 8'h00;
        memory[16'h800B] = 8'hC1;
        memory[16'h800C] = 8'hEA;
        memory[16'h90FD] = 8'hD0; // BNE $9101, taken across a page
        memory[16'h90FE] = 8'h02;
        memory[16'h9101] = 8'hEA;
        memory[16'hC100] = 8'h41;

        repeat (2) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;

        while ((cycles < 40) && (rmw_write_count < 1)) begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;
        end
        @(negedge clk);
        nmi_n = 1'b0;
        @(negedge clk);
        nmi_n = 1'b1;

        while ((cycles < 80) && (branch_cross_trace_count < 4)) begin
            @(posedge clk);
            #1;
            cycles = cycles + 1;
        end

        if (rmw_write_count != 2)
            $fatal(1, "FAIL: ASL absolute expected original/final writes, got %0d", rmw_write_count);
        if ((rmw_write_data[0] !== 8'h41) || (rmw_write_data[1] !== 8'h82))
            $fatal(1, "FAIL: ASL write trace got %02h,%02h expected 41,82",
                   rmw_write_data[0], rmw_write_data[1]);
        if (page_trace_count != 5)
            $fatal(1, "FAIL: LDA abs,X crossing expected 5 cycles, got %0d",
                   page_trace_count);
        if ((page_trace[0] !== 16'h8002) || (page_trace[1] !== 16'h8003) ||
            (page_trace[2] !== 16'h8004) || (page_trace[3] !== 16'hC000) ||
            (page_trace[4] !== 16'hC100))
            $fatal(1, "FAIL: LDA abs,X crossing trace %04h,%04h,%04h,%04h,%04h",
                   page_trace[0], page_trace[1], page_trace[2], page_trace[3], page_trace[4]);
             if ((branch_trace_count != 3) || (branch_trace[0] !== 16'h8005) ||
                 (branch_trace[1] !== 16'h8006) || (branch_trace[2] !== 16'h8007))
                 $fatal(1, "FAIL: BNE non-cross trace count=%0d %04h,%04h,%04h",
                     branch_trace_count, branch_trace[0], branch_trace[1], branch_trace[2]);
             if ((branch_cross_trace_count != 4) || (branch_cross_trace[0] !== 16'h90FD) ||
                 (branch_cross_trace[1] !== 16'h90FE) || (branch_cross_trace[2] !== 16'h90FF) ||
                 (branch_cross_trace[3] !== 16'h9001))
                 $fatal(1, "FAIL: BNE crossing trace count=%0d %04h,%04h,%04h,%04h",
                     branch_cross_trace_count, branch_cross_trace[0], branch_cross_trace[1],
                     branch_cross_trace[2], branch_cross_trace[3]);
        if (!saw_nmi_vector_lo || !saw_nmi_vector_hi)
            $fatal(1, "FAIL: NMI edge during RMW was not serviced through FFFA/FFFB");
        if (!saw_hardware_status_push)
            $fatal(1, "FAIL: NMI status push did not clear B flag");

        $display("PASS: mos_6502 Gate T RMW, indexed, branch, and NMI traces");
        $finish;
    end
endmodule

`default_nettype wire
