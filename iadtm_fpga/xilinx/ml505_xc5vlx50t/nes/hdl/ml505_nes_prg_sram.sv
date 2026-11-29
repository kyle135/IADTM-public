//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_nes_prg_sram.sv
//  Module:      ml505_nes_prg_sram
//  Description:
//      The NES cartridge's PRG ROM in the ML505's ZBT SRAM (for cartridges too large
//      for the FPGA; the core is built with NES_EXTERNAL_PRG). Each PRG byte is kept
//      in its own SRAM word (byte address = word address, data on DQ[7:0]). The SRAM
//      (256K x 32) is on board address lines A1..A18, which are o_sram_a[29:12] in
//      ../ml505.ucf's IBM-style numbering: word address bit k goes on o_sram_a[29-k],
//      as ../hdl/fpga_top.sv does (A19..A23 reach only the flash). The data line order
//      does not matter, since only this module writes and reads the SRAM.
//
//      The SRAM runs on i_clk (25 MHz) with the timing ../hdl/fpga_top.sv found on
//      this board: every output registered in its IOB, the SRAM clock forwarded
//      inverted by an ODDR (the SRAM samples mid-cycle), read data taken in an IOB
//      register at the second rising edge after the command, and write data driven
//      two edges after the write command (ZBT late write). Reads and writes can
//      follow each other on any cycle.
//
//      Running (i_run = 1): a read of the NES's current PRG address is issued every
//      cycle and o_nes_rdat follows it three cycles later. The CPU changes the
//      address on its clock edge and samples the data at the next one, about 14 of
//      these clocks later, by when o_nes_rdat has been the right byte for 10 clocks
//      and does not change; so the crossing needs no synchronizer.
//
//      Loading (i_run = 0): i_op (from the JTAG debug register, command 0xA7) starts
//      a block of 128 bytes at byte address i_op_data[23:0]: written from
//      i_op_data[1055:32] (byte k at bits 32 + 8k) if i_op_data[31] = 0, or read into
//      o_readback (byte k at bits 8k) if it is 1. o_busy is high while a block runs.
//
//  Date:        2026-11-28
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_nes_prg_sram
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // 25 MHz (in phase with the core's system clock)
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // NES side                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_run,                // 1 = the NES reads; 0 = the loader owns the SRAM
    input  wire  [19:0]   i_nes_adr,            // PRG byte address (after mapper banking)
    output wire  [7:0]    o_nes_rdat,           // PRG byte
    //------------------------------------------//---------------------------------------
    // Loader side                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_op,                 // One-cycle pulse: run the block in i_op_data
    input  wire  [1055:0] i_op_data,            // [23:0] address, [31] read, [1055:32] data
    output wire  [1023:0] o_readback,           // Bytes from the last read block
    output wire           o_busy,               // A block is running
    //------------------------------------------//---------------------------------------
    // ZBT SRAM                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output wire  [30:7]   o_sram_a,             // Address (board numbering as ../ml505.ucf)
    output wire           o_sram_cen,           // Chip enable (active low)
    output wire           o_sram_oen,           // Output enable (active low)
    output wire           o_sram_wen,           // Write enable (active low)
    output wire  [3:0]    o_sram_ben,           // Byte enables (active low)
    output wire           o_sram_adv_ldn,       // Advance/load (active low: load)
    inout  wire  [31:0]   t_sram_dq,            // Data
    output wire           o_sram_zbt_clk_out    // SRAM clock (i_clk inverted)
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int BLOCK_BYTES = 128;           // Bytes per loader block

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals: the IOB registers (map -pr b packs them)
    (* IOB = "TRUE" *) logic [17:0] r_a;        // Word address
    (* IOB = "TRUE" *) logic        r_wen;      // Write command (active low)
    (* IOB = "TRUE" *) logic [7:0]  r_dq_o;     // Write data
    (* IOB = "TRUE" *) logic        r_dq_tn;    // DQ[7:0] driven when 0
    (* IOB = "TRUE" *) logic [7:0]  r_dq_i;     // Read data (second rising edge)
    // Registered signals: control
    logic          r_busy;                      // A block is running
    logic          r_blk_rd;                    // ... it is a read
    logic [7:0]    r_blk_cnt;                   // Commands issued in this block
    logic [23:0]   r_blk_adr;                   // Next address in the block
    logic [1023:0] r_blk_data;                  // Write data, shifted one byte per command
    logic [1:0]    r_wr_pipe;                   // A write was issued 1 and 2 cycles ago
    logic [7:0]    r_wr_data1;                  // ... its data, 1 cycle ago
    logic [7:0]    r_wr_data2;                  // ... and 2 cycles ago
    logic [2:0]    r_rd_pipe;                   // A block read was issued 1, 2 and 3 cycles ago
    logic [7:0]    r_rb_cnt;                    // Block-read bytes received
    logic [1023:0] r_readback;                  // Block-read bytes
    logic [7:0]    r_nes_rdat;                  // NES data (from r_dq_i)

    // Combinational signals
    logic          c_blk_cmd;                   // The block issues a command this cycle
    logic [17:0]   c_adr;                       // This cycle's command address
    logic          c_wr;                        // This cycle's command is a write

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_blk_cmd = r_busy && (r_blk_cnt != BLOCK_BYTES[7:0]);
    assign c_adr     = c_blk_cmd ? r_blk_adr[17:0] : i_nes_adr[17:0];
    assign c_wr      = c_blk_cmd && !r_blk_rd;

    // Address: one PRG byte per word; word address bit k on board line A(k+1),
    // o_sram_a[29-k]. A0 (o_sram_a[30]) and A19..A23 (o_sram_a[11:7]) are low.
    assign o_sram_a          = {1'b0,
                                r_a[ 0], r_a[ 1], r_a[ 2], r_a[ 3], r_a[ 4], r_a[ 5],
                                r_a[ 6], r_a[ 7], r_a[ 8], r_a[ 9], r_a[10], r_a[11],
                                r_a[12], r_a[13], r_a[14], r_a[15], r_a[16], r_a[17],
                                5'd0};
    assign o_sram_cen        = 1'b0;            // Selected every cycle (a read when idle)
    assign o_sram_oen        = 1'b0;            // The SRAM drives only its read slots
    assign o_sram_wen        = r_wen;
    assign o_sram_ben        = 4'b0000;
    assign o_sram_adv_ldn    = 1'b0;            // Every command loads a new address
    assign t_sram_dq[7:0]    = r_dq_tn ? 8'hzz : r_dq_o;
    assign t_sram_dq[31:8]   = 24'hzzzzzz;
    assign o_nes_rdat        = r_nes_rdat;
    assign o_readback        = r_readback;
    assign o_busy            = r_busy;

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : SRAM
        if (!i_rst_n) begin
            r_a        <= '0;
            r_wen      <= 1'b1;
            r_dq_o     <= '0;
            r_dq_tn    <= 1'b1;
            r_dq_i     <= '0;
            r_busy     <= 1'b0;
            r_blk_rd   <= 1'b0;
            r_blk_cnt  <= '0;
            r_blk_adr  <= '0;
            r_blk_data <= '0;
            r_wr_pipe  <= '0;
            r_wr_data1 <= '0;
            r_wr_data2 <= '0;
            r_rd_pipe  <= '0;
            r_rb_cnt   <= '0;
            r_readback <= '0;
            r_nes_rdat <= '0;
        end
        else begin
            // Command (registered in the IOBs; the SRAM takes it mid-cycle).
            r_a   <= c_adr;
            r_wen <= !c_wr;
            // Late write: the data goes out two edges after its command.
            r_wr_pipe  <= {r_wr_pipe[0], c_wr};
            r_wr_data1 <= r_blk_data[7:0];
            r_wr_data2 <= r_wr_data1;
            r_dq_o     <= r_wr_data2;
            r_dq_tn    <= !r_wr_pipe[1];
            // Read data at the second rising edge after its command.
            r_dq_i    <= t_sram_dq[7:0];
            r_rd_pipe <= {r_rd_pipe[1:0], c_blk_cmd && r_blk_rd};
            if (i_run)
                r_nes_rdat <= r_dq_i;

            // Loader blocks.
            if (!r_busy) begin
                if (i_op && !i_run) begin
                    r_busy     <= 1'b1;
                    r_blk_rd   <= i_op_data[31];
                    r_blk_cnt  <= '0;
                    r_blk_adr  <= i_op_data[23:0];
                    r_blk_data <= i_op_data[1055:32];
                    r_rb_cnt   <= '0;
                end
            end
            else begin
                if (c_blk_cmd) begin
                    r_blk_cnt  <= r_blk_cnt + 1'b1;
                    r_blk_adr  <= r_blk_adr + 1'b1;
                    r_blk_data <= {8'h00, r_blk_data[1023:8]};
                end
                // A read whose command register is loaded at edge n is captured in
                // r_dq_i at edge n + 2 and taken here at edge n + 3 (r_rd_pipe[2]).
                if (r_rd_pipe[2]) begin
                    r_readback <= {r_dq_i, r_readback[1023:8]};
                    r_rb_cnt   <= r_rb_cnt + 1'b1;
                end
                // Done when every command is out and, for a read, every byte is in.
                if (!c_blk_cmd && (r_blk_cnt == BLOCK_BYTES[7:0]) &&
                    (!r_blk_rd || (r_rb_cnt == BLOCK_BYTES[7:0])) && (r_wr_pipe == 2'b00))
                    r_busy <= 1'b0;
            end
        end
    end : SRAM

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    // SRAM clock: i_clk inverted (D1 = 0 on the rising edge, D2 = 1 on the falling).
    ODDR #(.DDR_CLK_EDGE("OPPOSITE_EDGE")) u_sram_clk_oddr
    (   .Q  ( o_sram_zbt_clk_out ), .C ( i_clk ), .CE ( 1'b1 ), .R ( 1'b0 ), .S ( 1'b0 ),
        .D1 ( 1'b0               ), .D2 ( 1'b1 ));
endmodule : ml505_nes_prg_sram
`default_nettype wire
