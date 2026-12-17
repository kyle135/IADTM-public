// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module apb_vga_tb;
    localparam int D = 32;
    localparam int A = 24;

    reg                 pclk;
    reg                 presetn;
    reg [A-1:0]         paddr;
    reg [2:0]           pprot;
    reg [0:0]           pselx;
    reg                 penable;
    reg                 pwrite;
    reg [D-1:0]         pwdata;
    reg [(D/8)-1:0]     pstrb;
    wire                pready;
    wire [D-1:0]        prdata;
    wire                pslverr;

    integer pass_count;
    integer fail_count;

    always #5 pclk = ~pclk;

    task automatic apb_write(input [A-1:0] addr, input [D-1:0] data);
    begin
        @(posedge pclk);
        paddr   <= addr;
        pwrite  <= 1'b1;
        pselx   <= 1'b1;
        penable <= 1'b0;
        pwdata  <= data;
        pstrb   <= '1;

        @(posedge pclk);
        penable <= 1'b1;

        @(posedge pclk);
        pselx   <= 1'b0;
        penable <= 1'b0;
        pwrite  <= 1'b0;

        if (!pslverr) pass_count = pass_count + 1;
        else fail_count = fail_count + 1;
    end
    endtask

    task automatic apb_read(input [A-1:0] addr, input [D-1:0] exp_data);
    begin
        @(posedge pclk);
        paddr   <= addr;
        pwrite  <= 1'b0;
        pselx   <= 1'b1;
        penable <= 1'b0;

        @(posedge pclk);
        penable <= 1'b1;

        @(posedge pclk);
        if (!pslverr && prdata == exp_data) pass_count = pass_count + 1;
        else fail_count = fail_count + 1;

        pselx   <= 1'b0;
        penable <= 1'b0;
    end
    endtask

    task automatic apb_read_err(input [A-1:0] addr);
    begin
        @(posedge pclk);
        paddr   <= addr;
        pwrite  <= 1'b0;
        pselx   <= 1'b1;
        penable <= 1'b0;

        @(posedge pclk);
        penable <= 1'b1;

        @(posedge pclk);
        if (pslverr) pass_count = pass_count + 1;
        else fail_count = fail_count + 1;

        pselx   <= 1'b0;
        penable <= 1'b0;
    end
    endtask

    apb_vga
    #(
        .D(D),
        .A(A),
        .MAX_W(16),
        .MAX_H(16),
        .H_ACTIVE(16),
        .V_ACTIVE(16)
    ) dut (
        .i_pclk    (pclk),
        .i_presetn (presetn),
        .i_paddr   (paddr),
        .i_pprot   (pprot),
        .i_pselx   (pselx),
        .i_penable (penable),
        .i_pwrite  (pwrite),
        .i_pwdata  (pwdata),
        .i_pstrb   (pstrb),
        .o_pready  (pready),
        .o_prdata  (prdata),
        .o_pslverr (pslverr),
        .i_red     ('0),
        .i_green   ('0),
        .i_blue    ('0),
        .o_vga_r   (),
        .o_vga_g   (),
        .o_vga_b   (),
        .o_hsync   (),
        .o_vsync   (),
        .o_vga_sync(),
        .o_vga_blank(),
        .o_vga_clock()
    );

    initial begin
        pclk = 1'b0;
        presetn = 1'b0;
        paddr = '0;
        pprot = '0;
        pselx = '0;
        penable = 1'b0;
        pwrite = 1'b0;
        pwdata = '0;
        pstrb = '0;
        pass_count = 0;
        fail_count = 0;

        repeat (5) @(posedge pclk);
        presetn = 1'b1;

        apb_write(24'h001000, 32'h0033_AA55);
        apb_read(24'h001000, 32'h0000_0000);    // the framebuffer window is write-only
        apb_read(24'h000000, 32'h5647_4150);
        apb_write(24'h00000C, 32'h000F_00FF);
        apb_read(24'h00000C, 32'h000F_00FF);
        apb_write(24'h000008, 32'h0000_0003);
        apb_read(24'h000008, 32'h0000_0003);
        apb_read(24'h000004, 32'h0000_0003);    // STATUS: last write word 0, both control bits
        apb_write(24'h00100C, 32'h0000_0001);   // framebuffer word 3
        apb_read(24'h000004, 32'h0000_000F);    // STATUS: last write word 3
        apb_write(24'h000008, 32'h0000_0002);   // framebuffer writes off
        apb_write(24'h001014, 32'h0000_0001);   // framebuffer word 5, dropped
        apb_read(24'h000004, 32'h0000_000E);    // STATUS: last write still word 3
        apb_read_err(24'h000010);               // no register at 0x10

        $display("=== SUMMARY: %0d PASS, %0d FAIL ===", pass_count, fail_count);
        if (fail_count == 0) begin
            $display("[TEST] PASSED");
        end else begin
            $display("[TEST] FAILED");
            $fatal(1);
        end
        $finish;
    end
endmodule
`default_nettype wire
