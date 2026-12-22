//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        ip4_scsi_tb.sv
//  Module:      ip4_scsi_tb
//  Description:
//      Replays tools/scsi_vectors.py's vectors, made by the reference model, on ip4_scsi
//      with ip4_mem for its DMA and a block device that answers after random delays.
//      Each local bus access waits until the WD33C93 has no work of its own (the model
//      does each command at once); then every read's value and the interrupt line after
//      every access must match. At the end, the RAM pages the vectors list and every
//      disk image must match the model's. +VECTORS=<file>; the run directory holds the
//      disk images and ip4_scsi_params.svh.
//
//  Date:        2026-12-22
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none
module ip4_scsi_tb;
    `include "ip4_scsi_params.svh"
    localparam int RAM  = 8 << 20;
    localparam int DMAX = 256 * 512;                // bytes kept per target

    logic        clk = 1'b0, rst_n = 1'b0;
    always #5 clk = ~clk;

    // Local bus
    logic        wr = 1'b0, rd = 1'b0, scsi_rst = 1'b0;
    logic [21:2] adr = '0;
    logic [3:0]  be = '0;
    logic [31:0] wdat = '0, rdat;
    logic        irq, busy, disk_busy;
    // DMA to ip4_mem
    logic        dma_req, dma_we, dma_ack;
    logic [27:0] dma_adr;
    logic [7:0]  dma_wdat, dma_rdat;
    // Memory
    logic        mem_req, mem_we, mem_ack = 1'b0;
    logic [22:2] mem_adr;
    logic [3:0]  mem_be, mem_wbad, mem_rbad = '0;
    logic [31:0] mem_wdat, mem_rdat = '0;
    logic [31:0] HRDATA;
    logic        HREADYOUT, HRESP, par_err;
    logic [7:0]  par_bits;
    logic [31:0] par_adr;
    // Block port
    logic        blk_req, blk_we, blk_ack = 1'b0, blk_rvalid = 1'b0, blk_rready, blk_wvalid, blk_wready = 1'b0;
    logic [2:0]  blk_id;
    logic [31:0] blk_lba;
    logic [7:0]  blk_rdata = '0, blk_wdata;

    logic [255:0] blocks_v;
    always_comb for (int t = 0; t < 8; t++) blocks_v[32*t +: 32] = TB_BLOCKS[t];

    ip4_scsi dut (
        .i_clk(clk), .i_rst_n(rst_n), .i_scsi_rst(scsi_rst),
        .i_wr(wr), .i_rd(rd), .i_adr(adr), .i_be(be), .i_wdat(wdat), .o_rdat(rdat),
        .o_irq(irq), .o_busy(busy), .o_disk_busy(disk_busy),
        .o_dma_req(dma_req), .o_dma_we(dma_we), .o_dma_adr(dma_adr), .o_dma_wdat(dma_wdat),
        .i_dma_ack(dma_ack), .i_dma_rdat(dma_rdat),
        .i_present(TB_PRESENT), .i_cdrom(TB_CDROM), .i_blocks(blocks_v),
        .o_blk_req(blk_req), .o_blk_we(blk_we), .o_blk_id(blk_id), .o_blk_lba(blk_lba),
        .i_blk_ack(blk_ack), .i_blk_rvalid(blk_rvalid), .i_blk_rdata(blk_rdata),
        .o_blk_rready(blk_rready), .o_blk_wvalid(blk_wvalid), .o_blk_wdata(blk_wdata),
        .i_blk_wready(blk_wready));

    ip4_mem #(.RAM_BYTES(RAM)) u_mem (
        .i_clk(clk), .i_rst_n(rst_n),
        .i_HSEL(1'b0), .i_HADDR(32'd0), .i_HTRANS(2'b00), .i_HWRITE(1'b0), .i_HSIZE(3'd0),
        .i_HWDATA(32'd0), .i_HWSTRB(4'd0), .i_HREADY(1'b1),
        .o_HRDATA(HRDATA), .o_HREADYOUT(HREADYOUT), .o_HRESP(HRESP),
        .i_cfg_bad(1'b0), .i_cfg_rpar(1'b0),
        .o_par_err(par_err), .o_par_bits(par_bits), .o_par_adr(par_adr),
        .i_dma_req(dma_req), .i_dma_we(dma_we), .i_dma_adr(dma_adr), .i_dma_wdat(dma_wdat),
        .o_dma_ack(dma_ack), .o_dma_rdat(dma_rdat),
        .o_mem_req(mem_req), .o_mem_we(mem_we), .o_mem_adr(mem_adr), .o_mem_be(mem_be),
        .o_mem_wdat(mem_wdat), .o_mem_wbad(mem_wbad),
        .i_mem_ack(mem_ack), .i_mem_rdat(mem_rdat), .i_mem_rbad(mem_rbad));

    int errors = 0, line = 0;
    task automatic fail(input string what);
        errors++;
        if (errors <= 10) $display("FAIL @%0t, vector line %0d: %s", $time, line, what);
    endtask

    //-----------------------------------------------------------------------------------
    // Memory, answering after 1-4 clocks
    //-----------------------------------------------------------------------------------
    logic [31:0] mem_d [int];
    int          mwait = 0;
    always @(posedge clk) begin
        if (mem_ack) begin
            mem_ack <= 1'b0;
        end else if (mem_req) begin
            if (mwait == 0) begin
                automatic int w = int'(mem_adr);
                automatic logic [31:0] d = mem_d.exists(w) ? mem_d[w] : 32'd0;
                if (mem_we) begin
                    for (int n = 0; n < 4; n++) if (mem_be[n]) d[8*n +: 8] = mem_wdat[8*n +: 8];
                    mem_d[w] = d;
                end
                mem_rdat <= d;
                mem_ack  <= 1'b1;
                mwait     = $urandom_range(0, 3);
            end else begin
                mwait--;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Block device: ack after 1-6 clocks, then 512 bytes with random gaps
    //-----------------------------------------------------------------------------------
    logic [7:0] disk [0:8*DMAX-1];
    int         bwait = 0, bpos = -1, bbase = 0;
    logic       bwe = 1'b0;
    always @(posedge clk) begin
        blk_ack <= 1'b0;
        if (bpos < 0) begin
            if (blk_req && !blk_ack) begin
                if (bwait == 0) bwait = $urandom_range(1, 6);
                else if (--bwait == 0) begin
                    blk_ack <= 1'b1;
                    bwe   = blk_we;
                    bbase = int'(blk_id) * DMAX + int'(blk_lba) * 512;
                    if (int'(blk_lba) >= DMAX / 512) fail($sformatf("block %0d past the bench's disk", blk_lba));
                    bpos  = 0;
                end
            end
        end else if (!bwe) begin
            if (blk_rvalid && blk_rready) bpos++;
            if (bpos == 512) begin
                bpos = -1;
                blk_rvalid <= 1'b0;
            end else begin
                blk_rvalid <= $urandom_range(0, 3) != 0;
                blk_rdata  <= disk[bbase + bpos];
            end
        end else begin
            if (blk_wvalid && blk_wready) begin
                disk[bbase + bpos] = blk_wdata;
                bpos++;
            end
            if (bpos == 512) begin
                bpos = -1;
                blk_wready <= 1'b0;
            end else begin
                blk_wready <= $urandom_range(0, 3) != 0;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Local bus accesses, as the model saw them
    //-----------------------------------------------------------------------------------
    task automatic settle();
        int n = 0;
        @(posedge clk); #1;
        while (busy) begin
            @(posedge clk); #1;
            if (++n > 2_000_000) begin fail("the WD33C93 stays busy"); break; end
        end
    endtask

    task automatic access(input logic write, input int pa, input int size, input int v,
                          output logic [31:0] got);
        int off = pa & 3;
        adr  = 20'((pa - 32'h1F80_0000) >> 2);
        be   = 4'((size == 4) ? 4'b1111 : (size == 2) ? (4'b0011 << off) : (4'b0001 << off));
        wdat = v << (8 * (4 - size - off));
        wr = write; rd = !write;
        #1;
        got = (rdat >> (8 * (4 - size - off))) &
              ((size == 4) ? 32'hFFFF_FFFF : (32'd1 << (8 * size)) - 1);
        @(posedge clk); #1;
        wr = 1'b0; rd = 1'b0;
        settle();
    endtask

    //-----------------------------------------------------------------------------------
    // The run
    //-----------------------------------------------------------------------------------
    initial begin
        string path, k;
        int fd, a, b, c, d, reads = 0, writes = 0, words = 0, nres = 0;
        logic [31:0] got;
        logic [7:0]  fin [0:DMAX-1];
        if (!$value$plusargs("VECTORS=%s", path)) $fatal(1, "+VECTORS=<file> missing");
        for (int t = 0; t < 8; t++)
            if (TB_PRESENT[t]) $readmemh($sformatf("disk_%0d.hex", t), disk, t * DMAX, t * DMAX + TB_BLOCKS[t] * 512 - 1);
        fd = $fopen(path, "r");
        if (fd == 0) $fatal(1, "cannot open %s", path);
        repeat (3) @(posedge clk);
        #1 rst_n = 1'b1;
        settle();
        if (irq !== 1'b1) fail("no reset interrupt at power-on");
        while ($fscanf(fd, "%s", k) == 1) begin
            line++;
            case (k)
                "P": begin void'($fscanf(fd, "%h %h", a, b)); mem_d[a >> 2] = b; end
                "W": begin
                    void'($fscanf(fd, "%h %h %h %h", a, b, c, d));
                    access(1'b1, a, b, c, got);
                    writes++;
                    if (irq !== d[0]) fail($sformatf("after W %08x: irq %0d, model %0d", a, irq, d));
                end
                "R": begin
                    void'($fscanf(fd, "%h %h %h %h", a, b, c, d));
                    access(1'b0, a, b, 0, got);
                    reads++;
                    if (got !== c) fail($sformatf("R %08x size %0d: %0x, model %0x", a, b, got, c));
                    if (irq !== d[0]) fail($sformatf("after R %08x: irq %0d, model %0d", a, irq, d));
                end
                "X": begin
                    void'($fscanf(fd, "%h", a));
                    scsi_rst = 1'b1; repeat (8) @(posedge clk); #1 scsi_rst = 1'b0;
                    settle();
                    nres++;
                    if (irq !== a[0]) fail("after master reset: irq");
                end
                "M": begin
                    void'($fscanf(fd, "%h %h", a, b));
                    words++;
                    if ((mem_d.exists(a >> 2) ? mem_d[a >> 2] : 32'd0) !== b)
                        fail($sformatf("RAM %07x: %08x, model %08x", a,
                                       mem_d.exists(a >> 2) ? mem_d[a >> 2] : 32'd0, b));
                end
                default: $fatal(1, "bad vector line '%s'", k);
            endcase
        end
        $fclose(fd);
        while (disk_busy) @(posedge clk);
        for (int t = 0; t < 8; t++)
            if (TB_PRESENT[t]) begin
                int bad = 0;
                $readmemh($sformatf("disk_%0d_final.hex", t), fin, 0, TB_BLOCKS[t] * 512 - 1);
                for (int i = 0; i < TB_BLOCKS[t] * 512; i++)
                    if (disk[t * DMAX + i] !== fin[i]) begin
                        if (bad == 0) fail($sformatf("disk %0d byte %0d (block %0d): %02x, model %02x",
                                                     t, i, i / 512, disk[t * DMAX + i], fin[i]));
                        bad++;
                    end
                if (bad != 0) $display("disk %0d: %0d bytes differ", t, bad);
            end
        if (errors == 0)
            $display("[ip4_scsi_tb] RESULT: PASS %0d reads, %0d writes, %0d master resets, %0d RAM words and the disks checked against ip4sim.py",
                     reads, writes, nres, words);
        else
            $display("[ip4_scsi_tb] RESULT: FAIL %0d error(s)", errors);
        $finish;
    end
endmodule
`default_nettype wire
