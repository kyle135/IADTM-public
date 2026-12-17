// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate7_tb;
    logic clk;
    logic rst_n;
    logic [7:0] base_rom [0:8191];
    logic [7:0] remapped_rom [0:8191];
    logic [7:0] result_memory [0:31];
    logic [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] logical_address;
    logic [20:0] physical_address;
    logic write_enable;
    logic mpr_write;
    logic [7:0] mpr_mask;
    logic [7:0] mpr_wdata;
    logic [7:0] mpr_rdata;
    logic cer_n;
    logic ce7_n;
    logic cek_n;
    logic cer_seen;
    logic ce7_seen;
    logic cek_seen;
    integer logical_pc;
    integer page_index;
    integer cycle_count;

    always_comb begin
        case (physical_address[20:13])
            8'h00: read_data = base_rom[physical_address[12:0]];
            8'hA0: read_data = result_memory[physical_address[4:0]];
            8'hA4: read_data = remapped_rom[physical_address[12:0]];
            8'hF8: read_data = (physical_address[12:0] == 13'h0000) ? 8'h11 : 8'hEA;
            8'hFF: begin
                case (physical_address[12:0])
                    13'h03FF: read_data = 8'h22;
                    13'h0400: read_data = 8'h33;
                    default:  read_data = 8'hEA;
                endcase
            end
            default: read_data = 8'hEA;
        endcase
    end

    huc_6280_core u_core (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .i_mpr_rdata(mpr_rdata), .o_addr(logical_address), .o_data(write_data),
        .o_write(write_enable), .o_sync(), .o_hsm(), .o_mpr_write(mpr_write),
        .o_mpr_mask(mpr_mask), .o_mpr_wdata(mpr_wdata)
    );

    huc_6280_mmu u_mmu (
        .i_clk(clk), .i_rst_n(rst_n), .i_logical_addr(logical_address),
        .i_mpr_write(mpr_write), .i_mpr_mask(mpr_mask), .i_mpr_wdata(mpr_wdata),
        .o_mpr_rdata(mpr_rdata), .o_physical_addr(physical_address),
        .o_cer_n(cer_n), .o_ce7_n(ce7_n), .o_cek_n(cek_n)
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (write_enable && physical_address[20:13] == 8'hA0)
            result_memory[physical_address[4:0]] <= write_data;
        if (!cer_n)
            cer_seen <= 1'b1;
        if (!ce7_n)
            ce7_seen <= 1'b1;
        if (!cek_n)
            cek_seen <= 1'b1;
    end

    task automatic emit(input [7:0] value);
        integer page_offset;
        begin
            page_offset = logical_pc & 16'h1FFF;
            base_rom[page_offset] = value;
            remapped_rom[page_offset] = value;
            logical_pc = logical_pc + 1;
        end
    endtask

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        cer_seen = 1'b0;
        ce7_seen = 1'b0;
        cek_seen = 1'b0;
        logical_pc = 16'h8000;
        for (page_index = 0; page_index < 8192; page_index = page_index + 1) begin
            base_rom[page_index] = 8'hEA;
            remapped_rom[page_index] = 8'hEA;
        end
        for (page_index = 0; page_index < 32; page_index = page_index + 1)
            result_memory[page_index] = 8'hEA;
        base_rom[13'h1FFE] = 8'h00;
        base_rom[13'h1FFF] = 8'h80;

        for (page_index = 0; page_index < 8; page_index = page_index + 1) begin
            emit(8'hA9); emit(8'hA0 + page_index);
            emit(8'h53); emit(8'h01 << page_index);
        end
        for (page_index = 0; page_index < 8; page_index = page_index + 1) begin
            emit(8'h43); emit(8'h01 << page_index);
            emit(8'h8D); emit(8'h00 + page_index); emit(8'h1F);
        end
        emit(8'hA9); emit(8'hF8);
        emit(8'h53); emit(8'h02);
        emit(8'hAD); emit(8'h00); emit(8'h20);
        emit(8'hA9); emit(8'hFF);
        emit(8'h53); emit(8'h04);
        emit(8'hAD); emit(8'hFF); emit(8'h43);
        emit(8'hAD); emit(8'h00); emit(8'h44);
        emit(8'hA9); emit(8'h5A);
        emit(8'h8D); emit(8'h10); emit(8'h1F);
        emit(8'h4C); emit(logical_pc[7:0]); emit(logical_pc[15:8]);

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        for (cycle_count = 0; cycle_count < 1200; cycle_count = cycle_count + 1) begin
            @(posedge clk);
            if (result_memory[16] === 8'h5A) begin
                for (page_index = 0; page_index < 8; page_index = page_index + 1) begin
                    if (result_memory[page_index] !== (8'hA0 + page_index))
                        $fatal(1, "TAM/TMA failed for MPR%0d", page_index);
                end
                if (!cer_seen || !ce7_seen || !cek_seen)
                    $fatal(1, "chip-select decode was not observed");
                $display("[PASS] huc_6280_gate7_tb");
                $finish;
                // $finish need not stop this block at once (Verilator runs on), so leave the loop.
                break;
            end
        end
        if (cycle_count == 1200)
            $fatal(1, "Gate 7 timeout at physical address %05h", physical_address);
    end
endmodule : huc_6280_gate7_tb
`default_nettype wire