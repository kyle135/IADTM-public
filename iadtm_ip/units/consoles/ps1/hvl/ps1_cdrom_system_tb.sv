//---------------------------------------------------------------------------------------
// File Name: ps1_cdrom_system_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: The CD-ROM drive in the whole console, at its real timing
//      ps1 with ps1_cd_disc_model on its image port runs sw/cpu/cdrom_dma.S, which reads
//      sectors through IRQ2 and DMA channel 3, checks them and starts an audio track. The
//      program's result is its store to 0x1F802100 (0: passed). Then 1000 samples from
//      the SPU must be the track's, in order with none missing or repeated, at the CD and
//      main volumes' (7FFFh and 2 x 3FFFh, so each sample comes out within 3 of itself).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_cdrom_system_tb #(
    parameter BIOS_FILE = "ps1_trace_bios.hex"
);
    logic        clk, rst_n;
    wire         req, hdr, iv, av;
    wire  [19:0] lba;
    wire  [ 7:0] id;
    wire  [15:0] al, ar;
    int          reqs;

    always #5 clk = ~clk;

    ps1 #(.BIOS_FILE ( BIOS_FILE )) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_vga_clk ( clk ),
        .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ), .o_vga_de ( ),
        .o_aud_l ( al ), .o_aud_r ( ar ), .o_aud_valid ( av ), .o_spu_late ( ),
        .o_mem_sel ( ), .o_mem_bios ( ), .o_mem_adr ( ), .o_mem_wdat ( ), .o_mem_byte_en ( ),
        .o_mem_we ( ), .o_mem_re ( ), .i_mem_rdat ( 32'd0 ), .i_mem_rdat_hi ( 32'd0 ), .i_mem_ack ( 1'b0 ),
        .o_sram_we ( ), .o_sram_re ( ), .o_sram_addr ( ), .o_sram_wdat ( ),
        .i_sram_rdat ( 16'd0 ), .i_sram_rdy ( 1'b1 ),
        .o_vram_we ( ), .o_vram_waddr ( ), .o_vram_wdat ( ), .o_vram_re ( ), .o_vram_raddr ( ), .o_vram_w4 ( ), .o_vram_pf ( ),
        .i_vram_rdat ( 16'd0 ), .i_vram_wait ( 1'b0 ), .o_scan_vaddr ( ), .i_scan_vdat ( 16'd0 ),
        .i_scan_vdat2 ( 16'd0 ), .o_scan_lreq_stb ( ), .o_scan_lreq_y ( ), .o_scan_lreq_x ( ),
        .o_scan_lreq_n ( ),
        .o_ctl1_cmd ( ), .i_ctl1_dat ( 1'b1 ), .o_ctl1_att_n ( ), .o_ctl1_clk ( ), .i_ctl1_ack_n ( 1'b1 ),
        .o_ctl2_cmd ( ), .i_ctl2_dat ( 1'b1 ), .o_ctl2_att_n ( ), .o_ctl2_clk ( ), .i_ctl2_ack_n ( 1'b1 ),
        .o_sio1_tx ( ), .i_sio1_rx ( 1'b1 ),
        .i_img_present ( rst_n ), .o_img_req ( req ), .o_img_hdr ( hdr ), .o_img_lba ( lba ),
        .i_img_valid ( iv ), .i_img_data ( id ));

    ps1_cd_disc_model u_disc (
        .i_clk ( clk ), .i_audio ( 1'b0 ), .i_region ( "AECS" ), .i_bad_magic ( 1'b0 ),
        .i_req ( req ), .i_hdr ( hdr ), .i_lba ( lba ), .o_valid ( iv ), .o_data ( id ), .o_reqs ( reqs ));

    logic        done;
    logic [31:0] result;
    always_ff @(posedge clk) begin
        if (!rst_n) done <= 1'b0;
        else if (dut.w_cpu_we && dut.w_cpu_ack && dut.w_cpu_adr == 32'h1F80_2100) begin
            done <= 1'b1; result <= dut.w_cpu_wdat;
        end
    end

    function automatic int away(input logic [15:0] got, input logic [15:0] want);
        int d;
        d = int'(signed'(got)) - int'(signed'(want));
        return (d < 0) ? -d : d;
    endfunction

    int bad;
    initial begin
        clk = 0; rst_n = 0; bad = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        wait (done);
        if (result != 0) $fatal(1, "FAIL: ps1_cdrom_system_tb: the program's check %0d", result);
        $display("cdrom_dma: the program's checks pass (%0d sectors asked for, %0t)", reqs, $time);
        do @(negedge clk); while (!(av && al != 16'd0));
        for (int i = 0; i < 1000; i++) begin
            automatic logic [15:0] want = u_disc.asample(380 + i / 588, i % 588);
            if (away(al, want) > 3 || away(ar, ~want) > 3) begin
                if (bad < 5) $display("sample %0d: %h %h, expected about %h %h", i, al, ar, want, ~want);
                bad++;
            end
            do @(negedge clk); while (!av);
        end
        if (bad != 0) $fatal(1, "FAIL: ps1_cdrom_system_tb: %0d of 1000 samples wrong", bad);
        $display("PASS: ps1_cdrom_system_tb: three sectors by DMA, 1000 audio samples");
        $finish;
    end
    initial begin
        #(10 * 64'd60_000_000);
        $fatal(1, "FAIL: ps1_cdrom_system_tb: timeout");
    end
endmodule : ps1_cdrom_system_tb
`default_nettype wire
