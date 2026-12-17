// Author: Kyle D. Gilsdorf
//---------------------------------------------------------------------------------------
// File:        nes_mapper4.sv
// Module:      nes_mapper4
// Description: Mapper 4 (MMC3). Hardware-oriented MMC3 register decode with the
//              register-select / data windows, PRG/CHR mode state, and mirroring
//              control aligned to the real cartridge behavior.
//              REVISION selects the IRQ counter behaviour: "B" (Sharp MMC3B/MMC3C,
//              the common one) or "A" (NEC MMC3A and some early Sharp parts).
//---------------------------------------------------------------------------------------
`default_nettype none
`include "nes_ext_prg.svh"
`include "nes_cart_data.svh"
// nes_ines_to_cart.py defines it for mapper 4 ROMs ("A" for a NES 2.0 mapper 4
// submapper 4 header or --mmc3-revision A); any other build gets revision B.
`ifndef NES_CART_MMC3_REVISION
`define NES_CART_MMC3_REVISION "B"
`endif

module nes_mapper4
#(
    parameter int PRG_BANKS  = `NES_CART_PRG_BANKS,
    parameter int ADDR_WIDTH = `NES_CART_PRG_ADDR_WIDTH,
    // IRQ counter revision, "A" or "B" (8-bit character, so every flow takes it).
    // When a clock finds the counter at 0 or a $C001 reload pending, it reloads
    // from the latch; a reload to 0 sets the IRQ on revision B every time (a
    // latch of 0 gives an IRQ on every clock), but on revision A only when the
    // reload was requested by $C001. Both set it when a decrement reaches 0.
    // mmc3_test_2: 5-MMC3 checks B, 6-MMC3_alt checks A.
    parameter logic [7:0] REVISION = `NES_CART_MMC3_REVISION
)(
    input  wire                    i_clk,
    input  wire                    i_rst_n,
    input  wire [14:0]             i_cpu_prg_adr,
    input  wire                    i_cpu_wr,
    input  wire [7:0]              i_cpu_wdat,
    input wire                    i_ppu_a12,
    output logic [7:0]             o_cpu_prg_rdat,
    output logic [4:0]             o_chr_bank0,
    output logic [4:0]             o_chr_bank1,
    output logic [7:0]             o_chr_bank0_2k,
    output logic [7:0]             o_chr_bank1_2k,
    output logic [7:0]             o_chr_bank2_1k,
    output logic [7:0]             o_chr_bank3_1k,
    output logic [7:0]             o_chr_bank4_1k,
    output logic [7:0]             o_chr_bank5_1k,
    output logic                   o_chr_2k_mode,
    output logic [1:0]             o_mirror_mode,
    output logic                   o_mapper4_active,
    output logic                   o_irq_n
    `NES_EXT_PRG_PORTS
);

    localparam int PRG_8K_BANKS = PRG_BANKS * 2;
    localparam int BANK_BITS = (ADDR_WIDTH > 13) ? (ADDR_WIDTH - 13) : 1;
    // Plain assignments truncate to BANK_BITS: XST 14.7 rejects the width-cast function
    // sv2v makes of BANK_BITS'(...) (a localparam in its parameter expression).
    localparam logic [BANK_BITS-1:0] BANK_MASK = PRG_8K_BANKS - 1;
    localparam logic [BANK_BITS-1:0] LAST_BANK = PRG_8K_BANKS - 1;
    localparam logic [BANK_BITS-1:0] SECOND_LAST_BANK = PRG_8K_BANKS - 2;

    logic [7:0] r_bank_select;
    logic [7:0] r_bank_data [0:7];
    logic r_prg_mode;
    logic r_chr_mode;
    logic r_mirror_mode;
    logic [7:0] r_irq_latch;
    logic [7:0] r_irq_counter;
    logic       r_irq_reload;
    logic       r_irq_enable;
    logic       r_irq_pending;
    logic       r_ppu_a12_q;
    logic [3:0] r_a12_low_count;
    logic [BANK_BITS-1:0] w_selected_bank;
    logic [BANK_BITS-1:0] w_bank;
    logic [ADDR_WIDTH-1:0] w_prg_adr;

    assign o_chr_bank0 = (r_chr_mode) ? r_bank_data[2][4:0] : r_bank_data[0][4:0];
    assign o_chr_bank1 = (r_chr_mode) ? r_bank_data[3][4:0] : r_bank_data[1][4:0];
    assign o_chr_bank0_2k = {r_bank_data[0][7:1], 1'b0};
    assign o_chr_bank1_2k = {r_bank_data[1][7:1], 1'b0};
    assign o_chr_bank2_1k = r_bank_data[2];
    assign o_chr_bank3_1k = r_bank_data[3];
    assign o_chr_bank4_1k = r_bank_data[4];
    assign o_chr_bank5_1k = r_bank_data[5];
    assign o_chr_2k_mode = r_chr_mode;
    assign o_mirror_mode = r_mirror_mode ? 2'b01 : 2'b00;
    assign o_mapper4_active = 1'b1;
    // The real MMC3 pulls /IRQ low as soon as the qualifying A12 rise clocks the
    // counter to zero; r_irq_pending only latches that at the next CPU edge. Drive
    // the line from the rise itself as well so the CPU can see the IRQ in the
    // cycle A12 rose (mmc3_test_2/4-scanline_timing checks this to the cycle),
    // unless a $E000 write disables and acknowledges it in that same cycle.
    wire w_a12_clock = i_ppu_a12 && !r_ppu_a12_q && (r_a12_low_count >= 4'd4);
    wire w_rev_a     = (REVISION == "A");
    // The clock reloads the counter (to the latch) rather than decrementing it.
    wire w_reloading = (r_irq_counter == 8'd0) || r_irq_reload;
    // The clock leaves the counter at 0 in a way that sets the IRQ.
    wire w_irq_zero  = w_reloading ? ((r_irq_latch == 8'd0) && (!w_rev_a || r_irq_reload))
                                   : (r_irq_counter == 8'd1);
    wire w_irq_now   = w_a12_clock && r_irq_enable && w_irq_zero &&
                       !(i_cpu_wr && (i_cpu_prg_adr[14:13] == 2'b11) && !i_cpu_prg_adr[0]);
    assign o_irq_n = ~(r_irq_pending || w_irq_now);

    // R6 and R7 read in continuous assignments: XST rejects a memory read inside a
    // combinational always block (Xst:902, the array in its sensitivity list).
    wire [BANK_BITS-1:0] w_bank_r6 = r_bank_data[6][BANK_BITS-1:0] & BANK_MASK;
    wire [BANK_BITS-1:0] w_bank_r7 = r_bank_data[7][BANK_BITS-1:0] & BANK_MASK;

    always_comb begin
        // The mapper input is the offset from CPU $8000. Its top two bits select
        // the four 8 KB MMC3 windows; the low 13 bits select a byte in that bank.
        case (i_cpu_prg_adr[14:13])
            2'b00: w_selected_bank = r_prg_mode ? SECOND_LAST_BANK : w_bank_r6;
            2'b01: w_selected_bank = w_bank_r7;
            2'b10: w_selected_bank = r_prg_mode ? w_bank_r6 : SECOND_LAST_BANK;
            default: w_selected_bank = LAST_BANK;
        endcase

        w_bank = w_selected_bank;
        w_prg_adr = {w_bank, i_cpu_prg_adr[12:0]};
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            r_bank_select <= 8'd0;
            r_prg_mode    <= 1'b0;
            r_chr_mode    <= 1'b0;
            r_mirror_mode <= 1'b0;
            r_irq_latch   <= 8'd0;
            r_irq_counter <= 8'd0;
            r_irq_reload  <= 1'b0;
            r_irq_enable  <= 1'b0;
            r_irq_pending <= 1'b0;
            r_ppu_a12_q   <= 1'b0;
            r_a12_low_count <= 4'd0;
            // Unrolled: XST 14.7 rejected this reset as a for loop (Xst:2634).
            r_bank_data[0] <= 8'd0;  r_bank_data[1] <= 8'd0;
            r_bank_data[2] <= 8'd0;  r_bank_data[3] <= 8'd0;
            r_bank_data[4] <= 8'd0;  r_bank_data[5] <= 8'd0;
            r_bank_data[6] <= 8'd0;  r_bank_data[7] <= 8'd0;
        end else begin
            if (!i_ppu_a12)
                r_a12_low_count <= (r_a12_low_count == 4'd15) ? 4'd15 : r_a12_low_count + 4'd1;
            else
                r_a12_low_count <= 4'd0;
            r_ppu_a12_q <= i_ppu_a12;
            // The MMC3 clocks on an A12 rise only after A12 has been low for more
            // than about three M2 (CPU) cycles (Mesen: more than 10 PPU dots). That
            // filters the 4-dot lows inside each 8-dot fetch group and the 9-dot
            // low from dot 337 to dot 4 when the background is at $1000, but still
            // counts PPUADDR toggles, which are at least two 4-cycle STAs apart.
            if (w_a12_clock) begin
                if (w_reloading)
                    r_irq_counter <= r_irq_latch;
                else
                    r_irq_counter <= r_irq_counter - 8'd1;
                if (w_irq_zero && r_irq_enable)
                    r_irq_pending <= 1'b1;
                r_irq_reload <= 1'b0;
            end

            if (i_cpu_wr) begin
            // Real MMC3: $8000-$9FFF selects the bank register; $A000-$BFFF writes the
            // selected register; $C000-$DFFF and $E000-$FFFF are the CHR/PRG mode control
            // windows. This decode is based on the 15-bit PRG address the cart wrapper
            // presents to the mapper.
            if (i_cpu_prg_adr[14:13] == 2'b00) begin
                // $8000-$9FFF: even selects a bank register, odd writes it.
                if (!i_cpu_prg_adr[0]) begin
                    r_bank_select <= i_cpu_wdat;
                    r_prg_mode    <= i_cpu_wdat[6];
                    r_chr_mode    <= i_cpu_wdat[7];
                end else begin
                    r_bank_data[r_bank_select[2:0]] <= i_cpu_wdat;
                end
            end else if (i_cpu_prg_adr[14:13] == 2'b01 && !i_cpu_prg_adr[0]) begin
                // $A000-$BFFF: even controls nametable mirroring.
                r_mirror_mode <= i_cpu_wdat[0];
            end else if (i_cpu_prg_adr[14:13] == 2'b10) begin
                // $C000-$DFFF: even writes the IRQ latch, odd requests reload.
                if (!i_cpu_prg_adr[0])
                    r_irq_latch <= i_cpu_wdat;
                else
                    r_irq_reload <= 1'b1;
            end else if (i_cpu_prg_adr[14:13] == 2'b11) begin
                // $E000-$FFFF: even disables and clears IRQ, odd enables it.
                if (!i_cpu_prg_adr[0]) begin
                    r_irq_enable  <= 1'b0;
                    r_irq_pending <= 1'b0;
                end else begin
                    r_irq_enable <= 1'b1;
                end
            end
            end
        end
    end

    nes_prg_banks #(
        .TOTAL_BYTES(PRG_BANKS * 16384),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_prg_banks (
        .i_clk   (i_clk),
        .i_rd_adr(w_prg_adr),
        .o_rdat  (o_cpu_prg_rdat) `NES_EXT_PRG_CONN);

endmodule
`default_nettype wire
