//---------------------------------------------------------------------------------------
// File Name: ps1_cpu_trace_monitor.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: Gate 1 instruction-trace monitor, shared by ps1_cpu_trace_tb (ps1_cpu
//      alone) and ps1_trace_tb (the ps1 top level). It writes the event trace that
//      sw/tools/ps1_mips_ref.py checks against its reference interpreter:
//          I <pc> <instr>        an instruction left the core's execute stage: it
//                                completed there, or raised an exception there (an
//                                instruction an interrupt replaces is not logged)
//          R <reg> <value>       a register-file write
//          S <word> <be> <data>  an acknowledged bus store (disabled lanes zeroed)
//          X <code> <bd> <epc> <badvaddr>
//                                an exception was taken (COP0 after entry)
//          W <random>            before the I record of a TLBWR or an MFC0 from Random
//                                (TLB builds): the Random value it used, which counts
//                                clock cycles the reference model cannot see
//          Q <cycle>             before the X record of an interrupt: the cycle whose
//                                closing edge the CPU took it at
//          T <cycle>             an access to the root counters, the interrupt
//                                controller, the DMA controller, the GPU, the SPU or
//                                the GPU-timing port,
//                                committed at the closing edge of this cycle (the
//                                first of the access)
//          A <left> <right>      the SPU finished a frame: its stereo sample
//          D <cycle> <ch> <data> a DMA device transfer committed at the closing edge of
//                                this cycle: a word into the GP0 FIFO or from GPUREAD,
//                                an SPU halfword, a CD-ROM word
//          C <cycle> <ch>        a DMA channel's transfer ended at this edge
//          E <cycle>             the cycle of the end-of-test store (only the store's
//                                own I record follows it)
//      Cycles count clock edges from reset (the first edge is 1). The reference model
//      cannot know when things happen, so it reads the Q, T, D and C records to step the
//      root counters, the interrupt controller, the DMA controller, the GPU and the SPU
//      to the right edge; the comparison ignores them (the model checks D's data). It compares the A records with the samples its own SPU
//      makes up to the E cycle.
//      A word store to physical 0x1F802100 ends the run; the stored value is the
//      program's status (0 = pass). Stores to 0x1F802104 are the benches' interrupt
//      port. The monitor also reports a bus access outside main RAM (8 MB mirror), the
//      BIOS, the interrupt controller, the peripheral windows (GPU, SPU, controller I/O,
//      CD-ROM) and those ports, and a run that does not end within +MAX_CYCLES.
//
//      Plusargs: +TRACE=<file>, +MAX_CYCLES=<n>
//---------------------------------------------------------------------------------------
`timescale 1ns/1ps
`default_nettype none

