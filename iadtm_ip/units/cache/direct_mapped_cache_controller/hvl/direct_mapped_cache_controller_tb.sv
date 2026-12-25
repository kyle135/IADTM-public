// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps

module direct_mapped_cache_controller_tb;
    localparam integer ADDR_WIDTH = 32;
    localparam integer DATA_WIDTH = 32;

    reg clk = 1'b0;
    reg rst_n = 1'b0;
    reg cpu_req = 1'b0;
    reg [ADDR_WIDTH-1:0] cpu_addr = 32'h0;
    reg cpu_we = 1'b0;
    reg [DATA_WIDTH-1:0] cpu_wdata = 32'h0;
    wire cpu_ack;
    wire [DATA_WIDTH-1:0] cpu_rdata;
    wire mem_req;
    wire [ADDR_WIDTH-1:0] mem_addr;
    wire mem_we;
    wire [DATA_WIDTH-1:0] mem_wdata;
    reg mem_ack = 1'b0;
    reg [DATA_WIDTH-1:0] mem_rdata = 32'h0;

    reg [DATA_WIDTH-1:0] mem_model [0:255];

    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (mem_req) begin
            mem_ack <= 1'b1;
            if (mem_we) begin
                mem_model[mem_addr >> 2] <= mem_wdata;
            end else begin
                mem_rdata <= mem_model[mem_addr >> 2];
            end
        end else begin
            mem_ack <= 1'b0;
        end
    end

    direct_mapped_cache_controller dut (
        .clk      (clk),
        .rst_n     (rst_n),
        .invalidate(1'b0),
        .cpu_req  (cpu_req),
        .cpu_addr (cpu_addr),
        .cpu_we   (cpu_we),
        .cpu_wdata(cpu_wdata),
        .cpu_be   (4'b1111),
        .cpu_ack  (cpu_ack),
        .cpu_rdata(cpu_rdata),
        .mem_req  (mem_req),
        .mem_addr (mem_addr),
        .mem_we   (mem_we),
        .mem_wdata(mem_wdata),
        .mem_ack  (mem_ack),
        .mem_rdata(mem_rdata)
    );

    task drive_cpu;
        input req_we;
        input [ADDR_WIDTH-1:0] addr;
        input [DATA_WIDTH-1:0] data;
        begin
            cpu_req  = 1'b1;
            cpu_we   = req_we;
            cpu_addr = addr;
            cpu_wdata = data;
            @(posedge clk);
            cpu_req = 1'b0;
        end
    endtask

    task wait_for_cpu_ack;
        begin
            while (!cpu_ack) @(posedge clk);
            @(posedge clk);
        end
    endtask

    initial begin
        integer i;
        for (i = 0; i < 256; i = i + 1) begin
            mem_model[i] = 32'h0;
        end

        mem_model[0] = 32'h1111_1111;
        mem_model[1] = 32'h2222_2222;
        mem_model[2] = 32'h3333_3333;
        mem_model[3] = 32'h4444_4444;

        mem_model[64] = 32'haaaa_aaaa;
        mem_model[65] = 32'hbbbb_bbbb;
        mem_model[66] = 32'hcccc_cccc;
        mem_model[67] = 32'hdddd_dddd;

        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;

        // 1) Read miss fills a line from memory.
        drive_cpu(1'b0, 32'h0000_0000, 32'h0);
        wait_for_cpu_ack;
        if (cpu_rdata !== 32'h1111_1111) begin
            $display("FAIL: first miss returned wrong data");
            $fatal(1);
        end

        // 2) Write the same word to mark the line dirty.
        drive_cpu(1'b1, 32'h0000_0000, 32'h5555_5555);
        wait_for_cpu_ack;

        // 3) Read the same address again to confirm the write hit is visible.
        drive_cpu(1'b0, 32'h0000_0000, 32'h0);
        wait_for_cpu_ack;
        if (cpu_rdata !== 32'h5555_5555) begin
            $display("FAIL: write-hit readback mismatch");
            $fatal(1);
        end

        $display("[direct_mapped_cache_controller_tb] SIMULATION PASS");
        $finish;
    end
endmodule
