`timescale 1ns/1ps
`default_nettype none
module tg16_vdc_tb;
    logic clk;
    logic rst_n;
    logic cs;
    logic wr;
    logic addr;
    logic [7:0] wdata;
    logic hsync_stb;
    logic vblank_stb;
    wire [7:0] rdata;
    wire irq1_n;

    tg16_vdc dut (
        .i_clk(clk),
        .i_rst_n(rst_n),
        .i_cs(cs),
        .i_write(wr),
        .i_adr(addr),
        .i_wdata(wdata),
        .i_hsync_stb(hsync_stb),
        .i_vblank_stb(vblank_stb),
        .o_rdat(rdata),
        .o_irq1_n(irq1_n)
    );

    always #5 clk = ~clk;

    task automatic cpu_write(input logic a, input logic [7:0] d);
        begin
            cs = 1'b1;
            wr = 1'b1;
            addr = a;
            wdata = d;
            @(posedge clk);
            cs = 1'b0;
            wr = 1'b0;
            addr = 1'b0;
            wdata = 8'h00;
        end
    endtask

    task automatic cpu_read(input logic a, output logic [7:0] d);
        begin
            cs = 1'b1;
            wr = 1'b0;
            addr = a;
            @(posedge clk);
            #1;
            d = rdata;
            cs = 1'b0;
            addr = 1'b0;
        end
    endtask

    logic [7:0] rd0;
    logic [7:0] rd1;
    logic [7:0] status;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        cs = 1'b0;
        wr = 1'b0;
        addr = 1'b0;
        wdata = 8'h00;
        hsync_stb = 1'b0;
        vblank_stb = 1'b0;

        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        // Select MAWR and write address 0x0010.
        cpu_write(1'b0, 8'h00);
        cpu_write(1'b1, 8'h10);
        cpu_write(1'b1, 8'h00);

        // Write one VRAM word at MAWR (0xBEEF), auto-increment MAWR.
        cpu_write(1'b0, 8'h02);
        cpu_write(1'b1, 8'hEF);
        cpu_write(1'b1, 8'hBE);

        // Select MARR and set read address to 0x0010.
        cpu_write(1'b0, 8'h01);
        cpu_write(1'b1, 8'h10);
        cpu_write(1'b1, 8'h00);

        // Select VRR and read low then high byte from prefetched word.
        cpu_write(1'b0, 8'h03);
        cpu_read(1'b1, rd0);
        cpu_read(1'b1, rd1);

        if (rd0 !== 8'hBE)
            $fatal(1, "VRR first-byte mismatch exp=BE got=%02h", rd0);
        if (rd1 !== 8'h00)
            $fatal(1, "VRR second-byte mismatch exp=00 got=%02h", rd1);

        // Trigger VBlank IRQ and verify active-low IRQ1 assertion.
        @(posedge clk);
        vblank_stb = 1'b1;
        @(posedge clk);
        vblank_stb = 1'b0;
        @(posedge clk);
        if (irq1_n !== 1'b0)
            $fatal(1, "IRQ1 did not assert low on vblank");

        // Status read should expose IRQ pending and clear it.
        cpu_read(1'b0, status);
        if (status[0] !== 1'b1)
            $fatal(1, "Status ready flag not asserted on status read");
        @(posedge clk);
        if (irq1_n !== 1'b1)
            $fatal(1, "IRQ1 did not clear after status read");

        $display("[PASS] tg16_vdc_tb");
        $finish;
    end
endmodule : tg16_vdc_tb
`default_nettype wire
