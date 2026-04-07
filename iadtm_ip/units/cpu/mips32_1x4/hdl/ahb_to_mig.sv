`timescale 1ns / 1ps
//============================================================================
// Module:  ahb_to_mig
// Description: Bridge from AHB-Lite (32-bit) to MIG native interface
//              (128-bit, 4:1 PHY ratio).
//
//              Translates single-beat AHB reads and writes into MIG
//              native commands. For reads, the bridge reads 128 bits
//              and returns the correct 32-bit slice. For writes, it
//              issues a 128-bit write with a 16-byte mask that only
//              enables the relevant bytes.
//
//              The bridge holds HREADY low while waiting for MIG.
//
// Parameters:
//   A   — AHB address width (default 32)
//   D   — AHB data width (default 32)
//   MD  — MIG data width (default 128, must be D * PHY_RATIO)
//   MA  — MIG address width (default 28)
//
// MIG Native Interface (4:1 ratio, 32-bit DDR2):
//   app_cmd[2:0]      — 000 = write, 001 = read
//   app_addr[27:0]    — {bank, row, col, 3'b000}
//   app_wdf_data[127:0] — write data (4 x 32-bit words)
//   app_wdf_mask[15:0]  — byte mask (1 = mask/skip, 0 = write)
//   app_rd_data[127:0]  — read data
//============================================================================

module ahb_to_mig
#(
    parameter int A  = 32,
    parameter int D  = 32,
    parameter int MD = 128,
    parameter int MA = 28
)(
    input  wire             clk,
    input  wire             rstn,

    // ---- AHB-Lite slave port ----
    input  wire             HSEL,
    input  wire             HWRITE,
    input  wire [  1:0]     HTRANS,
    input  wire [  2:0]     HSIZE,
    input  wire [  3:0]     HPROT,
    input  wire [A-1:0]     HADDR,
    input  wire [D-1:0]     HWDATA,
    output reg  [D-1:0]     HRDATA,
    output reg              HREADY,

    // ---- MIG native master port ----
    output reg  [  2:0]     app_cmd,
    output reg  [MA-1:0]    app_addr,
    output reg              app_en,
    input  wire             app_rdy,

    output reg  [MD-1:0]    app_wdf_data,
    output reg  [MD/8-1:0]  app_wdf_mask,
    output reg              app_wdf_wren,
    output reg              app_wdf_end,
    input  wire             app_wdf_rdy,

    input  wire [MD-1:0]    app_rd_data,
    input  wire             app_rd_data_valid,
    input  wire             app_rd_data_end
);

    // ================================================================
    // Constants
    // ================================================================
    localparam CMD_WRITE = 3'b000;
    localparam CMD_READ  = 3'b001;
    localparam RATIO     = MD / D;              // 4 for 128/32
    localparam SEL_BITS  = $clog2(RATIO);       // 2 for ratio=4

    // ================================================================
    // Address-phase capture register
    // ================================================================
    // AHB-Lite has a pipelined protocol: address phase and data phase
    // are offset by one cycle. We capture the address-phase signals
    // and act on them in the next cycle (when HWDATA is valid for writes).

    reg             cap_valid;
    reg             cap_write;
    reg  [A-1:0]    cap_addr;
    reg  [  2:0]    cap_size;

    // ================================================================
    // State machine
    // ================================================================
    typedef enum logic [2:0] {
        S_IDLE,
        S_ADDR_PHASE,       // Address phase captured, waiting for data phase
        S_CMD,              // Issue MIG command
        S_CMD_WRITE,        // Issue MIG write data
        S_WAIT_RD           // Wait for MIG read data
    } state_t;

    state_t state, state_next;

    // ================================================================
    // MIG address: strip lower bits, align to 128-bit boundary
    // ================================================================
    // Physical DDR2 address seen by MIG. The bottom 4 bits (16 bytes = 128 bits)
    // are used to select the word within the 128-bit read/write.
    // MIG app_addr is in terms of the MIG's internal addressing:
    // For BANK_ROW_COLUMN with BL8 and 4:1 ratio, bottom 3 bits are zero.
    wire [MA-1:0] mig_addr = cap_addr[MA+3:4];  // Align to 128-bit (16-byte) boundary

    // Word select within 128-bit data: bits [3:2] of the byte address
    wire [SEL_BITS-1:0] word_sel = cap_addr[SEL_BITS+1:2];

    // ================================================================
    // Byte lane mask generation
    // ================================================================
    // MIG mask: 1 = skip (mask out), 0 = write.
    // For a 32-bit write to word_sel=N, we mask all bytes except [N*4 +: 4].
    // For sub-word writes (SB, SH), further mask based on HSIZE and addr[1:0].

    reg [MD/8-1:0] byte_mask;

    always @(*) begin
        byte_mask = {(MD/8){1'b1}};  // Default: mask everything (no write)

        case (cap_size)
            3'b000: begin  // Byte
                byte_mask[word_sel * 4 + cap_addr[1:0]] = 1'b0;
            end
            3'b001: begin  // Halfword
                byte_mask[word_sel * 4 + {cap_addr[1], 1'b0}]     = 1'b0;
                byte_mask[word_sel * 4 + {cap_addr[1], 1'b0} + 1] = 1'b0;
            end
            3'b010: begin  // Word (32-bit)
                byte_mask[word_sel * 4 + 0] = 1'b0;
                byte_mask[word_sel * 4 + 1] = 1'b0;
                byte_mask[word_sel * 4 + 2] = 1'b0;
                byte_mask[word_sel * 4 + 3] = 1'b0;
            end
            default: begin // Word
                byte_mask[word_sel * 4 + 0] = 1'b0;
                byte_mask[word_sel * 4 + 1] = 1'b0;
                byte_mask[word_sel * 4 + 2] = 1'b0;
                byte_mask[word_sel * 4 + 3] = 1'b0;
            end
        endcase
    end

    // ================================================================
    // Write data placement
    // ================================================================
    // Replicate the 32-bit write data across all 4 positions.
    // The byte_mask ensures only the correct position is written.
    wire [MD-1:0] wdata_replicated = {RATIO{HWDATA}};

    // ================================================================
    // Read data extraction
    // ================================================================
    reg [D-1:0] rd_word;
    always @(*) begin
        rd_word = app_rd_data[word_sel * D +: D];
    end

    // ================================================================
    // State machine — sequential
    // ================================================================
    always @(posedge clk or negedge rstn) begin
        if (!rstn)
            state <= S_IDLE;
        else
            state <= state_next;
    end

    // ================================================================
    // State machine — combinational
    // ================================================================
    always @(*) begin
        state_next   = state;
        HREADY       = 1'b0;
        app_en       = 1'b0;
        app_cmd      = CMD_READ;
        app_addr     = '0;
        app_wdf_data = '0;
        app_wdf_mask = '1;
        app_wdf_wren = 1'b0;
        app_wdf_end  = 1'b0;

        case (state)
            // ----------------------------------------------------------
            S_IDLE: begin
                HREADY = 1'b1;  // Accept new AHB transaction
                if (HSEL && HTRANS[1]) begin
                    // Valid AHB transfer (NONSEQ or SEQ)
                    state_next = S_ADDR_PHASE;
                end
            end

            // ----------------------------------------------------------
            S_ADDR_PHASE: begin
                // Address phase captured last cycle. Now HWDATA is valid.
                if (cap_write) begin
                    state_next = S_CMD_WRITE;
                end
                else begin
                    // Read: issue MIG read command immediately
                    state_next = S_CMD;
                end
            end

            // ----------------------------------------------------------
            S_CMD: begin
                // Issue MIG read command
                app_en   = 1'b1;
                app_cmd  = CMD_READ;
                app_addr = mig_addr;

                if (app_rdy) begin
                    state_next = S_WAIT_RD;
                end
                // else: hold, MIG not ready
            end

            // ----------------------------------------------------------
            S_CMD_WRITE: begin
                // Issue MIG write command + data simultaneously
                app_en       = 1'b1;
                app_cmd      = CMD_WRITE;
                app_addr     = mig_addr;
                app_wdf_data = wdata_replicated;
                app_wdf_mask = byte_mask;
                app_wdf_wren = 1'b1;
                app_wdf_end  = 1'b1;

                if (app_rdy && app_wdf_rdy) begin
                    // Both command and data accepted
                    HREADY     = 1'b1;
                    state_next = S_IDLE;
                end
                else if (app_rdy && !app_wdf_rdy) begin
                    // Command accepted but data not yet — shouldn't happen
                    // in same-cycle mode, but handle gracefully
                    state_next = S_CMD_WRITE;
                end
                // else: hold
            end

            // ----------------------------------------------------------
            S_WAIT_RD: begin
                if (app_rd_data_valid) begin
                    HREADY     = 1'b1;
                    state_next = S_IDLE;
                end
                // else: wait for MIG read data
            end

            default: state_next = S_IDLE;
        endcase
    end

    // ================================================================
    // Address-phase capture
    // ================================================================
    always @(posedge clk or negedge rstn) begin
        if (!rstn) begin
            cap_valid <= 1'b0;
            cap_write <= 1'b0;
            cap_addr  <= '0;
            cap_size  <= 3'b010;
        end
        else if (HREADY && HSEL && HTRANS[1]) begin
            cap_valid <= 1'b1;
            cap_write <= HWRITE;
            cap_addr  <= HADDR;
            cap_size  <= HSIZE;
        end
        else if (HREADY) begin
            cap_valid <= 1'b0;
        end
    end

    // ================================================================
    // Read data output register
    // ================================================================
    always @(posedge clk or negedge rstn) begin
        if (!rstn)
            HRDATA <= '0;
        else if (app_rd_data_valid)
            HRDATA <= rd_word;
    end

endmodule
