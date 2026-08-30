`timescale 1ns/1ps
`default_nettype none

// ============================================================================
// nes_cart_tb -- directed checks for nes_cart/nes_mapper0's PRG read path.
//
// Content-agnostic: rather than asserting against specific ROM bytes (which
// change every time `make nes_rom` regenerates hdl/nes_prg_data.hex), each
// check cross-references nes_cart's normal read port against a direct peek
// into the underlying storage array, so this passes regardless of which ROM
// is currently embedded.
// ============================================================================

module nes_cart_tb;

    reg         clk;
    reg         rst_n;
    reg  [15:0] cpu_adr;
    reg         cpu_wr;
    reg  [7:0]  cpu_wdat;
    wire [7:0]  cpu_rdat;
    wire        cpu_sel;
    wire [12:0] ppu_adr;
    wire [7:0]  ppu_rdat;
    wire        ppu_wr;
    wire [7:0]  ppu_wdat;

    assign ppu_adr  = 13'h0;
    assign ppu_wr   = 1'b0;
    assign ppu_wdat = 8'h0;

    nes_cart dut (
        .i_clk      (clk),
        .i_rst_n    (rst_n),
        .i_cpu_adr  (cpu_adr),
        .i_cpu_wr   (cpu_wr),
        .i_cpu_wdat (cpu_wdat),
        .o_cpu_rdat (cpu_rdat),
        .o_cpu_sel  (cpu_sel)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    task automatic check_eq8(input [7:0] got, input [7:0] exp, input [511:0] msg);
        begin
            if (got !== exp)
                $fatal(1, "FAIL: %0s got=%02h exp=%02h", msg, got, exp);
        end
    endtask

    task automatic check_eq1(input got, input exp, input [511:0] msg);
        begin
            if (got !== exp)
                $fatal(1, "FAIL: %0s got=%0d exp=%0d", msg, got, exp);
        end
    endtask

    reg [15:0] prg_offset;
    initial begin
        rst_n    = 1'b0;
        cpu_adr  = 16'h0000;
        cpu_wr   = 1'b0;
        cpu_wdat = 8'h00;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // $8000-$BFFF and $C000-$FFFF must both mirror the same 16KB PRG image
        // (real NROM-128 hardware wiring: CPU address bit 14 isn't connected to
        // the ROM), and each must match the underlying storage array directly.
        for (int i = 0; i < 16; i = i + 1) begin
            prg_offset = i * 1024;

            cpu_adr = 16'h8000 + prg_offset;
            #1;
            check_eq1(cpu_sel, 1'b1, "o_cpu_sel asserted at $8000+offset");
            check_eq8(cpu_rdat, dut.g_mapper0.u_mapper.u_prg_banks.r_mem[prg_offset],
                      "PRG read at $8000+offset matches storage");

            cpu_adr = 16'hC000 + prg_offset;
            #1;
            check_eq1(cpu_sel, 1'b1, "o_cpu_sel asserted at $C000+offset");
            check_eq8(cpu_rdat, dut.g_mapper0.u_mapper.u_prg_banks.r_mem[prg_offset],
                      "PRG read at $C000+offset matches storage (mirrors $8000 window)");
        end

        // Below $8000, the cart claims nothing yet (WRAM lands in a later phase).
        cpu_adr = 16'h6000;
        #1;
        check_eq1(cpu_sel, 1'b0, "o_cpu_sel not asserted below $8000");

        $display("PASS: nes_cart directed PRG mirroring checks");
        $finish;
    end

endmodule

`default_nettype wire
