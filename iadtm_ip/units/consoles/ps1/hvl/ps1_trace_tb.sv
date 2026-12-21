//---------------------------------------------------------------------------------------
// File Name: ps1_trace_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Gate 2 instruction-trace bench for the ps1 top level.
//      Runs the Gate 1 programs through ps1.sv's address decode, ps1_ram and ps1_bios
//      instead of a bench memory model. The program reaches ps1_bios through the
//      top-level BIOS_FILE parameter, as a board image would (run the simulator in a
//      directory holding the image under that name); main RAM is preloaded into
//      ps1_ram. ps1_cpu_trace_monitor writes the trace that sw/tools/ps1_mips_ref.py
//      checks. The control port at 0x1F802100 and the interrupt port at 0x1F802104 are
//      answered by ps1.sv's open-bus responder; a word store to the interrupt port drives
//      the interrupt controller's eleven source lines (forced over the peripherals'
//      lines, ORed with the timers' and the GPU's VBLANK and IRQ) with bits 10:0 of the
//      data. A word store to 0x1F802108 with bit 3 set takes the timers' GPU timing
//      inputs over (bit 0 hblank, bit 1 vblank, bit 2 dot clock); with bit 3 clear the
//      GPU drives them, as in ps1_cpu_trace_tb. The monitor runs on the top level's
//      synchronized reset, so its cycle count matches the timers' and the GPU's.
//
//      Built with +define+PS1_DDR (make ddr_trace), ps1 has EXT_MEM = 1 and its main
//      RAM, BIOS and sound RAM are ps1_ddr in front of ps1_axi_mem_model, an AXI memory
//      with random latency (+SEED) preloaded with the BIOS image (at 0120_0000h) and the
//      RAM image (at 0100_0000h); the PS1 stays in reset until ps1_ddr has cleared its
//      cache tags, and an AXI error or an SPU frame overrun stops the run.
//
//      Built with +define+PS1_CYCLES as well (make cpu_cycles_build), ps1_cpu_cycles counts
//      the clocks in place of the trace, and VRAM is ps1_vram_ddr (CACHE_ROWS =
//      PS1_CYC_VROWS, 256) on a second AXI memory preloaded from +VRAM_HEX, with the
//      scan-out on a 25.175 MHz clock in proportion to the PS1's, as on the ZedBoard.
//
//      +define+PS1_CACHE_KB=n gives ps1_cpu caches of n KB each, as a board may (make
//      ddr_trace_big, and cpu_cycles_build with CYC_CACHE_KB).
//
//      Plusargs: +RAM_HEX=<file>, and the monitor's +TRACE=<file>, +MAX_CYCLES=<n>
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ps1_trace_tb #(
    parameter BIOS_FILE = "ps1_trace_bios.hex"
);
    localparam int RAM_WORDS = (2 * 1024 * 1024) / 4;

    logic        clk;
    logic        rst_n;
    wire         vga_hsync;
    wire         vga_vsync;
    wire  [ 7:0] vga_r;
    wire  [ 7:0] vga_g;
    wire  [ 7:0] vga_b;
    wire  [15:0] aud_l;
    wire  [15:0] aud_r;
    wire         aud_valid;
    wire         ctl1_cmd;
    wire         ctl1_att_n;
    wire         ctl1_clk;
    wire         ctl2_cmd;
    wire         ctl2_att_n;
    wire         ctl2_clk;
    wire         sio1_tx;

    logic [10:0] irq_src;
    logic [ 3:0] gpu_lines;
    logic [31:0] ram_image [0:RAM_WORDS-1];
    string       ram_hex;

