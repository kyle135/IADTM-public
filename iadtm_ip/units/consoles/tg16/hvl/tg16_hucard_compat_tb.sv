// Author: Kyle D. Gilsdorf
`timescale 1ns/1ps
`default_nettype none
module tg16_hucard_compat_tb #(
    parameter [8*256-1:0] CARTRIDGE_HEX = "../../../../iadtm_ip/units/consoles/tg16/sw/huc6280_hucard_compat.hex"
);
    logic clk;
    logic rst_n;
    wire [20:0] physical_address;
    wire read_n;
    wire write_n;
    integer cycles;
    logic passed;

    tg16_system #(
        .CARTRIDGE_ENA(1'b1),
        .CARTRIDGE_HEX(CARTRIDGE_HEX)
    ) dut (
        .i_hucard(1'b0), .i_clk(clk),
        .i_rst_n(rst_n),
        .i_ready(1'b1),
        .i_irq1_n(1'b1),
        .i_irq2_n(1'b1),
        .i_nmi_n(1'b1),
        .i_controller(8'hFF),
        // Bank $FF's first page is the VDC, read over the video bus: driving it with $EA
        // shows the bank $FF read went there (the cartridge is banks $00-$7F only).
        .i_video_rdat(8'hEA),
        .o_gpio(),
        .o_phy_adr(physical_address),
        .o_rd_n(read_n),
        .o_wr_n(write_n),
        .o_video_acc(),
        .o_video_vdc_sel(),
        .o_video_wr(),
        .o_video_adr(),
        .o_video_wdat(),
        .o_sync(),
        .o_high_speed(),
        .o_debug_wram0(),
        .o_debug_wram1()
    );

    always #5 clk = ~clk;

    initial begin
        clk = 1'b0;
        rst_n = 1'b0;
        passed = 1'b0;
        repeat (4) @(posedge clk);
        rst_n = 1'b1;

        for (cycles = 0; cycles < 12000; cycles = cycles + 1) begin
            @(posedge clk);
            if (dut.u_work_ram.mem[3] === 8'h3C) begin
                if (dut.u_work_ram.mem[0] !== 8'h3C)
                    $fatal(1, "bank $01 read failed: %02h", dut.u_work_ram.mem[0]);
                if (dut.u_work_ram.mem[1] !== 8'hFF)
                    $fatal(1, "bank $FE read %02h, not open bus FF (A7: the cartridge, which is banks $00-$7F only)",
                           dut.u_work_ram.mem[1]);
                if (dut.u_work_ram.mem[2] !== 8'hEA)
                    $fatal(1, "bank $FF read %02h, not the video bus's EA (99: the cartridge)",
                           dut.u_work_ram.mem[2]);
                passed = 1'b1;
                break;
            end
        end

        if (!passed)
            $fatal(1, "HuCard compatibility timeout: phys=%05h rd_n=%0b wr_n=%0b wram=%02h/%02h/%02h/%02h",
                   physical_address, read_n, write_n,
                   dut.u_work_ram.mem[0], dut.u_work_ram.mem[1],
                   dut.u_work_ram.mem[2], dut.u_work_ram.mem[3]);
        $display("[PASS] tg16_hucard_compat_tb bank 01=cart FE=open FF=vdc F8=wram");
        $finish;
    end
endmodule : tg16_hucard_compat_tb
`default_nettype wire
