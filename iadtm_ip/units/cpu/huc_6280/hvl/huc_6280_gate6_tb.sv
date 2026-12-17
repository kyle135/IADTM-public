// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module huc_6280_gate6_tb;
    logic clk;
    logic rst_n;
    logic [7:0] memory [0:65535];
    wire [7:0] read_data;
    logic [7:0] write_data;
    logic [15:0] address;
    logic write_enable;
    integer index;
    integer program_counter;
    integer transfer_writes;

    // The HuC6280's zero page ($2000) and stack ($2100) are kept at $0000 and $0100 of
    // this flat memory, so the 6502-style checks of $00xx / $01xx hold.
    wire [15:0] mem_address = (address[15:9] == 7'b0010000) ? {7'd0, address[8:0]} : address;
    assign read_data = memory[mem_address];

    huc_6280_core dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_rdy(1'b1), .i_data(read_data),
        .i_irq1_n(1'b1), .i_irq2_n(1'b1), .i_nmi_n(1'b1), .i_tiq_n(1'b1),
        .o_addr(address), .o_data(write_data), .o_write(write_enable),
        .o_sync(), .o_hsm()
    );

    always #5 clk = ~clk;
    always @(posedge clk) begin
        if (write_enable) begin
            memory[mem_address] <= write_data;
            if (address == 16'h3000)
                transfer_writes <= transfer_writes + 1;
        end
    end

    task automatic initialize_memory;
        begin
            rst_n = 1'b0;
            transfer_writes = 0;
            for (index = 0; index < 65536; index = index + 1)
                memory[index] = 8'hEA;
            memory[16'hFFFE] = 8'h00;
            memory[16'hFFFF] = 8'h80;
            program_counter = 16'h8000;
        end
    endtask

    task automatic emit(input [7:0] value);
        begin
            memory[program_counter] = value;
            program_counter = program_counter + 1;
        end
    endtask

    task automatic emit_transfer(
        input [7:0] opcode,
        input [15:0] source_address,
        input [15:0] destination_address,
        input [15:0] length
    );
        begin
            emit(opcode);
            emit(source_address[7:0]); emit(source_address[15:8]);
            emit(destination_address[7:0]); emit(destination_address[15:8]);
            emit(length[7:0]); emit(length[15:8]);
        end
    endtask

    task automatic run_cycles(input integer cycles);
        begin
            repeat (4) @(posedge clk);
            rst_n = 1'b1;
            repeat (cycles) @(posedge clk);
            #1;
        end
    endtask

    task automatic load_source;
        begin
            memory[16'h1000] = 8'h11;
            memory[16'h1001] = 8'h22;
            memory[16'h1002] = 8'h33;
            memory[16'h1003] = 8'h44;
        end
    endtask

    initial begin
        clk = 1'b0;

        initialize_memory();
        load_source();
        emit(8'hA9); emit(8'hA5);
        emit(8'hA2); emit(8'h5A);
        emit(8'hA0); emit(8'h3C);
        emit_transfer(8'h73, 16'h1000, 16'h3000, 16'h0004);
        emit(8'h8D); emit(8'h00); emit(8'h02);
        emit(8'h8E); emit(8'h01); emit(8'h02);
        emit(8'h8C); emit(8'h02); emit(8'h02);
        run_cycles(180);
        if ({memory[16'h3000], memory[16'h3001], memory[16'h3002], memory[16'h3003]} !== 32'h11223344)
            $fatal(1, "TII failed");
        if ({memory[16'h0200], memory[16'h0201], memory[16'h0202]} !== 24'hA55A3C)
            $fatal(1, "block transfer changed A/X/Y");

        initialize_memory();
        load_source();
        emit_transfer(8'hC3, 16'h1003, 16'h3003, 16'h0004);
        run_cycles(120);
        if ({memory[16'h3000], memory[16'h3001], memory[16'h3002], memory[16'h3003]} !== 32'h11223344)
            $fatal(1, "TDD failed");

        initialize_memory();
        load_source();
        emit_transfer(8'hD3, 16'h1000, 16'h3000, 16'h0004);
        run_cycles(120);
        if (memory[16'h3000] !== 8'h44 || transfer_writes !== 4)
            $fatal(1, "TIN failed");

        initialize_memory();
        load_source();
        emit_transfer(8'hE3, 16'h1000, 16'h3000, 16'h0004);
        run_cycles(120);
        if ({memory[16'h3000], memory[16'h3001]} !== 16'h3344)
            $fatal(1, "TIA failed");

        initialize_memory();
        load_source();
        emit_transfer(8'hF3, 16'h1000, 16'h3000, 16'h0004);
        run_cycles(120);
        if ({memory[16'h3000], memory[16'h3001], memory[16'h3002], memory[16'h3003]} !== 32'h11221122)
            $fatal(1, "TAI failed");

        initialize_memory();
        load_source();
        emit_transfer(8'hC3, 16'h1003, 16'h0001, 16'h0004);
        run_cycles(120);
        if ({memory[16'hFFFE], memory[16'hFFFF], memory[16'h0000], memory[16'h0001]} !== 32'h11223344)
            $fatal(1, "TDD address wrapping failed");

        initialize_memory();
        load_source();
        emit_transfer(8'hD3, 16'h1000, 16'h3000, 16'h0000);
        emit(8'hA9); emit(8'h5A); emit(8'h8D); emit(8'h03); emit(8'h02);
        run_cycles(40);
        if (transfer_writes < 2 || memory[16'h0203] !== 8'hEA)
            $fatal(1, "zero length did not continue as 65536 bytes");

        $display("[PASS] huc_6280_gate6_tb");
        $finish;
    end
endmodule : huc_6280_gate6_tb
`default_nettype wire