`ifdef PS1_DDR
    // Main RAM, BIOS and sound RAM in an AXI memory with random latency (ps1_ddr)
    localparam logic [31:0] DDR_BASE = 32'h0100_0000;
    wire         ps1_rst_n;
    wire         ddr_busy, ddr_err, spu_late;
    wire         mem_sel, mem_bios, mem_we, mem_re, mem_ack;
    wire  [20:0] mem_adr;
    wire  [31:0] mem_wdat, mem_rdat, mem_rdat_hi;
    wire  [ 3:0] mem_byte_en;
    wire         sram_we, sram_re, sram_rdy;
    wire  [17:0] sram_addr;
    wire  [15:0] sram_wdat, sram_rdat;
    wire  [31:0] araddr, awaddr;
    wire  [ 5:0] arid, rid, awid, wid, bid;
    wire  [ 3:0] arlen, awlen;
    wire  [ 1:0] arsize, arburst, rresp, awsize, awburst, bresp;
    wire         arvalid, arready, rlast, rvalid, rready;
    wire         awvalid, awready, wlast, wvalid, wready, bvalid, bready;
    wire  [63:0] rdata, wdata;
    wire  [ 7:0] wstrb;
    logic        ddr_ready;
    logic [31:0] bios_image [0:131071];

    always_ff @(posedge clk) ddr_ready <= rst_n && (ddr_ready || !(ddr_busy `ifdef PS1_CYCLES || vr_busy `endif ));
    assign ps1_rst_n = rst_n && ddr_ready;

    ps1_ddr u_ddr (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_busy ( ddr_busy ), .o_err ( ddr_err ),
        .i_mem_sel ( mem_sel ), .i_mem_bios ( mem_bios ), .i_mem_adr ( mem_adr ),
        .i_mem_wdat ( mem_wdat ), .i_mem_byte_en ( mem_byte_en ), .i_mem_we ( mem_we ),
        .i_mem_re ( mem_re ), .o_mem_rdat ( mem_rdat ), .o_mem_rdat_hi ( mem_rdat_hi ), .o_mem_ack ( mem_ack ),
        .i_sram_we ( sram_we ), .i_sram_re ( sram_re ), .i_sram_addr ( sram_addr ),
        .i_sram_wdat ( sram_wdat ), .o_sram_rdat ( sram_rdat ), .o_sram_rdy ( sram_rdy ),
        .o_araddr ( araddr ), .o_arid ( arid ), .o_arlen ( arlen ), .o_arsize ( arsize ),
        .o_arburst ( arburst ), .o_arvalid ( arvalid ), .i_arready ( arready ),
        .i_rdata ( rdata ), .i_rid ( rid ), .i_rresp ( rresp ), .i_rlast ( rlast ),
        .i_rvalid ( rvalid ), .o_rready ( rready ),
        .o_awaddr ( awaddr ), .o_awid ( awid ), .o_awlen ( awlen ), .o_awsize ( awsize ),
        .o_awburst ( awburst ), .o_awvalid ( awvalid ), .i_awready ( awready ),
        .o_wdata ( wdata ), .o_wid ( wid ), .o_wstrb ( wstrb ), .o_wlast ( wlast ),
        .o_wvalid ( wvalid ), .i_wready ( wready ),
        .i_bid ( bid ), .i_bresp ( bresp ), .i_bvalid ( bvalid ), .o_bready ( bready ));

    ps1_axi_mem_model #(.BASE ( DDR_BASE ), .WORDS ( 1 << 20 )) u_axi (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_araddr ( araddr ), .i_arid ( arid ), .i_arlen ( arlen ), .i_arsize ( arsize ),
        .i_arburst ( arburst ), .i_arvalid ( arvalid ), .o_arready ( arready ),
        .o_rdata ( rdata ), .o_rid ( rid ), .o_rresp ( rresp ), .o_rlast ( rlast ),
        .o_rvalid ( rvalid ), .i_rready ( rready ),
        .i_awaddr ( awaddr ), .i_awid ( awid ), .i_awlen ( awlen ), .i_awsize ( awsize ),
        .i_awburst ( awburst ), .i_awvalid ( awvalid ), .o_awready ( awready ),
        .i_wdata ( wdata ), .i_wid ( wid ), .i_wstrb ( wstrb ), .i_wlast ( wlast ),
        .i_wvalid ( wvalid ), .o_wready ( wready ),
        .o_bid ( bid ), .o_bresp ( bresp ), .o_bvalid ( bvalid ), .i_bready ( bready ));

`ifdef PS1_CYCLES
`ifndef PS1_CYC_VROWS
    `define PS1_CYC_VROWS 256
