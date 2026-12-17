// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate12_tb;
    logic clk;
    logic rst_n;
    logic [7:0] rom [0:8191];
    logic [7:0] work_ram [0:8191];
    logic [7:0] external_read_data;
    logic [20:0] physical_address;
    tri [7:0] data_bus;
    logic rd_n;
    logic wr_n;
    logic [7:0] gpo;
    logic sync;
    logic reset_vector_low_seen;
    logic reset_vector_high_seen;
    logic work_ram_write_seen;
    logic execution_progress_seen;
    integer index;
    integer cycle_count;
    integer pass_hits;

    always_comb begin
        case (physical_address[20:13])
            8'h00: external_read_data = rom[physical_address[12:0]];
            8'hF8: external_read_data = work_ram[physical_address[12:0]];
            default: external_read_data = 8'hEA;
        endcase
    end

    assign data_bus = !rd_n ? external_read_data : 8'hZZ;

    huc6280 #(.TIMER_PRESCALE_CYCLES(8)) dut (
        .i_clk(clk), .o_clk_n(), .i_rst_n(rst_n), .o_cer_n(), .o_ce7_n(),
        .o_cek_n(), .o_adr(physical_address), .t_dat(data_bus),
        .o_rd_n(rd_n), .o_wr_n(wr_n), .i_gpi(8'h3C), .o_gpo(gpo),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_eat(4'hF),
        .o_hsm(), .o_sync(sync), .i_rdy(1'b1)
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (!rd_n && physical_address == 21'h001FFE)
            reset_vector_low_seen <= 1'b1;
        if (!rd_n && physical_address == 21'h001FFF)
            reset_vector_high_seen <= 1'b1;
        if (sync && physical_address == 21'h000008)
            execution_progress_seen <= 1'b1;
        if (!wr_n && physical_address[20:13] == 8'hF8) begin
            work_ram[physical_address[12:0]] <= data_bus;
            work_ram_write_seen <= 1'b1;
        end
    end

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        reset_vector_low_seen = 1'b0;
        reset_vector_high_seen = 1'b0;
        work_ram_write_seen = 1'b0;
        execution_progress_seen = 1'b0;
        pass_hits = 0;
        for (index = 0; index < 8192; index = index + 1) begin
            rom[index] = 8'hEA;
            work_ram[index] = 8'h00;
        end
        $readmemh("sw/huc6280_system_smoke.hex", rom);

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        for (cycle_count = 0; cycle_count < 800; cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (sync && physical_address == 21'h00002C)
                pass_hits = pass_hits + 1;
            else if (sync)
                pass_hits = 0;
            if (pass_hits == 4) begin
                #1;
                if (!reset_vector_low_seen || !reset_vector_high_seen)
                    $fatal(1, "system reset-vector fetch was not observed");
                if (!execution_progress_seen || !work_ram_write_seen)
                    $fatal(1, "system PC progress or external bus write was not observed");
                if (work_ram[0] !== 8'h3C || work_ram[1] !== 8'h77)
                    $fatal(1, "system ROM side effects failed: %02h %02h",
                           work_ram[0], work_ram[1]);
                if (gpo !== 8'hA5)
                    $fatal(1, "system GPIO side effect failed");
                $display("[PASS] huc_6280_gate12_tb");
                $finish;
                // $finish need not stop this block at once (Verilator runs on), so leave the loop.
                break;
            end
        end
        if (cycle_count == 800)
            $fatal(1, "Gate 12 timeout at physical address %05h", physical_address);
    end
endmodule : huc_6280_gate12_tb
`default_nettype wire
