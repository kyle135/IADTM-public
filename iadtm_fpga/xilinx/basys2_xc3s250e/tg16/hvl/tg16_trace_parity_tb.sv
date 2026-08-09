`timescale 1ns/1ps
`default_nettype none
module tg16_trace_parity_tb;
    localparam integer TRACE_ENTRIES = 512;
    localparam integer TRACE_WIDTH = 144;

    logic clk;
    logic rstn;
    wire [20:0] physical_address;
    wire sync;
    integer generate_trace;
    integer trace_file;
    integer fetch_count;
    integer cycle_count;
    string trace_path;
    logic [TRACE_WIDTH-1:0] reference_trace [0:TRACE_ENTRIES-1];
    logic [TRACE_WIDTH-1:0] current_trace;

    tg16_system dut (
        .i_clk(clk),
        .i_rstn(rstn),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'h3C),
        .i_video_rdata(8'h00),
        .o_gpio(),
        .o_physical_address(physical_address),
        .o_read_n(),
        .o_write_n(),
        .o_video_access(),
        .o_video_vdc_select(),
        .o_video_write(),
        .o_video_addr(),
        .o_video_wdata(),
        .o_sync(sync),
        .o_high_speed(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always_comb begin
        current_trace = {
            physical_address,
            dut.w_data_bus,
            dut.u_cpu.u_baseline_core.u_registers.o_a,
            dut.u_cpu.u_baseline_core.u_registers.o_x,
            dut.u_cpu.u_baseline_core.u_registers.o_y,
            dut.u_cpu.u_baseline_core.u_registers.o_s,
            dut.u_cpu.u_baseline_core.u_registers.o_p,
            dut.u_cpu.u_mmu.r_mpr[0],
            dut.u_cpu.u_mmu.r_mpr[1],
            dut.u_cpu.u_mmu.r_mpr[2],
            dut.u_cpu.u_mmu.r_mpr[3],
            dut.u_cpu.u_mmu.r_mpr[4],
            dut.u_cpu.u_mmu.r_mpr[5],
            dut.u_cpu.u_mmu.r_mpr[6],
            dut.u_cpu.u_mmu.r_mpr[7],
            dut.u_cpu.o_hsm,
            10'd0
        };
    end

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rstn = 1'b0;
        generate_trace = 0;
        fetch_count = 0;
        trace_path = "hvl/reference/huc6280_system_smoke.trace";
        void'($value$plusargs("GENERATE_TRACE=%d", generate_trace));
        void'($value$plusargs("TRACE_FILE=%s", trace_path));

        if (generate_trace != 0) begin
            trace_file = $fopen(trace_path, "w");
            if (trace_file == 0)
                $fatal(1, "could not open trace output: %s", trace_path);
        end
        else begin
            $readmemh(trace_path, reference_trace);
        end

        repeat (4) @(posedge clk);
        rstn = 1'b1;

        for (cycle_count = 0;
             cycle_count < 200000 && fetch_count < TRACE_ENTRIES;
             cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (sync) begin
                #1;
                if (generate_trace != 0)
                    $fdisplay(trace_file, "%036h", current_trace);
                else if (current_trace !== reference_trace[fetch_count])
                    $fatal(1,
                           "trace mismatch[%0d] expected=%036h actual=%036h",
                           fetch_count, reference_trace[fetch_count], current_trace);
                fetch_count = fetch_count + 1;
            end
        end

        if (generate_trace != 0)
            $fclose(trace_file);
        if (fetch_count != TRACE_ENTRIES)
            $fatal(1, "trace timeout after %0d/%0d fetches at phys=%05h",
                   fetch_count, TRACE_ENTRIES, physical_address);

        $display("[PASS] tg16_trace_parity_tb entries=%0d mode=%s",
                 fetch_count, generate_trace != 0 ? "generate" : "compare");
        $finish;
    end
endmodule : tg16_trace_parity_tb
`default_nettype wire
