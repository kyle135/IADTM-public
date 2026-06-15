//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        z80_bus_interface.sv
//  Module:      z80_bus_interface
//  Description:
//      Maps control state to external Z80 bus pins.
//---------------------------------------------------------------------------------------
`default_nettype none
module z80_bus_interface (
    input  wire [3:0]  i_state,
    input  wire [4:0]  i_exec,
    input  wire [15:0] i_pc,
    input  wire [15:0] i_hl,
    input  wire [7:0]  i_a,
    input  wire [7:0]  i_op_lo,
    input  wire [7:0]  i_dat,
    input  wire        i_busrq_request,
    output logic [7:0]  o_dat,
    output logic [15:0] o_adr,
    output logic        o_m1_n,
    output logic        o_mreq_n,
    output logic        o_iorq_n,
    output logic        o_rd_n,
    output logic        o_wr_n,
    output logic        o_rfsh_n,
    output logic        o_halt_n,
    output logic        o_busak_n
);

    localparam logic [3:0] S_FETCH     = 4'd0;
    localparam logic [3:0] S_PREFIX    = 4'd1;
    localparam logic [3:0] S_MEM_RD    = 4'd4;
    localparam logic [3:0] S_MEM_WR    = 4'd5;
    localparam logic [3:0] S_IO_RD     = 4'd6;
    localparam logic [3:0] S_IO_WR     = 4'd7;
    localparam logic [3:0] S_HALT      = 4'd8;
    localparam logic [3:0] S_OP_FETCH1 = 4'd9;
    localparam logic [3:0] S_OP_FETCH2 = 4'd10;

    localparam logic [4:0] X_LD_A_MEM_HL = 5'd14;
    localparam logic [4:0] X_LD_MEM_HL_A = 5'd15;
    localparam logic [4:0] X_LD_MEM_HL_IMM8 = 5'd22;

    always @* begin
        o_dat = 8'h00;
        o_adr = i_pc;
        o_m1_n = 1'b1;
        o_mreq_n = 1'b1;
        o_iorq_n = 1'b1;
        o_rd_n = 1'b1;
        o_wr_n = 1'b1;
        o_rfsh_n = 1'b1;
        o_halt_n = 1'b1;
        o_busak_n = 1'b1;

        if (i_busrq_request) begin
            o_busak_n = 1'b0;
            o_adr = 16'h0000;
        end else begin
            unique case (i_state)
                S_FETCH, S_PREFIX: begin
                    o_m1_n = 1'b0;
                    o_mreq_n = 1'b0;
                    o_rd_n = 1'b0;
                    o_rfsh_n = 1'b0;
                    o_adr = i_pc;
                end

                S_OP_FETCH1, S_OP_FETCH2: begin
                    o_mreq_n = 1'b0;
                    o_rd_n = 1'b0;
                    o_adr = i_pc;
                end

                S_MEM_RD: begin
                    o_mreq_n = 1'b0;
                    o_rd_n = 1'b0;
                    o_adr = (i_exec == X_LD_A_MEM_HL) ? i_hl : i_pc;
                end

                S_MEM_WR: begin
                    o_mreq_n = 1'b0;
                    o_wr_n = 1'b0;
                    o_adr = ((i_exec == X_LD_MEM_HL_A) || (i_exec == X_LD_MEM_HL_IMM8)) ? i_hl : i_pc;
                    o_dat = (i_exec == X_LD_MEM_HL_A) ? i_a
                            : (i_exec == X_LD_MEM_HL_IMM8) ? i_op_lo
                            : i_dat;
                end

                S_IO_RD: begin
                    o_iorq_n = 1'b0;
                    o_rd_n = 1'b0;
                    o_adr = i_pc;
                end

                S_IO_WR: begin
                    o_iorq_n = 1'b0;
                    o_wr_n = 1'b0;
                    o_adr = i_pc;
                    o_dat = i_dat;
                end

                S_HALT: begin
                    o_halt_n = 1'b0;
                    o_adr = i_pc;
                end

                default: begin
                end
            endcase
        end
    end

endmodule : z80_bus_interface
`default_nettype wire
