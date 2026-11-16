`timescale 1ns / 1ps
`default_nettype none

module aor3000_avalon_smoke_tb;

    logic        clk;
    logic        rst_n;
    logic [ 5:0] interrupt_vector;
    logic [31:0] avm_address;
    logic [31:0] avm_writedata;
    logic [ 3:0] avm_byteenable;
    logic [ 2:0] avm_burstcount;
    logic        avm_write;
    logic        avm_read;
    logic        avm_waitrequest;
    logic        avm_readdatavalid;
    logic [31:0] avm_readdata;

    logic [31:0] response_data;
    logic        response_valid;
    logic        saw_reset_fetch;
    logic        saw_read;

    aoR3000 dut (
        .clk               ( clk                ),
        .rst_n             ( rst_n              ),
        .cache_control     (                    ),
        .cop2_reg_adr      (                    ),
        .cop2_cn           (                    ),
        .cop2_wr           (                    ),
        .cop2_rd           (                    ),
        .cop2_wdat         (                    ),
        .cop2_rdat         ( 32'd0              ),
        .cop2_cmd          (                    ),
        .cop2_cmd_valid    (                    ),
        .cop2_busy         ( 1'b0               ),
        .interrupt_vector  ( interrupt_vector   ),
        .avm_address       ( avm_address        ),
        .avm_writedata     ( avm_writedata      ),
        .avm_byteenable    ( avm_byteenable     ),
        .avm_burstcount    ( avm_burstcount     ),
        .avm_write         ( avm_write          ),
        .avm_read          ( avm_read           ),
        .avm_waitrequest   ( avm_waitrequest    ),
        .avm_readdatavalid ( avm_readdatavalid  ),
        .avm_readdata      ( avm_readdata       )
    );

    assign avm_waitrequest   = 1'b0;
    assign avm_readdatavalid = response_valid;
    assign avm_readdata      = response_data;

    always #5 clk = ~clk;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            response_valid <= 1'b0;
            response_data  <= 32'h0000_0000;
            saw_reset_fetch <= 1'b0;
            saw_read        <= 1'b0;
        end else begin
            response_valid <= avm_read;
            response_data  <= 32'h0000_0000; // NOP: sll $0, $0, 0

            if (avm_read) begin
                saw_read <= 1'b1;
                if (avm_address == 32'h1FC0_0000 && avm_burstcount == 3'd4)
                    saw_reset_fetch <= 1'b1;
            end
        end
    end

    initial begin
        clk              = 1'b0;
        rst_n            = 1'b0;
        interrupt_vector = 6'd0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        repeat (80) @(posedge clk);

        if (!saw_read)
            $fatal(1, "aoR3000 did not issue an Avalon read after reset");
        if (!saw_reset_fetch)
            $fatal(1, "aoR3000 did not fetch a four-word burst at physical reset vector 0x1FC00000");

        $display("[aor3000_avalon_smoke_tb] PASS: reset-vector Avalon fetch observed");
        $finish;
    end

endmodule : aor3000_avalon_smoke_tb
`default_nettype wire