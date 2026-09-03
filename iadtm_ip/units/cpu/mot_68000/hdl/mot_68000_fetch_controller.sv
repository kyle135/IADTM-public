//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        mot_68000_fetch_controller.sv
//  Module:      mot_68000_fetch_controller
//  Description:
//      Gate 7 fetch-controller boundary. It couples the opcode-first fetch sequencer to
//      the decoder-provided instruction-family flags and EA extension count. Once the
//      opcode bus read completes, the control-length unit supplies the extension count
//      on the next clock phase; the fetch sequencer then completes the prefix and reports
//      the captured opcode, extension words, instruction length, and next PC.
//
//  Date:        2026-09-03
//---------------------------------------------------------------------------------------
`default_nettype none
module mot_68000_fetch_controller
(
    input  wire        i_clk,
    input  wire        i_rst_n,
    input  wire        i_start,
    input  wire [31:0] i_pc,
    input  wire [15:0] i_decoder_opcode,
    input  wire        i_is_bra,
    input  wire        i_is_bsr,
    input  wire        i_is_bcc,
    input  wire        i_is_dbcc,
    input  wire        i_is_jmp,
    input  wire        i_is_jsr,
    input  wire [1:0]  i_ea_ext_words,
    input  wire        i_branch_illegal,
    output wire        o_bus_req,
    output wire [23:0] o_bus_addr,
    input  wire        i_bus_done,
    input  wire        i_bus_error,
    input  wire [15:0] i_bus_rdata,
    output wire        o_busy,
    output wire        o_valid,
    output wire        o_opcode_valid,
    output wire        o_error,
    output wire [15:0] o_opcode,
    output wire [15:0] o_ext1,
    output wire [15:0] o_ext2,
    output wire [2:0]  o_instruction_words,
    output wire [31:0] o_next_pc,
    output wire        o_length_illegal
);

    wire [1:0] w_ext_words;
    wire [2:0] w_length_words;
    wire       w_length_illegal;
    wire       w_fetch_valid;
    wire       w_fetch_error;
    wire [15:0] w_fetch_opcode;
    wire [15:0] w_fetch_ext1;
    wire [15:0] w_fetch_ext2;
    wire [2:0]  w_fetch_instruction_words;
    wire [31:0] w_fetch_next_pc;

    mot_68000_control_length_unit u_control_length (
        .i_opcode            ( i_decoder_opcode ),
        .i_is_bra            ( i_is_bra          ),
        .i_is_bsr            ( i_is_bsr          ),
        .i_is_bcc            ( i_is_bcc          ),
        .i_is_dbcc           ( i_is_dbcc         ),
        .i_is_jmp            ( i_is_jmp          ),
        .i_is_jsr            ( i_is_jsr          ),
        .i_branch_illegal    ( i_branch_illegal  ),
        .i_ea_ext_words      ( i_ea_ext_words    ),
        .o_ext_words         ( w_ext_words       ),
        .o_instruction_words ( w_length_words    ),
        .o_illegal           ( w_length_illegal  )
    );

    mot_68000_fetch_sequencer u_fetch (
        .i_clk               ( i_clk              ),
        .i_rst_n             ( i_rst_n            ),
        .i_start             ( i_start            ),
        .i_pc                ( i_pc               ),
        .i_ext_words         ( w_ext_words        ),
        .i_ext_words_valid   ( o_opcode_valid     ),
        .o_bus_req           ( o_bus_req           ),
        .o_bus_addr          ( o_bus_addr          ),
        .i_bus_done          ( i_bus_done          ),
        .i_bus_error         ( i_bus_error         ),
        .i_bus_rdata         ( i_bus_rdata         ),
        .o_busy              ( o_busy              ),
        .o_valid             ( w_fetch_valid       ),
        .o_opcode_valid      ( o_opcode_valid      ),
        .o_error             ( w_fetch_error       ),
        .o_opcode            ( w_fetch_opcode      ),
        .o_ext1              ( w_fetch_ext1        ),
        .o_ext2              ( w_fetch_ext2        ),
        .o_instruction_words ( w_fetch_instruction_words ),
        .o_next_pc           ( w_fetch_next_pc     )
    );

    assign o_length_illegal = w_length_illegal;
    mot_68000_instruction_prefix u_prefix (
        .i_clk               ( i_clk                    ),
        .i_rst_n             ( i_rst_n                  ),
        .i_valid             ( w_fetch_valid            ),
        .i_error             ( w_fetch_error             ),
        .i_opcode            ( w_fetch_opcode            ),
        .i_ext1              ( w_fetch_ext1              ),
        .i_ext2              ( w_fetch_ext2              ),
        .i_instruction_words ( w_fetch_instruction_words ),
        .i_next_pc           ( w_fetch_next_pc           ),
        .o_valid             ( o_valid                   ),
        .o_error             ( o_error                   ),
        .o_opcode            ( o_opcode                  ),
        .o_ext1              ( o_ext1                    ),
        .o_ext2              ( o_ext2                    ),
        .o_instruction_words ( o_instruction_words       ),
        .o_next_pc           ( o_next_pc                 )
    );

endmodule : mot_68000_fetch_controller
`default_nettype wire
