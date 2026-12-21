//---------------------------------------------------------------------------------------
// File Name: ps1_mdec_system_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: The MDEC in the whole console (FEAT-085, step 3)
//      ps1 runs sw/cpu/mdec_dma.S with its data from sw/tools/ps1_mdec_ref.py system:
//      tables by CPU, two decodes through DMA0 and DMA1, the output checked in RAM against
//      the model, and the picture through DMA2 to VRAM and back. The program's result is
//      its store to 0x1F802100 (0: passed; see the program for the failure ids).
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ps1_mdec_system_tb #(
    parameter BIOS_FILE = "ps1_trace_bios.hex"
);
    logic        clk, rst_n;

    always #5 clk = ~clk;

    ps1 #(.BIOS_FILE ( BIOS_FILE )) dut (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .i_vga_clk ( clk ),
        .o_vga_hsync ( ), .o_vga_vsync ( ), .o_vga_r ( ), .o_vga_g ( ), .o_vga_b ( ), .o_vga_de ( ),
        .o_aud_l ( ), .o_aud_r ( ), .o_aud_valid ( ), .o_spu_late ( ),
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
        .i_img_present ( 1'b0 ), .o_img_req ( ), .o_img_hdr ( ), .o_img_lba ( ),
        .i_img_valid ( 1'b0 ), .i_img_data ( 8'd0 ));

    logic        done;
    logic [31:0] result;
    always_ff @(posedge clk) begin
        if (!rst_n) done <= 1'b0;
        else if (dut.w_cpu_we && dut.w_cpu_ack && dut.w_cpu_adr == 32'h1F80_2100) begin
            done <= 1'b1; result <= dut.w_cpu_wdat;
        end
    end

    // How long the two decodes keep the MDEC busy, and how many words each DMA moves
    longint busy_clocks;
    int     in_words, out_words;
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            busy_clocks <= 0; in_words <= 0; out_words <= 0;
        end else begin
            if (dut.u_ps1_mdec.w_busy) busy_clocks <= busy_clocks + 1;
            if (dut.w_mdec_in_wr)      in_words    <= in_words + 1;
            if (dut.w_mdec_out_rd)     out_words   <= out_words + 1;
        end
    end

    initial begin
        clk = 0; rst_n = 0;
        repeat (4) @(negedge clk);
        rst_n = 1;
        wait (done);
        if (result != 0) $fatal(1, "FAIL: ps1_mdec_system_tb: the program's check %0h", result);
        $display("PASS: ps1_mdec_system_tb: two decodes of four macroblocks by DMA0/DMA1 match the model, and the picture through VRAM (%0d words in by DMA0, %0d out by DMA1, MDEC busy %0d clocks, %0t)",
                 in_words, out_words, busy_clocks, $time);
        $finish;
    end
    initial begin
        #(10 * 64'd20_000_000);
        $fatal(1, "FAIL: ps1_mdec_system_tb: timeout");
    end
endmodule : ps1_mdec_system_tb
`default_nettype wire