`endif
    // VRAM: ps1_vram_ddr on its own AXI memory, as on the ZedBoard's HP1
    logic        vclk = 1'b0;                               // 25.175 MHz to clk's 33.8688
    always #6.727 vclk = ~vclk;
    logic [ 1:0] vrst = 2'b00;
    always_ff @(posedge vclk) vrst <= {vrst[0], rst_n};
    wire         vr_busy, vr_err, vr_hit, vr_fill, vr_late;
    wire         vr_we, vr_w4, vr_re, vr_wait, vr_stb;
    wire  [ 1:0] vr_pf;
    wire  [18:0] vr_waddr, vr_raddr, vr_saddr;
    wire  [15:0] vr_wdat, vr_rdat, vr_sdat, vr_sdat2;
    wire  [ 8:0] vr_ly;
    wire  [ 9:0] vr_lx;
    wire  [10:0] vr_ln;
    wire  [31:0] v_araddr, v_awaddr;
    wire  [ 5:0] v_arid, v_rid, v_awid, v_wid, v_bid;
    wire  [ 3:0] v_arlen, v_awlen;
    wire  [ 1:0] v_arsize, v_arburst, v_rresp, v_awsize, v_awburst, v_bresp;
    wire         v_arvalid, v_arready, v_rlast, v_rvalid, v_rready;
    wire         v_awvalid, v_awready, v_wlast, v_wvalid, v_wready, v_bvalid, v_bready;
    wire  [63:0] v_rdata, v_wdata;
    wire  [ 7:0] v_wstrb;
    ps1_vram_ddr #( .BASE ( 32'h0180_0000 ), .CACHE_ROWS ( `PS1_CYC_VROWS ), .CLEAR ( 1'b0 ) ) u_vram (
        .i_clk ( clk ), .i_rst_n ( rst_n ), .o_busy ( vr_busy ), .o_err ( vr_err ),
        .o_hit ( vr_hit ), .o_fill ( vr_fill ),
        .i_we ( vr_we ), .i_w4 ( vr_w4 ), .i_waddr ( vr_waddr ), .i_wdat ( vr_wdat ),
        .i_re ( vr_re ), .i_raddr ( vr_raddr ), .i_pf ( vr_pf ), .o_rdat ( vr_rdat ), .o_wait ( vr_wait ),
        .i_vclk ( vclk ), .i_vrst_n ( vrst[1] ),
        .i_lreq_stb ( vr_stb ), .i_lreq_y ( vr_ly ), .i_lreq_x ( vr_lx ), .i_lreq_n ( vr_ln ),
        .i_vaddr ( vr_saddr ), .o_vdat ( vr_sdat ), .o_vdat2 ( vr_sdat2 ),
        .o_underrun ( ), .o_underruns ( ), .o_late_tgl ( vr_late ),
        .o_araddr ( v_araddr ), .o_arid ( v_arid ), .o_arlen ( v_arlen ), .o_arsize ( v_arsize ),
        .o_arburst ( v_arburst ), .o_arvalid ( v_arvalid ), .i_arready ( v_arready ),
        .i_rdata ( v_rdata ), .i_rid ( v_rid ), .i_rresp ( v_rresp ), .i_rlast ( v_rlast ),
        .i_rvalid ( v_rvalid ), .o_rready ( v_rready ),
        .o_awaddr ( v_awaddr ), .o_awid ( v_awid ), .o_awlen ( v_awlen ), .o_awsize ( v_awsize ),
        .o_awburst ( v_awburst ), .o_awvalid ( v_awvalid ), .i_awready ( v_awready ),
        .o_wdata ( v_wdata ), .o_wid ( v_wid ), .o_wstrb ( v_wstrb ), .o_wlast ( v_wlast ),
        .o_wvalid ( v_wvalid ), .i_wready ( v_wready ),
        .i_bid ( v_bid ), .i_bresp ( v_bresp ), .i_bvalid ( v_bvalid ), .o_bready ( v_bready ));
    ps1_axi_mem_model #(.BASE ( 32'h0180_0000 ), .WORDS ( 1 << 17 )) u_vaxi (
        .i_clk ( clk ), .i_rst_n ( rst_n ),
        .i_araddr ( v_araddr ), .i_arid ( v_arid ), .i_arlen ( v_arlen ), .i_arsize ( v_arsize ),
        .i_arburst ( v_arburst ), .i_arvalid ( v_arvalid ), .o_arready ( v_arready ),
        .o_rdata ( v_rdata ), .o_rid ( v_rid ), .o_rresp ( v_rresp ), .o_rlast ( v_rlast ),
        .o_rvalid ( v_rvalid ), .i_rready ( v_rready ),
        .i_awaddr ( v_awaddr ), .i_awid ( v_awid ), .i_awlen ( v_awlen ), .i_awsize ( v_awsize ),
        .i_awburst ( v_awburst ), .i_awvalid ( v_awvalid ), .o_awready ( v_awready ),
        .i_wdata ( v_wdata ), .i_wid ( v_wid ), .i_wstrb ( v_wstrb ), .i_wlast ( v_wlast ),
        .i_wvalid ( v_wvalid ), .o_wready ( v_wready ),
        .o_bid ( v_bid ), .o_bresp ( v_bresp ), .o_bvalid ( v_bvalid ), .i_bready ( v_bready ));
    string       vram_hex;
    initial begin
        #1;
        if ($value$plusargs("VRAM_HEX=%s", vram_hex)) $readmemh(vram_hex, u_vaxi.mem);
    end
    always_ff @(posedge clk)
        if (vr_err) begin $display("ERROR: ps1_vram_ddr reported an AXI error"); $finish; end
    // +VRAM_OUT=<file>: VRAM as the DDR holds it at the end (64-bit words, as +VRAM_HEX)
    string       vram_out;
    final if ($value$plusargs("VRAM_OUT=%s", vram_out)) $writememh(vram_out, u_vaxi.mem);