module ps1_cpu_trace_monitor
(
    input wire         i_clk,
    input wire         i_rst_n,
    // mips32_1 execute stage (its trace taps): i_retire is high for one cycle per
    // instruction, as it completes or raises an exception there
    input wire         i_retire,
    input wire  [31:0] i_pc,
    input wire  [31:0] i_instr,
    // mips32_1 register-file write port, in program order (index 0: no write)
    input wire  [ 4:0] i_wb_index,
    input wire  [31:0] i_wb_value,
    // mips32_1 exception entry (in execute) and the COP0 registers it sets
    input wire         i_exception_start,
    input wire  [ 4:0] i_cause_exccode,
    input wire         i_cause_bd,
    input wire  [31:0] i_epc,
    input wire  [31:0] i_badvaddr,
    // CP0 Random (TLB builds; 0 otherwise)
    input wire  [ 5:0] i_random,
    // CPU system bus
    input wire  [31:0] i_bus_adr,
    input wire  [31:0] i_bus_wdat,
    input wire  [ 3:0] i_bus_byte_en,
    input wire         i_bus_we,
    input wire         i_bus_re,
    input wire         i_bus_ack,
    // SPU audio: a frame's stereo sample
    input wire         i_aud_valid,
    input wire  [15:0] i_aud_l,
    input wire  [15:0] i_aud_r,
    // DMA: a device transfer and a channel's end (tied off without ps1_dma)
    input wire         i_dma_ev,
    input wire  [ 2:0] i_dma_ch,
    input wire  [31:0] i_dma_data,
    input wire         i_dma_done,
    input wire         i_dma_seg,       // a segment (block, node or chopping window) begins
    input wire         i_spu_ff,        // the SPU's transfer FIFO moves a halfword (ps1_spu)
    // Extra figure for the end-of-run line
    input wire  [31:0] i_wait_cycles
);
    localparam logic [31:0] TB_CTRL     = 32'h1F80_2100;
    localparam logic [31:0] TB_IRQ      = 32'h1F80_2104;
    localparam logic [31:0] TB_GPU      = 32'h1F80_2108;

    string trace_path;
    int    max_cycles;
    int    trace_fd;
    int    cycle;
    int    errors;
    int    instructions;
    logic  exception_entered;
    logic  ending;                      // the end-of-test store was acknowledged
    logic [31:0] end_status;

    function automatic logic is_ram(input logic [31:0] adr);
        return adr < 32'h0080_0000;
    endfunction

    function automatic logic is_bios(input logic [31:0] adr);
        return (adr >= 32'h1FC0_0000) && (adr < 32'h1FC8_0000);
    endfunction

    function automatic logic is_irq(input logic [31:0] adr);
        return (adr >= 32'h1F80_1070) && (adr < 32'h1F80_1078);
    endfunction

    function automatic logic is_timer(input logic [31:0] adr);
        return (adr >= 32'h1F80_1100) && (adr < 32'h1F80_1130);
    endfunction

    function automatic logic is_dma(input logic [31:0] adr);
        return (adr >= 32'h1F80_1080) && (adr < 32'h1F80_1100);
    endfunction

    function automatic logic is_gpu(input logic [31:0] adr);
        return adr == 32'h1F80_1810 || adr == 32'h1F80_1814;
    endfunction

    function automatic logic is_spu(input logic [31:0] adr);
        return (adr >= 32'h1F80_1C00) && (adr <= 32'h1F80_1FFF);
    endfunction

    // Accesses whose cycle the reference model needs
    function automatic logic is_timed(input logic [31:0] adr);
        return is_timer(adr) || is_irq(adr) || is_dma(adr) || is_gpu(adr) || is_spu(adr)
            || {adr[31:2], 2'b00} == TB_GPU;
    endfunction

    // ps1.sv's controller I/O, CD-ROM, GPU and SPU windows
    function automatic logic is_peripheral(input logic [31:0] adr);
        return (adr >= 32'h1F80_1040 && adr <= 32'h1F80_105F)
            || (adr >= 32'h1F80_1800 && adr <= 32'h1F80_1803)
            || adr == 32'h1F80_1810 || adr == 32'h1F80_1814
            || (adr >= 32'h1F80_1C00 && adr <= 32'h1F80_1FFF);
    endfunction

    function automatic logic [31:0] lane_mask(input logic [3:0] be);
        return {{8{be[3]}}, {8{be[2]}}, {8{be[1]}}, {8{be[0]}}};
    endfunction

    initial begin
        cycle        = 0;
        errors       = 0;
        instructions = 0;
        exception_entered = 1'b0;
        ending       = 1'b0;
        end_status   = 32'd0;
        if (!$value$plusargs("TRACE=%s", trace_path))      trace_path = "ps1_cpu_trace.rtl.trace";
        if (!$value$plusargs("MAX_CYCLES=%d", max_cycles)) max_cycles = 2_000_000;
        trace_fd = $fopen(trace_path, "w");
        if (trace_fd == 0) begin
            $fatal(1, "cannot open %s", trace_path);
        end
        $fdisplay(trace_fd, "# %m trace");
    end

    always @(posedge i_clk) begin
        if (i_rst_n) begin
            cycle <= cycle + 1;

            if (i_retire) begin
                // TLBWR (COP0, CO format, funct 6) or MFC0 (rs 0) from r1 (Random)
                if (!i_exception_start && (i_instr[31:26] == 6'h10)
                    && ((i_instr[25] && (i_instr[5:0] == 6'h06))
                        || ((i_instr[25:21] == 5'd0) && (i_instr[15:11] == 5'd1)))) begin
                    $fdisplay(trace_fd, "W %0d", i_random);
                end
                $fdisplay(trace_fd, "I %08h %08h", i_pc, i_instr);
                instructions <= instructions + 1;
            end

            // COP0 holds the entry's Cause, EPC and BadVAddr from the next cycle
            exception_entered <= i_exception_start;
            if (exception_entered) begin
                if (i_cause_exccode == 5'd0) begin
                    $fdisplay(trace_fd, "Q %0d", cycle);
                end
                $fdisplay(trace_fd, "X %02d %0d %08h %08h", i_cause_exccode, i_cause_bd, i_epc,
                          i_badvaddr);
            end

            // The device side commits at this edge: cycle + 1 is its number
            if (i_dma_ev) begin
                $fdisplay(trace_fd, "D %0d %0d %08h", cycle + 1, i_dma_ch, i_dma_data);
            end
            if (i_dma_seg) begin
                $fdisplay(trace_fd, "B %0d %0d", cycle + 1, i_dma_ch);
            end
            if (i_dma_done) begin
                $fdisplay(trace_fd, "C %0d %0d", cycle + 1, i_dma_ch);
            end
            if (i_spu_ff) begin
                $fdisplay(trace_fd, "F %0d", cycle + 1);
            end

            if (i_aud_valid) begin
                $fdisplay(trace_fd, "A %04h %04h", i_aud_l, i_aud_r);
            end

            if (i_wb_index != 5'd0) begin
                $fdisplay(trace_fd, "R %02d %08h", i_wb_index, i_wb_value);
            end

            if ((i_bus_re || i_bus_we) && i_bus_ack && !is_ram(i_bus_adr) && !is_bios(i_bus_adr)
                && !is_irq(i_bus_adr) && !is_dma(i_bus_adr) && !is_timer(i_bus_adr) && !is_peripheral(i_bus_adr)
                && !(i_bus_we && ({i_bus_adr[31:2], 2'b00} == TB_CTRL
                                  || {i_bus_adr[31:2], 2'b00} == TB_IRQ
                                  || {i_bus_adr[31:2], 2'b00} == TB_GPU))) begin
                $display("ERROR: %s of unmapped physical address %08h",
                         i_bus_we ? "write" : "read", i_bus_adr);
                errors <= errors + 1;
            end

            // Acknowledged in the cycle after the one it committed in: at this edge,
            // cycle still holds that cycle's number
            if ((i_bus_re || i_bus_we) && i_bus_ack && is_timed(i_bus_adr)) begin
                $fdisplay(trace_fd, "T %0d", cycle);
            end

            if (i_bus_we && i_bus_ack) begin
                $fdisplay(trace_fd, "S %08h %h %08h", {i_bus_adr[31:2], 2'b00}, i_bus_byte_en,
                          i_bus_wdat & lane_mask(i_bus_byte_en));
                if ({i_bus_adr[31:2], 2'b00} == TB_CTRL) begin
                    $fdisplay(trace_fd, "E %0d", cycle);
                    ending     <= 1'b1;
                    end_status <= i_bus_wdat;
                end
            end

            // The store is acknowledged while it still holds the execute stage: the run
            // ends when it leaves (its I record is the last)
            if (ending && i_retire) begin
                $display("TRACE_DONE status=%08h cycles=%0d instructions=%0d wait_cycles=%0d",
                         end_status, cycle, instructions + 1, i_wait_cycles);
                $fclose(trace_fd);
                if (errors != 0) begin
                    $display("FAIL: %0d bench error(s)", errors);
                end
                $finish;
            end

            if (cycle >= max_cycles) begin
                $display("FAIL: no end-of-test store within %0d cycles (%0d instructions)",
                         max_cycles, instructions);
                $fclose(trace_fd);
                $finish;
            end
        end
    end
endmodule
`default_nettype wire
