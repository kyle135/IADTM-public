//---------------------------------------------------------------------------------------
// File Name: ps1_cpu_trace_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Gate 1 instruction-trace bench for ps1_cpu alone.
//      Runs a program image on ps1_cpu against a bench memory model, a 2 MB main RAM
//      (mirrored to 8 MB) and a 512 KB BIOS, with a pseudo-random number of wait
//      states on every bus transfer, and the interrupt controller (ps1_irq, I_STAT and
//      I_MASK at 0x1F801070) in front of the CPU's interrupt input and the GTE
//      (ps1_cpu_coprocessor_2) on its COP2 port, as on the ps1 top level. A word store
//      to 0x1F802104 drives the controller's eleven source lines with bits 10:0 of the
//      data (ORed with the timers' lines and the GPU's VBLANK and IRQ). The root
//      counters (ps1_timers, 0x1F801100) count and synchronize to ps1_gpu's video
//      timing, unless a word store to the port at 0x1F802108 with bit 3 set takes
//      their inputs over: hblank (bit 0), vblank (bit 1) and the dot clock (bit 2),
//      from the second edge after the store's acknowledgement. ps1_gpu, ps1_spu and
//      ps1_cdrom answer their windows as on the top level, and so does ps1_io, with
//      nothing plugged into its ports.
//      ps1_cpu_trace_monitor writes the event trace that sw/tools/ps1_mips_ref.py
//      checks; ps1_trace_tb runs the same programs on the ps1 top level. FPA = 1 (make
//      cpu_trace_fpa) builds the core with its R3010 FPA, and TLB = 1 (make cpu_trace_tlb)
//      with the R3000's TLB; a PS1 has neither.
//
//      Plusargs: +BIOS_HEX=<file> (required), +RAM_HEX=<file>, +SEED=<n>,
//                +WAIT_MAX=<n> (0 = no wait states), and the monitor's +TRACE=<file>,
//                +MAX_CYCLES=<n>
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ps1_cpu_trace_tb #(parameter bit FPA = 1'b0, parameter bit TLB = 1'b0);
    localparam int RAM_WORDS  = (2 * 1024 * 1024) / 4;
    localparam int BIOS_WORDS = (512 * 1024) / 4;

    logic        clk;
    logic        rst_n;
    logic [31:0] bus_adr;
    logic [31:0] bus_wdat;
    logic [31:0] bus_rdat;
    logic [ 3:0] bus_byte_en;
    logic        bus_we;
    logic        bus_re;
    logic [31:0] bus_rdat_hi;
    logic        bus_pair;
    logic        pair_r;
    logic        bus_ack;
    logic        irq;
    logic [10:0] irq_src;
    logic        irq_sel;
    logic [31:0] irq_rdat;
    logic        irq_ack;
    logic        timer_sel;
    logic [31:0] timer_rdat;
    logic        timer_ack;
    logic [ 2:0] timer_irq;
    logic [ 3:0] gpu_lines;
    logic        gpu_sel;
    logic [31:0] gpu_rdat;
    logic        gpu_ack;
    logic        gpu_hblank;
    logic        gpu_vblank;
    logic        gpu_dot;
    logic        gpu_irq;
    logic        spu_irq;
    logic        spu_sel;
    logic [31:0] spu_rdat;
    logic        spu_ack;
    logic        cdrom_sel;
    logic [31:0] cdrom_rdat;
    logic        cdrom_ack;
    logic        io_sel;
    logic [31:0] io_rdat;
    logic        io_ack;
    logic        io_irq;
    logic [ 4:0] cop2_reg_adr;
    logic        cop2_cn;
    logic        cop2_wr;
    logic        cop2_rd;
    logic [31:0] cop2_wdat;
    logic [31:0] cop2_rdat;
    logic [24:0] cop2_cmd;
    logic        cop2_cmd_valid;
    logic        cop2_busy;

    logic [31:0] ram  [0:RAM_WORDS-1];
    logic [31:0] bios [0:BIOS_WORDS-1];

    string       bios_hex;
    string       ram_hex;
    int          wait_max;
    int          seed;
    int          wait_cycles;
    int          request_cycles;
    int          request_wait;
    logic        request_active;

    ps1_cpu #(.FPU_ENABLE(FPA), .TLB_ENABLE(TLB)) uut (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .o_bus_adr        ( bus_adr        ),
        .o_bus_wdat       ( bus_wdat       ),
        .i_bus_rdat       ( bus_rdat       ),
        .o_bus_byte_en    ( bus_byte_en    ),
        .o_bus_we         ( bus_we         ),
        .o_bus_re         ( bus_re         ),
        .i_bus_rdat_hi    ( bus_rdat_hi    ),
        .i_bus_pair       ( bus_pair       ),
        .i_bus_ack        ( bus_ack        ),
        .i_snoop_we(1'b0),
        .i_snoop_adr(21'd0),
        .i_irq            ( irq            ),
        .o_cop2_reg_adr   ( cop2_reg_adr   ),
        .o_cop2_cn        ( cop2_cn        ),
        .o_cop2_wr        ( cop2_wr        ),
        .o_cop2_rd        ( cop2_rd        ),
        .o_cop2_wdat      ( cop2_wdat      ),
        .i_cop2_rdat      ( cop2_rdat      ),
        .o_cop2_cmd       ( cop2_cmd       ),
        .o_cop2_cmd_valid ( cop2_cmd_valid ),
        .i_cop2_busy      ( cop2_busy      )
    );

    ps1_cpu_coprocessor_2 u_gte (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_reg_adr        ( cop2_reg_adr   ),
        .i_cn             ( cop2_cn        ),
        .i_wr             ( cop2_wr        ),
        .i_rd             ( cop2_rd        ),
        .i_wdat           ( cop2_wdat      ),
        .o_rdat           ( cop2_rdat      ),
        .i_cmd            ( cop2_cmd       ),
        .i_cmd_valid      ( cop2_cmd_valid ),
        .o_busy           ( cop2_busy      )
    );

    ps1_irq u_irq (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_sel            ( irq_sel        ),
        .i_adr            ( bus_adr[2]     ),
        .i_wdat           ( bus_wdat       ),
        .i_byte_en        ( bus_byte_en    ),
        .i_we             ( bus_we         ),
        .i_re             ( bus_re         ),
        .o_rdat           ( irq_rdat       ),
        .o_ack            ( irq_ack        ),
        .i_irq_src        ( irq_src | {1'b0, spu_irq, 1'b0, io_irq, timer_irq, 2'd0, gpu_irq, gpu_vblank} ),
        .o_irq            ( irq            )
    );

    ps1_timers u_timers (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_sel            ( timer_sel      ),
        .i_adr            ( bus_adr[5:2]   ),
        .i_wdat           ( bus_wdat       ),
        .i_byte_en        ( bus_byte_en    ),
        .i_we             ( bus_we         ),
        .i_re             ( bus_re         ),
        .o_rdat           ( timer_rdat     ),
        .o_ack            ( timer_ack      ),
        .i_dot            ( gpu_lines[3] ? gpu_lines[2] : gpu_dot    ),
        .i_hblank         ( gpu_lines[3] ? gpu_lines[0] : gpu_hblank ),
        .i_vblank         ( gpu_lines[3] ? gpu_lines[1] : gpu_vblank ),
        .o_irq            ( timer_irq      )
    );

    ps1_gpu u_gpu (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_vclk           ( clk            ),
        .i_sel            ( gpu_sel        ),
        .i_gp1            ( bus_adr[2]     ),
        .i_wdat           ( bus_wdat       ),
        .i_we             ( bus_we         ),
        .i_re             ( bus_re         ),
        .o_rdat           ( gpu_rdat       ),
        .o_ack            ( gpu_ack        ),
        .i_dma_wr         ( 1'b0           ),
        .i_dma_wdat       ( 32'd0          ),
        .o_dma_wrdy       (                ),
        .i_dma_rd         ( 1'b0           ),
        .o_dma_rdat       (                ),
        .o_dma_rrdy       (                ),
        .o_dma_req        (                ),
        .o_vga_hsync      (                ),
        .o_vga_vsync      (                ),
        .o_vga_r          (                ),
        .o_vga_g          (                ),
        .o_vga_b          (                ),
        .o_vga_de         (                ),
        .o_hblank         ( gpu_hblank     ),
        .o_vblank         ( gpu_vblank     ),
        .o_dot            ( gpu_dot        ),
        .o_vram_we        (                ),
        .o_vram_waddr     (                ),
        .o_vram_wdat      (                ),
        .o_vram_re        (                ),
        .o_vram_raddr     (                ),
        .o_vram_w4        (                ),
        .o_vram_pf        (                ),
        .i_vram_rdat      ( 16'd0          ),
        .i_vram_wait      ( 1'b0           ),
        .o_scan_vaddr     (                ),
        .i_scan_vdat      ( 16'd0          ),
        .i_scan_vdat2     ( 16'd0          ),
        .o_scan_lreq_stb  (                ),
        .o_scan_lreq_y    (                ),
        .o_scan_lreq_x    (                ),
        .o_scan_lreq_n    (                ),
        .o_irq            ( gpu_irq        )
    );

    ps1_spu u_spu (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_sel            ( spu_sel        ),
        .i_adr            ( bus_adr[9:2]   ),
        .i_wdat           ( bus_wdat       ),
        .i_byte_en        ( bus_byte_en    ),
        .i_we             ( bus_we         ),
        .i_re             ( bus_re         ),
        .o_rdat           ( spu_rdat       ),
        .o_ack            ( spu_ack        ),
        .i_dma_wr         ( 1'b0           ),
        .i_dma_wdat       ( 16'd0          ),
        .i_dma_rd         ( 1'b0           ),
        .o_dma_rdat       (                ),
        .o_dma_ack        (                ),
        .o_dma_req        (                ),
        .o_dma_rreq       (                ),
        .i_cdda_l         ( 16'd0          ),
        .i_cdda_r         ( 16'd0          ),
        .i_cdda_valid     ( 1'b0           ),
        .o_aud_l          (                ),
        .o_aud_r          (                ),
        .o_aud_valid      (                ),
        .o_late           (                ),
        .o_ff_move        (                ),
        .o_ram_we         (                ),
        .o_ram_re         (                ),
        .o_ram_addr       (                ),
        .o_ram_wdat       (                ),
        .i_ram_rdat       ( 16'd0          ),
        .i_ram_rdy        ( 1'b1           ),
        .o_irq            ( spu_irq        )
    );

    ps1_cdrom u_cdrom (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_sel            ( cdrom_sel      ),
        .i_wdat           ( bus_wdat       ),
        .i_byte_en        ( bus_byte_en    ),
        .i_we             ( bus_we         ),
        .i_re             ( bus_re         ),
        .o_rdat           ( cdrom_rdat     ),
        .o_ack            ( cdrom_ack      ),
        .i_dma_rd         ( 1'b0           ),
        .o_dma_rdat       (                ),
        .o_dma_req        (                ),
        .o_cdda_l         (                ),
        .o_cdda_r         (                ),
        .o_cdda_valid     (                ),
        .i_img_present    ( 1'b0           ),
        .o_img_req        (                ),
        .o_img_hdr        (                ),
        .o_img_lba        (                ),
        .i_img_valid      ( 1'b0           ),
        .i_img_data       ( 8'd0           ),
        .o_irq            (                )
    );

    ps1_io u_io (
        .i_clk            ( clk            ),
        .i_rst_n          ( rst_n          ),
        .i_sel            ( io_sel         ),
        .i_adr            ( bus_adr[4:2]   ),
        .i_wdat           ( bus_wdat       ),
        .i_byte_en        ( bus_byte_en    ),
        .i_we             ( bus_we         ),
        .i_re             ( bus_re         ),
        .o_rdat           ( io_rdat        ),
        .o_ack            ( io_ack         ),
        .o_ctl1_cmd       (                ),
        .i_ctl1_dat       ( 1'b1           ),
        .o_ctl1_att_n     (                ),
        .o_ctl1_clk       (                ),
        .i_ctl1_ack_n     ( 1'b1           ),
        .o_ctl2_cmd       (                ),
        .i_ctl2_dat       ( 1'b1           ),
        .o_ctl2_att_n     (                ),
        .o_ctl2_clk       (                ),
        .i_ctl2_ack_n     ( 1'b1           ),
        .o_sio1_tx        (                ),
        .i_sio1_rx        ( 1'b1           ),
        .o_irq_pad        ( io_irq         ),
        .o_irq_sio1       (                )
    );

    ps1_cpu_trace_monitor u_monitor (
        .i_clk             ( clk                                              ),
        .i_rst_n           ( rst_n                                            ),
        .i_retire          ( uut.u_cpu.trace_retire     ),
        .i_pc              ( uut.u_cpu.trace_pc         ),
        .i_instr           ( uut.u_cpu.trace_instr      ),
        .i_wb_index        ( uut.u_cpu.trace_rf_index   ),
        .i_wb_value        ( uut.u_cpu.trace_rf_value   ),
        .i_exception_start ( uut.u_cpu.trace_exception  ),
        .i_cause_exccode   ( uut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_cause_exccode ),
        .i_cause_bd        ( uut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_cause_bd      ),
        .i_epc             ( uut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_epc           ),
        .i_badvaddr        ( uut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_badvaddr      ),
        .i_random          ( uut.u_cpu.g_cp0_r3k.u_coprocessor_0.r_random        ),
        .i_bus_adr         ( bus_adr                                          ),
        .i_bus_wdat        ( bus_wdat                                         ),
        .i_bus_byte_en     ( bus_byte_en                                      ),
        .i_bus_we          ( bus_we                                           ),
        .i_bus_re          ( bus_re                                           ),
        .i_bus_ack         ( bus_ack                                          ),
        .i_aud_valid       ( u_spu.o_aud_valid                                ),
        .i_aud_l           ( u_spu.o_aud_l                                    ),
        .i_aud_r           ( u_spu.o_aud_r                                    ),
        .i_dma_ev          ( 1'b0                                             ),
        .i_dma_ch          ( 3'd0                                             ),
        .i_dma_data        ( 32'd0                                            ),
        .i_dma_done        ( 1'b0                                             ),
        .i_dma_seg         ( 1'b0                                             ),
        .i_spu_ff          ( u_spu.o_ff_move                                  ),
        .i_wait_cycles     ( wait_cycles                                      )
    );

    function automatic logic is_ram(input logic [31:0] adr);
        return adr < 32'h0080_0000;
    endfunction

    function automatic logic is_bios(input logic [31:0] adr);
        return (adr >= 32'h1FC0_0000) && (adr < 32'h1FC8_0000);
    endfunction

    //-----------------------------------------------------------------------------------
    // Memory slave: the adapter holds a request for at least two cycles and samples the
    // acknowledgement from its second cycle on, so ack after 1 + request_wait cycles.
    //-----------------------------------------------------------------------------------
    always_comb begin
        irq_sel   = (bus_adr >= 32'h1F80_1070) && (bus_adr <= 32'h1F80_1077);
        timer_sel = (bus_adr >= 32'h1F80_1100) && (bus_adr <= 32'h1F80_112F);
        spu_sel   = (bus_adr >= 32'h1F80_1C00) && (bus_adr <= 32'h1F80_1FFF);
        cdrom_sel = (bus_adr >= 32'h1F80_1800) && (bus_adr <= 32'h1F80_1803);
        io_sel    = (bus_adr >= 32'h1F80_1040) && (bus_adr <= 32'h1F80_105F);
        gpu_sel   = (bus_adr == 32'h1F80_1810) || (bus_adr == 32'h1F80_1814);
        if (irq_sel) begin
            bus_rdat = irq_rdat;
        end else if (timer_sel) begin
            bus_rdat = timer_rdat;
        end else if (spu_sel) begin
            bus_rdat = spu_rdat;
        end else if (cdrom_sel) begin
            bus_rdat = cdrom_rdat;
        end else if (io_sel) begin
            bus_rdat = io_rdat;
        end else if (gpu_sel) begin
            bus_rdat = gpu_rdat;
        end else if (is_bios(bus_adr)) begin
            bus_rdat = bios[bus_adr[18:2]];
        end else if (is_ram(bus_adr)) begin
            bus_rdat = ram[bus_adr[20:2]];
        end else begin
            bus_rdat = 32'hDEAD_BEEF;
        end
        // The doubleword's upper word comes with about half of the memory reads, drawn for
        // each access; without it the word is wrong on purpose
        bus_pair    = pair_r && (is_bios(bus_adr) || is_ram(bus_adr));
        bus_rdat_hi = !bus_pair ? 32'hBAD0_BAD0 :
                      is_bios(bus_adr) ? bios[{bus_adr[18:3], 1'b1}] : ram[{bus_adr[20:3], 1'b1}];
        bus_ack = irq_sel   ? irq_ack
                : timer_sel ? timer_ack
                : spu_sel   ? spu_ack
                : cdrom_sel ? cdrom_ack
                : io_sel    ? io_ack
                : gpu_sel   ? gpu_ack
                            : (bus_we || bus_re) && request_active && (request_cycles >= 1 + request_wait);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            request_active <= 1'b0;
            request_cycles <= 0;
            request_wait   <= 0;
            pair_r         <= 1'b0;
            wait_cycles    <= 0;
        end else if (!(bus_we || bus_re) || bus_ack) begin
            request_active <= 1'b0;
            request_cycles <= 0;
        end else begin
            if (!request_active) begin
                request_active <= 1'b1;
                pair_r         <= 1'($urandom_range(1));
                request_wait   <= (wait_max == 0) ? 0 : int'($urandom_range(wait_max, 0));
            end
            request_cycles <= request_cycles + 1;
            if (request_cycles >= 1) begin
                wait_cycles <= wait_cycles + 1;
            end
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            irq_src <= 11'd0;
        end else if (bus_we && bus_ack && {bus_adr[31:2], 2'b00} == 32'h1F80_2104) begin
            irq_src <= bus_wdat[10:0];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpu_lines <= 4'd0;
        end else if (bus_we && bus_ack && {bus_adr[31:2], 2'b00} == 32'h1F80_2108) begin
            gpu_lines <= bus_wdat[3:0];
        end
    end

    always @(posedge clk) begin
        if (rst_n && bus_we && bus_ack && is_ram(bus_adr)) begin
            for (int lane = 0; lane < 4; lane++) begin
                if (bus_byte_en[lane]) begin
                    ram[bus_adr[20:2]][8*lane +: 8] <= bus_wdat[8*lane +: 8];
                end
            end
        end
    end

    always #5 clk = ~clk;

    initial begin
        clk   = 1'b0;
        rst_n = 1'b0;

        if (!$value$plusargs("BIOS_HEX=%s", bios_hex)) begin
            $fatal(1, "+BIOS_HEX=<file> is required");
        end
        if (!$value$plusargs("WAIT_MAX=%d", wait_max)) wait_max = 3;
        if (!$value$plusargs("SEED=%d", seed))         seed = 1;
        void'($urandom(seed));

        for (int i = 0; i < RAM_WORDS; i++)  ram[i]  = 32'd0;
        for (int i = 0; i < BIOS_WORDS; i++) bios[i] = 32'd0;
        $readmemh(bios_hex, bios);
        if ($value$plusargs("RAM_HEX=%s", ram_hex)) begin
            $readmemh(ram_hex, ram);
        end

        #20;
        rst_n = 1'b1;
    end
endmodule
`default_nettype wire