`endif

    always_ff @(posedge clk) begin
        if (ddr_err)  begin $display("ERROR: ps1_ddr reported an AXI error");  $finish; end
        if (spu_late) begin $display("ERROR: an SPU frame overran");           $finish; end
    end
`else
    wire ps1_rst_n = rst_n;
    wire spu_late;
`endif

    ps1 #(
        .BIOS_FILE    ( BIOS_FILE  )
`ifdef PS1_DDR
       ,.EXT_MEM      ( 1'b1       )
`endif
`ifdef PS1_CACHE_KB
       ,.ICACHE_KB    ( `PS1_CACHE_KB )
       ,.DCACHE_KB    ( `PS1_CACHE_KB )
`endif
`ifdef PS1_CYCLES
       ,.VRAM_ROWS    ( 512        )
       ,.EXT_VRAM     ( 1'b1       )
`endif
    ) dut (
        .i_clk        ( clk        ),
        .i_rst_n      ( ps1_rst_n  ),
`ifdef PS1_CYCLES
        .i_vga_clk    ( vclk       ),
`else
        .i_vga_clk    ( clk        ),
`endif
        .o_vga_hsync  ( vga_hsync  ),
        .o_vga_vsync  ( vga_vsync  ),
        .o_vga_r      ( vga_r      ),
        .o_vga_g      ( vga_g      ),
        .o_vga_b      ( vga_b      ),
        .o_vga_de     (            ),
        .o_aud_l      ( aud_l      ),
        .o_aud_r      ( aud_r      ),
        .o_aud_valid  ( aud_valid  ),
        .o_spu_late   ( spu_late   ),
`ifdef PS1_DDR
        .o_mem_sel    ( mem_sel    ),
        .o_mem_bios   ( mem_bios   ),
        .o_mem_adr    ( mem_adr    ),
        .o_mem_wdat   ( mem_wdat   ),
        .o_mem_byte_en( mem_byte_en),
        .o_mem_we     ( mem_we     ),
        .o_mem_re     ( mem_re     ),
        .i_mem_rdat   ( mem_rdat   ),
        .i_mem_rdat_hi( mem_rdat_hi),
        .i_mem_ack    ( mem_ack    ),
        .o_sram_we    ( sram_we    ),
        .o_sram_re    ( sram_re    ),
        .o_sram_addr  ( sram_addr  ),
        .o_sram_wdat  ( sram_wdat  ),
        .i_sram_rdat  ( sram_rdat  ),
        .i_sram_rdy   ( sram_rdy   ),
`ifdef PS1_CYCLES
        .o_vram_we ( vr_we ), .o_vram_waddr ( vr_waddr ), .o_vram_wdat ( vr_wdat ), .o_vram_re ( vr_re ),
        .o_vram_raddr ( vr_raddr ), .o_vram_w4 ( vr_w4 ), .o_vram_pf ( vr_pf ),
        .i_vram_rdat ( vr_rdat ), .i_vram_wait ( vr_wait ), .o_scan_vaddr ( vr_saddr ), .i_scan_vdat ( vr_sdat ),
        .i_scan_vdat2 ( vr_sdat2 ), .o_scan_lreq_stb ( vr_stb ), .o_scan_lreq_y ( vr_ly ),
        .o_scan_lreq_x ( vr_lx ), .o_scan_lreq_n ( vr_ln ),
`else
        .o_vram_we ( ), .o_vram_waddr ( ), .o_vram_wdat ( ), .o_vram_re ( ), .o_vram_raddr ( ), .o_vram_w4 ( ), .o_vram_pf ( ),
        .i_vram_rdat ( 16'd0 ), .i_vram_wait ( 1'b0 ), .o_scan_vaddr ( ), .i_scan_vdat ( 16'd0 ),
        .i_scan_vdat2 ( 16'd0 ), .o_scan_lreq_stb ( ), .o_scan_lreq_y ( ), .o_scan_lreq_x ( ),
        .o_scan_lreq_n ( ),
`endif
`else
        .o_mem_sel    (            ),
        .o_mem_bios   (            ),
        .o_mem_adr    (            ),
        .o_mem_wdat   (            ),
        .o_mem_byte_en(            ),
        .o_mem_we     (            ),
        .o_mem_re     (            ),
        .i_mem_rdat   ( 32'd0      ),
        .i_mem_ack    ( 1'b0       ),
        .o_sram_we    (            ),
        .o_sram_re    (            ),
        .o_sram_addr  (            ),
        .o_sram_wdat  (            ),
        .i_sram_rdat  ( 16'd0      ),
        .i_sram_rdy   ( 1'b1       ),
        .o_vram_we ( ), .o_vram_waddr ( ), .o_vram_wdat ( ), .o_vram_re ( ), .o_vram_raddr ( ), .o_vram_w4 ( ), .o_vram_pf ( ),
        .i_vram_rdat ( 16'd0 ), .i_vram_wait ( 1'b0 ), .o_scan_vaddr ( ), .i_scan_vdat ( 16'd0 ),
        .i_scan_vdat2 ( 16'd0 ), .o_scan_lreq_stb ( ), .o_scan_lreq_y ( ), .o_scan_lreq_x ( ),
        .o_scan_lreq_n ( ),
`endif
        .o_ctl1_cmd   ( ctl1_cmd   ),
        .i_ctl1_dat   ( 1'b1       ),
        .o_ctl1_att_n ( ctl1_att_n ),
        .o_ctl1_clk   ( ctl1_clk   ),
        .i_ctl1_ack_n ( 1'b1       ),
        .o_ctl2_cmd   ( ctl2_cmd   ),
        .i_ctl2_dat   ( 1'b1       ),
        .o_ctl2_att_n ( ctl2_att_n ),
        .o_ctl2_clk   ( ctl2_clk   ),
        .i_ctl2_ack_n ( 1'b1       ),
        .o_sio1_tx    ( sio1_tx    ),
        .i_sio1_rx    ( 1'b1       ),
        .i_img_present( 1'b0       ),
        .o_img_req    (            ),
        .o_img_hdr    (            ),
        .o_img_lba    (            ),
        .i_img_valid  ( 1'b0       ),
        .i_img_data   ( 8'd0       )
    );

`ifdef PS1_CYCLES
    // Where the CPU's clocks go, in place of the trace (make cpu_cycles)
    ps1_cpu_cycles u_cycles (
        .i_clk          ( clk ),
        .i_rst_n        ( dut.w_rst_n ),
        .i_ex_valid     ( dut.u_ps1_cpu.u_cpu.ex_valid ),
        .i_ex_stall     ( dut.u_ps1_cpu.u_cpu.ex_stall ),
        .i_exception    ( dut.u_ps1_cpu.u_cpu.exception_req ),
        .i_flush        ( dut.u_ps1_cpu.u_cpu.exception_taken ),
        .i_rd_kill      ( dut.u_ps1_cpu.u_cpu.rd_kill ),
        .i_pc           ( dut.u_ps1_cpu.u_cpu.ex_pc ),
        .i_instr        ( dut.u_ps1_cpu.u_cpu.ex_instruction ),
        .i_mem_stall    ( dut.u_ps1_cpu.u_cpu.memory_stall ),
        .i_div_hold     ( dut.u_ps1_cpu.u_cpu.w_div_hold ),
        .i_cop2_hold    ( dut.u_ps1_cpu.u_cpu.cop2_hold ),
        .i_mem_adr      ( dut.u_ps1_cpu.u_cpu.memory_phys_address ),
        .i_if_stall     ( dut.u_ps1_cpu.u_cpu.u_instruction_memory.Stall ),
        .i_if_valid     ( dut.u_ps1_cpu.u_cpu.u_instruction_memory.instr_valid_r ),
        .i_if_redirect  ( dut.u_ps1_cpu.u_cpu.u_instruction_memory.Redirect ),
        .i_if_defer     ( dut.u_ps1_cpu.u_cpu.u_instruction_memory.defer_c ),
        .i_if_deliver   ( (dut.u_ps1_cpu.u_cpu.u_instruction_memory.fetch_request_c && dut.u_ps1_cpu.u_cpu.u_instruction_memory.line_hit_c && dut.u_ps1_cpu.u_cpu.u_instruction_memory.state_r == 2'd0) || dut.u_ps1_cpu.u_cpu.u_instruction_memory.early_hit_c ),
        .i_if_state     ( dut.u_ps1_cpu.u_cpu.u_instruction_memory.state_r ),
        .i_if_look      ( dut.u_ps1_cpu.u_cpu.u_instruction_memory.look_start_c ),
        .i_id_valid     ( dut.u_ps1_cpu.u_cpu.id_instruction_valid ),
        .i_bus_we       ( dut.w_cpu_we ),
        .i_bus_ack      ( dut.w_cpu_ack ),
        .i_bus_adr      ( dut.w_cpu_adr ),
        .i_gpu_busy     ( dut.u_ps1_gpu.w_busy ),
        .i_vram_hit     ( vr_hit ),
        .i_vram_fill    ( vr_fill ),
        .i_vram_we      ( vr_we && !vr_wait ),
        .i_vram_wait    ( (vr_we || vr_re) && vr_wait ),
        .i_vram_wait_w  ( vr_we && vr_wait ),
        .i_late_tgl     ( vr_late ),
        .i_vblank       ( dut.w_gpu_vblank )
    );
`else
    ps1_cpu_trace_monitor u_monitor (
        .i_clk             ( clk                                                        ),
        .i_rst_n           ( dut.w_rst_n                                                ),
        .i_retire          ( dut.u_ps1_cpu.u_cpu.trace_retire     ),
        .i_pc              ( dut.u_ps1_cpu.u_cpu.trace_pc         ),
        .i_instr           ( dut.u_ps1_cpu.u_cpu.trace_instr      ),
        .i_wb_index        ( dut.u_ps1_cpu.u_cpu.trace_rf_index   ),
        .i_wb_value        ( dut.u_ps1_cpu.u_cpu.trace_rf_value   ),
        .i_exception_start ( dut.u_ps1_cpu.u_cpu.trace_exception  ),
        .i_cause_exccode   ( dut.u_ps1_cpu.u_cpu.g_cp0_r3k.u_coprocessor_0.r_cause_exccode ),
        .i_cause_bd        ( dut.u_ps1_cpu.u_cpu.g_cp0_r3k.u_coprocessor_0.r_cause_bd      ),
        .i_epc             ( dut.u_ps1_cpu.u_cpu.g_cp0_r3k.u_coprocessor_0.r_epc           ),
        .i_badvaddr        ( dut.u_ps1_cpu.u_cpu.g_cp0_r3k.u_coprocessor_0.r_badvaddr      ),
        .i_random          ( 6'd0                                                          ),
        .i_bus_adr         ( dut.w_cpu_adr                                              ),
        .i_bus_wdat        ( dut.w_cpu_wdat                                             ),
        .i_bus_byte_en     ( dut.w_cpu_byte_en                                          ),
        .i_bus_we          ( dut.w_cpu_we                                               ),
        .i_bus_re          ( dut.w_cpu_re                                               ),
        .i_bus_ack         ( dut.w_cpu_ack                                              ),
        .i_aud_valid       ( aud_valid                                                  ),
        .i_aud_l           ( aud_l                                                      ),
        .i_aud_r           ( aud_r                                                      ),
        .i_dma_ev          ( dut.u_ps1_dma.w_ev                                         ),
        .i_dma_ch          ( dut.u_ps1_dma.r_ch                                         ),
        .i_dma_data        ( dut.u_ps1_dma.w_ev_data                                    ),
        .i_dma_done        ( dut.u_ps1_dma.w_done                                       ),
        .i_dma_seg         ( dut.u_ps1_dma.w_seg                                        ),
        .i_spu_ff          ( dut.u_ps1_spu.o_ff_move                                    ),
        .i_wait_cycles     ( 32'd0                                                      )
    );
`endif

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            irq_src <= 11'd0;
        end else if (dut.w_cpu_we && dut.w_cpu_ack && {dut.w_cpu_adr[31:2], 2'b00} == 32'h1F80_2104) begin
            irq_src <= dut.w_cpu_wdat[10:0];
        end
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gpu_lines <= 4'd0;
        end else if (dut.w_cpu_we && dut.w_cpu_ack && {dut.w_cpu_adr[31:2], 2'b00} == 32'h1F80_2108) begin
            gpu_lines <= dut.w_cpu_wdat[3:0];
        end
    end

    initial begin
        force dut.w_irq_src      = irq_src | {1'b0, dut.w_spu_irq, 2'd0, dut.w_timer_irq, dut.w_dma_irq,
                                              1'b0, dut.w_gpu_irq, dut.w_gpu_vblank};
        force dut.w_timer_hblank = gpu_lines[3] ? gpu_lines[0] : dut.w_gpu_hblank;
        force dut.w_timer_vblank = gpu_lines[3] ? gpu_lines[1] : dut.w_gpu_vblank;
        force dut.w_timer_dot    = gpu_lines[3] ? gpu_lines[2] : dut.w_gpu_dot;
    end

    always #5 clk = ~clk;

    initial begin
        clk   = 1'b0;
        rst_n = 1'b0;

        // ps1_ram keeps one byte-wide memory per lane
        for (int i = 0; i < RAM_WORDS; i++) ram_image[i] = 32'd0;
        if ($value$plusargs("RAM_HEX=%s", ram_hex)) begin
            $readmemh(ram_hex, ram_image);
        end
`ifdef PS1_DDR
        // Main RAM at 0100_0000h, BIOS at 0120_0000h (64-bit words of the model)
        for (int i = 0; i < 131072; i++) bios_image[i] = 32'd0;
        $readmemh(BIOS_FILE, bios_image);
        for (int i = 0; i < RAM_WORDS / 2; i++)
            u_axi.mem[i] = {ram_image[2*i+1], ram_image[2*i]};
        for (int i = 0; i < 65536; i++)
            u_axi.mem[(32'h0020_0000 >> 3) + i] = {bios_image[2*i+1], bios_image[2*i]};
`else
        for (int i = 0; i < RAM_WORDS; i++) begin
            dut.g_mem.u_ps1_ram.r_mem0[i] = ram_image[i][ 7: 0];
            dut.g_mem.u_ps1_ram.r_mem1[i] = ram_image[i][15: 8];
            dut.g_mem.u_ps1_ram.r_mem2[i] = ram_image[i][23:16];
            dut.g_mem.u_ps1_ram.r_mem3[i] = ram_image[i][31:24];
        end
`endif

        #20;
        rst_n = 1'b1;
    end
endmodule
`default_nettype wire
