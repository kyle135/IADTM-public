`timescale 1ns/1ps
`default_nettype none

module ps1_cpu_tb;
    logic        clk;
    logic        rst_n;
    logic [31:0] bus_adr;
    logic [31:0] bus_wdat;
    logic [31:0] bus_rdat;
    logic [ 3:0] bus_byte_en;
    logic        bus_we;
    logic        bus_re;
    logic        bus_ack;
    logic        irq;
    logic [ 4:0] cop2_reg_adr;
    logic        cop2_cn;
    logic        cop2_wr;
    logic        cop2_rd;
    logic [31:0] cop2_wdat;
    logic [31:0] cop2_rdat;
    logic [24:0] cop2_cmd;
    logic        cop2_cmd_valid;
    logic        cop2_busy;

    logic [31:0] bios [0:1023];
    logic [31:0] mem  [0:4095];
    int          failures;

    ps1_cpu uut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .o_bus_adr(bus_adr),
        .o_bus_wdat(bus_wdat),
        .i_bus_rdat(bus_rdat),
        .o_bus_byte_en(bus_byte_en),
        .o_bus_we(bus_we),
        .o_bus_re(bus_re),
        .i_bus_ack(bus_ack),
        .i_irq(irq),
        .o_cop2_reg_adr(cop2_reg_adr),
        .o_cop2_cn(cop2_cn),
        .o_cop2_wr(cop2_wr),
        .o_cop2_rd(cop2_rd),
        .o_cop2_wdat(cop2_wdat),
        .i_cop2_rdat(cop2_rdat),
        .o_cop2_cmd(cop2_cmd),
        .o_cop2_cmd_valid(cop2_cmd_valid),
        .i_cop2_busy(cop2_busy)
    );

    task automatic mem_write_word(input logic [31:0] addr, input logic [31:0] data);
        begin
            if ((addr & 32'h1FFF_FFFF) >= 32'h1FC0_0000) begin
                bios[(addr & 32'h0000_0FFF) >> 2] = data;
            end else begin
                mem[(addr & 32'h0000_0FFF) >> 2] = data;
            end
        end
    endtask

    always_comb begin
        if (bus_adr >= 32'h1FC0_0000) begin
            bus_rdat = bios[(bus_adr & 32'h0000_0FFF) >> 2];
        end else begin
            bus_rdat = mem[(bus_adr & 32'h0000_0FFF) >> 2];
        end
        bus_ack  = 1'b1;
    end

    always_ff @(posedge clk) begin
        if (bus_we && bus_ack) begin
            mem[(bus_adr & 32'h00000FFF) >> 2] <= bus_wdat;
        end
    end

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        irq = 1'b0;
        cop2_rdat = 32'h0;
        cop2_busy = 1'b0;
        failures = 0;

        // PS1 BIOS reset vector: virtual 0xBFC00000 -> physical 0x1FC00000.
        mem_write_word(32'hBFC00000, 32'h24090005);  // addiu $9,$0,5
        mem_write_word(32'hBFC00004, 32'hAC090000);  // sw $9,0($0)
        mem_write_word(32'h00000000, 32'h00000000);  // keep data RAM quiet otherwise

        #20;
        rst_n = 1'b1;

        repeat (80) @(posedge clk);

        if (mem[(32'h00000000 & 32'h00000FFF) >> 2] !== 32'd5) begin
            $error("RAM mismatch: expected store-to-RAM value 5, got %0d", mem[(32'h00000000 & 32'h00000FFF) >> 2]);
            failures++;
        end

        if (failures == 0) begin
            $display("PASS: ps1 CPU fetched BIOS code and executed a RAM store via mips32_1");
        end else begin
            $display("FAIL: %0d mismatches", failures);
        end

        $finish;
    end
endmodule
`default_nettype wire
