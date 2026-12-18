//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        tg16_arcade.sv
//  Module:      tg16_arcade
//  Description:
//      The Arcade Card (FEAT-050): 2 MB of RAM the CPU reaches only through four ports,
//      a 32-bit shift/rotate register and an ID. This module holds the registers and
//      gives each data access its RAM address; the RAM itself is outside (tg16_system:
//      block RAM in simulation, or the external cartridge bus).
//
//      I/O, bank $FF, $1A00-$1AFF (i_io), A7:A0 on i_adr:
//        $1Ax0, $1Ax1   port x's data (x = 0-3): a byte of the RAM
//        $1Ax2-$1Ax4    base, 24 bits, low byte first
//        $1Ax5-$1Ax6    offset, 16 bits
//        $1Ax7-$1Ax8    increment, 16 bits
//        $1Ax9          control: bit 0 auto-increment, 1 add the offset to the address,
//                       2 increment signed, 3 offset signed, 4 increment the base (1) or
//                       the offset (0), 6:5 when a write adds the offset to the base
//                       (01: offset low byte, 10: offset high byte, 11: $1AxA), 7 port
//                       size (kept, no effect: VERIFY)
//        $1AxA          write: add the offset to the base
//        $1AE0-$1AE3    the 32-bit register, low byte first
//        $1AE4          write: shift it by bits 3:0 (signed: left if positive, right,
//                       zero-filled, if negative)
//        $1AE5          write: rotate it the same way
//        $1AFE, $1AFF   version $10, ID $51 (the System Card looks for $51)
//      Anything else reads $FF. Banks $40-$43 (i_bank) are ports 0-3's data at every
//      address in the bank.
//
//      A data access: the RAM address is base + offset (if bit 1; offset sign-extended
//      if bit 3), the low 21 bits. At the clock the CPU ends the cycle (i_end), with
//      auto-increment on, the increment (sign-extended if bit 2) is added to the base or
//      to the offset. Registers change only at i_end, so the address holds through the
//      cycle. Reset clears every register.
//
//      Sources: the register table in the "Otaku no PCE" crib sheet (as copied in
//      ChibiAkumas' HuC6280 page) and Bonknuts' description of the card; neither gives
//      every rule. The choices marked VERIFY in doc/TG16_GATES.md (Arcade Card phases) are
//      to be settled by the user's Arcade Card games.
//  Date:        2026-12-18
//---------------------------------------------------------------------------------------
`default_nettype none
module tg16_arcade
(   //------------------------------------------//---------------------------------------
    // Clock and reset                          // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_clk,                // Master clock
    input  wire           i_rst_n,              // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // CPU side                                 // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_io,                 // The address is $FF:$1A00-$1AFF
    input  wire           i_bank,               // The address is in banks $40-$43
    input  wire  [7:0]    i_adr,                // A7:A0 (I/O)
    input  wire  [1:0]    i_bank_port,          // A14:A13 (banks $40-$43: the port)
    input  wire           i_wr,                 // The cycle is a write
    input  wire  [7:0]    i_wdat,               // Write data
    input  wire           i_end,                // The CPU ends a cycle at this clock
    output logic [7:0]    o_rdat,               // Register read data (not a data port)
    //------------------------------------------//---------------------------------------
    // RAM side                                 // Descriptions
    //------------------------------------------//---------------------------------------
    output logic          o_mem,                // This cycle is a data port: the RAM
    output logic [20:0]   o_mem_adr             // Its byte address
);

    localparam logic [7:0] VERSION = 8'h10, ID = 8'h51;

    logic [23:0] r_base [4];
    logic [15:0] r_ofs  [4];
    logic [15:0] r_inc  [4];
    logic [7:0]  r_ctl  [4];
    logic [31:0] r_work;
    logic [7:0]  r_shift, r_rotate;

    wire        w_port_io = i_io && (i_adr[7:6] == 2'b00);   // $1A00-$1A3F
    wire [1:0]  w_port    = i_bank ? i_bank_port : i_adr[5:4];
    wire        w_data    = i_bank || (w_port_io && (i_adr[3:1] == 3'b000));

    function automatic logic [23:0] f_ofs24(input logic [15:0] ofs, input logic sgn);
        return sgn ? {{8{ofs[15]}}, ofs} : {8'h00, ofs};
    endfunction

    // The data address of each port
    logic [23:0] w_eff [4];
    always_comb
        for (int p = 0; p < 4; p++)
            w_eff[p] = r_base[p] + (r_ctl[p][1] ? f_ofs24(r_ofs[p], r_ctl[p][3]) : 24'h0);

    assign o_mem     = w_data;
    assign o_mem_adr = w_eff[w_port][20:0];

    // Shift and rotate by a signed 4-bit count
    function automatic logic [31:0] f_shift(input logic [31:0] v, input logic [3:0] n);
        return n[3] ? (v >> (5'd16 - {1'b0, n})) : (v << n);
    endfunction
    function automatic logic [31:0] f_rotate(input logic [31:0] v, input logic [3:0] n);
        logic [4:0] k;
        k = n[3] ? (5'd16 - {1'b0, n}) : {1'b0, n};
        return n[3] ? ((v >> k) | (v << (6'd32 - k))) : ((v << k) | (v >> (6'd32 - k)));
    endfunction

    // Register reads
    always_comb begin
        o_rdat = 8'hFF;
        if (w_port_io)
            case (i_adr[3:0])
                4'h2: o_rdat = r_base[w_port][7:0];
                4'h3: o_rdat = r_base[w_port][15:8];
                4'h4: o_rdat = r_base[w_port][23:16];
                4'h5: o_rdat = r_ofs[w_port][7:0];
                4'h6: o_rdat = r_ofs[w_port][15:8];
                4'h7: o_rdat = r_inc[w_port][7:0];
                4'h8: o_rdat = r_inc[w_port][15:8];
                4'h9: o_rdat = r_ctl[w_port];
                default: o_rdat = 8'hFF;
            endcase
        else if (i_io)
            case (i_adr)
                8'hE0: o_rdat = r_work[7:0];
                8'hE1: o_rdat = r_work[15:8];
                8'hE2: o_rdat = r_work[23:16];
                8'hE3: o_rdat = r_work[31:24];
                8'hE4: o_rdat = r_shift;
                8'hE5: o_rdat = r_rotate;
                8'hFE: o_rdat = VERSION;
                8'hFF: o_rdat = ID;
                default: o_rdat = 8'hFF;
            endcase
    end

    always_ff @(posedge i_clk) begin
        if (!i_rst_n) begin
            for (int p = 0; p < 4; p++) begin
                r_base[p] <= '0; r_ofs[p] <= '0; r_inc[p] <= '0; r_ctl[p] <= '0;
            end
            r_work <= '0; r_shift <= '0; r_rotate <= '0;
        end
        else if (i_end) begin
            if (w_data) begin
                // A data access: step the port
                if (r_ctl[w_port][0]) begin
                    if (r_ctl[w_port][4])
                        r_base[w_port] <= r_base[w_port] + f_ofs24(r_inc[w_port], r_ctl[w_port][2]);
                    else
                        r_ofs[w_port] <= r_ofs[w_port] + r_inc[w_port];
                end
            end
            else if (w_port_io && i_wr) begin
                case (i_adr[3:0])
                    4'h2: r_base[w_port][7:0]   <= i_wdat;
                    4'h3: r_base[w_port][15:8]  <= i_wdat;
                    4'h4: r_base[w_port][23:16] <= i_wdat;
                    4'h5: begin
                        r_ofs[w_port][7:0] <= i_wdat;
                        if (r_ctl[w_port][6:5] == 2'b01)
                            r_base[w_port] <= r_base[w_port] +
                                f_ofs24({r_ofs[w_port][15:8], i_wdat}, r_ctl[w_port][3]);
                    end
                    4'h6: begin
                        r_ofs[w_port][15:8] <= i_wdat;
                        if (r_ctl[w_port][6:5] == 2'b10)
                            r_base[w_port] <= r_base[w_port] +
                                f_ofs24({i_wdat, r_ofs[w_port][7:0]}, r_ctl[w_port][3]);
                    end
                    4'h7: r_inc[w_port][7:0]  <= i_wdat;
                    4'h8: r_inc[w_port][15:8] <= i_wdat;
                    4'h9: r_ctl[w_port]       <= i_wdat;
                    4'hA: r_base[w_port] <= r_base[w_port] +
                                            f_ofs24(r_ofs[w_port], r_ctl[w_port][3]);
                    default: ;
                endcase
            end
            else if (i_io && i_wr) begin
                case (i_adr)
                    8'hE0: r_work[7:0]   <= i_wdat;
                    8'hE1: r_work[15:8]  <= i_wdat;
                    8'hE2: r_work[23:16] <= i_wdat;
                    8'hE3: r_work[31:24] <= i_wdat;
                    8'hE4: begin r_shift  <= i_wdat; r_work <= f_shift (r_work, i_wdat[3:0]); end
                    8'hE5: begin r_rotate <= i_wdat; r_work <= f_rotate(r_work, i_wdat[3:0]); end
                    default: ;
                endcase
            end
        end
    end

endmodule : tg16_arcade
`default_nettype wire
