//---------------------------------------------------------------------------------------
// File Name: ps1_trace_tb.sv
// Company:   IADTM (Its All Digital To Me)
// Engineer:  Kyle Gilsdorf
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
    wire         sd_sclk;
    wire         sd_mosi;
    wire         sd_cs_n;

    logic [10:0] irq_src;
    logic [ 3:0] gpu_lines;
    logic [31:0] ram_image [0:RAM_WORDS-1];
    string       ram_hex;

    ps1 #(
        .BIOS_FILE    ( BIOS_FILE  )
    ) dut (
        .i_clk        ( clk        ),
        .i_rst_n      ( rst_n      ),
        .i_vga_clk    ( clk        ),
        .o_vga_hsync  ( vga_hsync  ),
        .o_vga_vsync  ( vga_vsync  ),
        .o_vga_r      ( vga_r      ),
        .o_vga_g      ( vga_g      ),
        .o_vga_b      ( vga_b      ),
        .o_aud_l      ( aud_l      ),
        .o_aud_r      ( aud_r      ),
        .o_aud_valid  ( aud_valid  ),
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
        .o_sd_sclk    ( sd_sclk    ),
        .o_sd_mosi    ( sd_mosi    ),
        .i_sd_miso    ( 1'b1       ),
        .o_sd_cs_n    ( sd_cs_n    ),
        .i_sd_cd_n    ( 1'b1       )
    );

    ps1_cpu_trace_monitor u_monitor (
        .i_clk             ( clk                                                        ),
        .i_rst_n           ( dut.w_rst_n                                                ),
        .i_exe_cmd         ( dut.u_ps1_cpu.u_aor3000.pipeline_exe_inst.exe_cmd          ),
        .i_exe_instr       ( dut.u_ps1_cpu.u_aor3000.pipeline_exe_inst.exe_instr        ),
        .i_exe_pc_plus4    ( dut.u_ps1_cpu.u_aor3000.pipeline_exe_inst.exe_pc_plus4     ),
        .i_wb_index        ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.mem_result_index ),
        .i_wb_value        ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.mem_result       ),
        .i_exception_start ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.exception_start  ),
        .i_cause_exccode   ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.block_cp0_inst.cause_exccode ),
        .i_cause_bd        ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.block_cp0_inst.cause_bd      ),
        .i_epc             ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.block_cp0_inst.epc           ),
        .i_badvaddr        ( dut.u_ps1_cpu.u_aor3000.pipeline_mem_inst.block_cp0_inst.badvaddr      ),
        .i_bus_adr         ( dut.w_cpu_adr                                              ),
        .i_bus_wdat        ( dut.w_cpu_wdat                                             ),
        .i_bus_byte_en     ( dut.w_cpu_byte_en                                          ),
        .i_bus_we          ( dut.w_cpu_we                                               ),
        .i_bus_re          ( dut.w_cpu_re                                               ),
        .i_bus_ack         ( dut.w_cpu_ack                                              ),
        .i_aud_valid       ( aud_valid                                                  ),
        .i_aud_l           ( aud_l                                                      ),
        .i_aud_r           ( aud_r                                                      ),
        .i_wait_cycles     ( 32'd0                                                      )
    );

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
        force dut.w_irq_src      = irq_src | {4'd0, dut.w_timer_irq, 2'd0, dut.w_gpu_irq, dut.w_gpu_vblank};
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
        for (int i = 0; i < RAM_WORDS; i++) begin
            dut.u_ps1_ram.r_mem0[i] = ram_image[i][ 7: 0];
            dut.u_ps1_ram.r_mem1[i] = ram_image[i][15: 8];
            dut.u_ps1_ram.r_mem2[i] = ram_image[i][23:16];
            dut.u_ps1_ram.r_mem3[i] = ram_image[i][31:24];
        end

        #20;
        rst_n = 1'b1;
    end
endmodule
`default_nettype wire
