//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        ml505_pcie_tlp.sv
//  Module:      ml505_pcie_tlp
//  Description:
//      Target-only TLP engine for the Endpoint Block Plus's 64-bit TRN interface
//      (i_trn_clk, 62.5 MHz on the ML505's x1 link). It makes the three memory BARs
//      windows onto the board's physical address map:
//
//        BAR0   (64 KB)          -> 0x1000_0000  APB peripherals, both mailboxes
//        BAR1   (1 MB)           -> 0x0000_0000  ZBT SRAM (its top 64 KB is the
//                                                CPU's .data, .bss and stack)
//        BAR2/3 (256 MB, 64-bit) -> 0x2000_0000  all of the DDR2
//
//      One TLP at a time: the whole request is received (up to 32 data DW, the
//      128-byte max payload), then each DW is one access, or several for sparse byte
//      enables, through o_req/i_ack (a single transfer on the system bus, crossed to
//      its clock by ml505_pcie), and a read is answered with one CplD. Reads of more
//      than 32 DW and other non-posted requests (I/O, locked reads) get an Unsupported
//      Request completion; messages, stray completions and other posted requests are
//      dropped. The receive side is held (o_trn_rdst_rdy_n high) while a TLP is being
//      worked on.
//
//      TRN payload DWs carry byte 0 (the lowest address) in bits 31:24; the bus is
//      little-endian with byte 0 in 7:0, so every payload DW is byte-swapped. Header
//      DWs are used as they arrive.
//
//  Date:        2026-11-27
//---------------------------------------------------------------------------------------
`default_nettype none
module ml505_pcie_tlp
(   //------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire           i_trn_clk,            // 62.5 MHz from the endpoint
    input  wire           i_trn_rst_n,          // Endpoint reset (active low, synchronous)
    input  wire           i_trn_lnk_up_n,       // Link up (active low)
    //------------------------------------------//---------------------------------------
    // TRN receive                              // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [63:0]    i_trn_rd,             // Data, first DW in 63:32
    input  wire [7:0]     i_trn_rrem_n,         // 0x00 both DWs valid, 0x0F only 63:32
    input  wire           i_trn_rsof_n,         // Start of TLP
    input  wire           i_trn_reof_n,         // End of TLP
    input  wire           i_trn_rsrc_rdy_n,     // Beat valid
    input  wire           i_trn_rsrc_dsc_n,     // Source discontinue
    input  wire [6:0]     i_trn_rbar_hit_n,     // BAR hit (active low)
    output logic          o_trn_rdst_rdy_n,     // We accept a beat
    //------------------------------------------//---------------------------------------
    // TRN transmit                             // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [63:0]   o_trn_td,             // Data, first DW in 63:32
    output logic [7:0]    o_trn_trem_n,         // 0x00 both DWs, 0x0F only 63:32
    output logic          o_trn_tsof_n,         // Start of TLP
    output logic          o_trn_teof_n,         // End of TLP
    output logic          o_trn_tsrc_rdy_n,     // Beat valid
    input  wire           i_trn_tdst_rdy_n,     // Endpoint accepts the beat
    input  wire           i_trn_tdst_dsc_n,     // Endpoint discontinued the TLP
    //------------------------------------------//---------------------------------------
    // Configuration                            // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire [7:0]     i_cfg_bus_number,     // Our bus number
    input  wire [4:0]     i_cfg_device_number,  // ... device
    input  wire [2:0]     i_cfg_function_number, // ... function
    //------------------------------------------//---------------------------------------
    // Bus access (TRN domain; ml505_pcie       // crosses it to the system clock)
    //------------------------------------------//---------------------------------------
    output logic          o_req,                // Level: an access is wanted
    output logic [31:0]   o_adr,                // Physical byte address
    output logic          o_wr,                 // 1 = write
    output logic [2:0]    o_size,               // 0 byte, 1 halfword, 2 word
    output logic [31:0]   o_wdata,              // Write data, little-endian lanes
    input  wire           i_ack,                // One-cycle pulse: access done
    input  wire [31:0]    i_rdata,              // Read data (word), valid with i_ack
    //------------------------------------------//---------------------------------------
    // Status                                   // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [15:0]   o_wr_count,           // Memory writes handled (wraps)
    output logic [15:0]   o_rd_count,           // Memory reads completed (wraps)
    output logic [15:0]   o_ur_count,           // UR completions sent (wraps)
    output logic [15:0]   o_drop_count          // TLPs dropped (wraps)
);
    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam int         MAX_DW    = 32;      // Payload / read limit (128 bytes)
    localparam logic [4:0] TYPE_MEM  = 5'b00000; // TLP type: memory read / write
    localparam logic [4:0] TYPE_CPL  = 5'b01010; // TLP type: completion
    localparam logic [2:0] CPL_SC    = 3'b000;  // Completion status: successful
    localparam logic [2:0] CPL_UR    = 3'b001;  // Completion status: unsupported request
    localparam logic [7:0] REM_BOTH  = 8'h00;   // trn_rem_n: both DWs valid
    localparam logic [7:0] REM_UPPER = 8'h0F;   // trn_rem_n: only 63:32 valid
    localparam logic [2:0] SIZE_BYTE = 3'd0;    // HSIZE encodings
    localparam logic [2:0] SIZE_HALF = 3'd1;
    localparam logic [2:0] SIZE_WORD = 3'd2;

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum logic [3:0] {                  // Engine state
        S_IDLE   = 4'd0,                        // Waiting for a TLP
        S_HDR2   = 4'd1,                        // Second header beat
        S_DATA   = 4'd2,                        // Payload beats
        S_DECODE = 4'd3,                        // Choose what to do with it
        S_ACC    = 4'd4,                        // Start a bus access
        S_WAIT   = 4'd5,                        // Wait for it
        S_NEXT   = 4'd6,                        // Next DW, or finish
        S_TX     = 4'd7                         // Send the completion
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered signals (flip-flop outputs)
    state_t        r_state;                     // Engine state
    logic [1:0]    r_fmt;                       // Request Fmt: [1] data, [0] 4-DW header
    logic [4:0]    r_type;                      // ... Type
    logic [2:0]    r_tc;                        // ... traffic class
    logic [1:0]    r_attr;                      // ... attributes
    logic [9:0]    r_len;                       // ... length in DW (0 = 1024)
    logic [15:0]   r_req_id;                    // ... requester ID
    logic [7:0]    r_tag;                       // ... tag
    logic [3:0]    r_last_be;                   // ... last DW byte enables
    logic [3:0]    r_first_be;                  // ... first DW byte enables
    logic [6:0]    r_bar;                       // ... BAR hit (active high)
    logic [31:0]   r_adr;                       // ... address (low 32 bits)
    logic [31:0]   r_buf [0:MAX_DW-1];          // Payload / read data, one DW each
    logic [5:0]    r_wcnt;                      // Payload DWs received
    logic [5:0]    r_i;                         // DW being accessed
    logic [3:0]    r_mask;                      // Bytes of DW r_i still to access
    logic          r_is_wr;                     // The request is a memory write
    logic          r_is_rd;                     // ... a memory read we serve
    logic          r_ur;                        // The completion is an UR
    logic [5:0]    r_tbeat;                     // Completion beat being sent
    logic [5:0]    r_tbeats;                    // Beats in the completion

    // Combinational signals
    logic          c_beat;                      // A receive beat moves this cycle
    logic [5:0]    c_len_dw;                    // Request length if served, else 0
    logic [31:0]   c_base;                      // Physical address of DW 0
    logic [11:0]   c_bytes;                     // Completion byte count
    logic [1:0]    c_lo;                        // First enabled byte (lower address)
    logic [15:0]   c_cpl_id;                    // Completer ID
    logic [31:0]   c_h0;                        // Completion header DW 0
    logic [31:0]   c_h1;                        // ... DW 1
    logic [31:0]   c_h2;                        // ... DW 2
    logic [1:0]    c_off;                       // Next access: byte offset in DW r_i
    logic [2:0]    c_size;                      // ... size
    logic [3:0]    c_used;                      // ... bytes it covers

    // Byte-swap a payload DW between TRN order and the bus's little-endian lanes.
    function automatic logic [31:0] swap32(input logic [31:0] v);
        swap32 = {v[7:0], v[15:8], v[23:16], v[31:24]};
    endfunction

    // Byte enables of DW i of an n-DW request.
    function automatic logic [3:0] dw_be(input logic [5:0] i, input logic [5:0] n,
                                         input logic [3:0] fbe, input logic [3:0] lbe);
        if (n == 6'd1)          dw_be = fbe;
        else if (i == 6'd0)     dw_be = fbe;
        else if (i == n - 6'd1) dw_be = lbe;
        else                    dw_be = 4'hF;
    endfunction

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_beat   = !i_trn_rsrc_rdy_n && !o_trn_rdst_rdy_n;
    assign c_len_dw = (r_len > MAX_DW || r_len == 10'd0) ? 6'd0 : r_len[5:0];
    assign c_cpl_id = {i_cfg_bus_number, i_cfg_device_number, i_cfg_function_number};
    assign c_h0     = r_ur ? {1'b0, 2'b00, TYPE_CPL, 1'b0, r_tc, 4'b0, 1'b0, 1'b0, r_attr,
                              2'b00, 10'd0}
                           : {1'b0, 2'b10, TYPE_CPL, 1'b0, r_tc, 4'b0, 1'b0, 1'b0, r_attr,
                              2'b00, r_len};
    assign c_h1     = {c_cpl_id, r_ur ? CPL_UR : CPL_SC, 1'b0, r_ur ? 12'd4 : c_bytes};
    assign c_h2     = {r_req_id, r_tag, 1'b0, r_ur ? 7'd0 : {r_adr[6:2], c_lo}};

    // BAR window: physical base plus the offset inside the BAR.
    always_comb begin : BAR_WINDOW
        if (r_bar[0])      c_base = {16'h1000, r_adr[15:2], 2'b00};
        else if (r_bar[1]) c_base = {12'h000,  r_adr[19:2], 2'b00};
        else               c_base = {4'h2,     r_adr[27:2], 2'b00};
    end : BAR_WINDOW

    // Completion byte count and lower address (PCIe base spec 2.3.1.1).
    always_comb begin : BYTE_COUNT
        casez (r_first_be)
            4'b???1: c_lo = 2'd0;
            4'b??10: c_lo = 2'd1;
            4'b?100: c_lo = 2'd2;
            4'b1000: c_lo = 2'd3;
            default: c_lo = 2'd0;
        endcase
        if (r_len == 10'd1) begin
            casez (r_first_be)
                4'b1??1:                   c_bytes = 12'd4;
                4'b01?1:                   c_bytes = 12'd3;
                4'b1?10:                   c_bytes = 12'd3;
                4'b0011, 4'b0110, 4'b1100: c_bytes = 12'd2;
                default:                   c_bytes = 12'd1;
            endcase
        end
        else begin
            c_bytes = {r_len, 2'b00} - {10'd0, c_lo};
            casez (r_last_be)
                4'b1???: c_bytes = c_bytes;
                4'b01??: c_bytes = c_bytes - 12'd1;
                4'b001?: c_bytes = c_bytes - 12'd2;
                default: c_bytes = c_bytes - 12'd3;
            endcase
        end
    end : BYTE_COUNT

    // The next access for DW r_i: a word when all four bytes are wanted (always for a
    // read), a halfword for an aligned pair, otherwise the lowest wanted byte.
    always_comb begin : NEXT_ACCESS
        if (r_is_rd || r_mask == 4'hF) begin c_off = 2'd0; c_size = SIZE_WORD; c_used = 4'hF; end
        else if (r_mask[1:0] == 2'b11)  begin c_off = 2'd0; c_size = SIZE_HALF; c_used = 4'h3; end
        else if (r_mask[3:2] == 2'b11)  begin c_off = 2'd2; c_size = SIZE_HALF; c_used = 4'hC; end
        else if (r_mask[0])             begin c_off = 2'd0; c_size = SIZE_BYTE; c_used = 4'h1; end
        else if (r_mask[1])             begin c_off = 2'd1; c_size = SIZE_BYTE; c_used = 4'h2; end
        else if (r_mask[2])             begin c_off = 2'd2; c_size = SIZE_BYTE; c_used = 4'h4; end
        else                            begin c_off = 2'd3; c_size = SIZE_BYTE; c_used = 4'h8; end
    end : NEXT_ACCESS

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    // Payload / read-data buffer. No reset: it is written before it is read, and
    // leaving the reset out lets it be a RAM.
    always_ff @(posedge i_trn_clk) begin : PAYLOAD_BUFFER
        if (r_state == S_HDR2 && c_beat && !r_fmt[0] && r_fmt[1])
            r_buf[0] <= swap32(i_trn_rd[31:0]);                      // 3-DW write: DW 0
        else if (r_state == S_DATA && c_beat) begin
            if (r_wcnt < MAX_DW)        r_buf[r_wcnt]        <= swap32(i_trn_rd[63:32]);
            if (r_wcnt + 6'd1 < MAX_DW) r_buf[r_wcnt + 6'd1] <= swap32(i_trn_rd[31:0]);
        end
        else if (r_state == S_WAIT && i_ack && r_is_rd)
            r_buf[r_i] <= i_rdata;
    end : PAYLOAD_BUFFER

    always_ff @(posedge i_trn_clk) begin : ENGINE
        if (!i_trn_rst_n) begin
            r_state          <= S_IDLE;
            o_trn_rdst_rdy_n <= 1'b1;
            o_trn_tsrc_rdy_n <= 1'b1;
            o_trn_tsof_n     <= 1'b1;
            o_trn_teof_n     <= 1'b1;
            o_trn_td         <= '0;
            o_trn_trem_n     <= REM_BOTH;
            o_req            <= 1'b0;
            o_adr            <= '0;
            o_wr             <= 1'b0;
            o_size           <= SIZE_WORD;
            o_wdata          <= '0;
            o_wr_count       <= '0;
            o_rd_count       <= '0;
            o_ur_count       <= '0;
            o_drop_count     <= '0;
            r_fmt            <= '0;
            r_type           <= '0;
            r_tc             <= '0;
            r_attr           <= '0;
            r_len            <= '0;
            r_req_id         <= '0;
            r_tag            <= '0;
            r_last_be        <= '0;
            r_first_be       <= '0;
            r_bar            <= '0;
            r_adr            <= '0;
            r_wcnt           <= '0;
            r_i              <= '0;
            r_mask           <= '0;
            r_is_wr          <= 1'b0;
            r_is_rd          <= 1'b0;
            r_ur             <= 1'b0;
            r_tbeat          <= '0;
            r_tbeats         <= '0;
        end
        else begin
            case (r_state)
                S_IDLE: begin
                    o_trn_rdst_rdy_n <= i_trn_lnk_up_n;
                    if (c_beat && !i_trn_rsof_n) begin
                        // DW 0: Fmt, Type, TC, Attr, Length; DW 1: requester, tag, BEs
                        r_fmt      <= i_trn_rd[62:61];
                        r_type     <= i_trn_rd[60:56];
                        r_tc       <= i_trn_rd[54:52];
                        r_attr     <= i_trn_rd[45:44];
                        r_len      <= i_trn_rd[41:32];
                        r_req_id   <= i_trn_rd[31:16];
                        r_tag      <= i_trn_rd[15:8];
                        r_last_be  <= i_trn_rd[7:4];
                        r_first_be <= i_trn_rd[3:0];
                        r_bar      <= ~i_trn_rbar_hit_n;
                        r_wcnt     <= '0;
                        r_state    <= i_trn_reof_n ? S_HDR2 : S_DECODE;
                    end
                end
                S_HDR2: if (c_beat) begin
                    // 3-DW header: DW 2 is the address and 31:0 the first payload DW;
                    // 4-DW header: 63:32 is the address's upper half.
                    r_adr <= r_fmt[0] ? i_trn_rd[31:0] : i_trn_rd[63:32];
                    if (!r_fmt[0] && r_fmt[1]) r_wcnt <= 6'd1;
                    if (!i_trn_reof_n) begin
                        o_trn_rdst_rdy_n <= 1'b1;
                        r_state          <= S_DECODE;
                    end
                    else
                        r_state <= S_DATA;
                end
                S_DATA: if (c_beat) begin
                    r_wcnt <= (r_wcnt >= MAX_DW - 1) ? MAX_DW[5:0] : r_wcnt + 6'd2;
                    if (!i_trn_reof_n) begin
                        o_trn_rdst_rdy_n <= 1'b1;
                        r_state          <= S_DECODE;
                    end
                end
                S_DECODE: begin
                    o_trn_rdst_rdy_n <= 1'b1;
                    r_i              <= '0;
                    r_is_wr          <= (r_type == TYPE_MEM) &&  r_fmt[1];
                    r_is_rd          <= (r_type == TYPE_MEM) && !r_fmt[1] && c_len_dw != 6'd0;
                    r_ur             <= 1'b0;
                    if (i_trn_rsrc_dsc_n == 1'b0)
                        r_state <= S_IDLE;                          // discontinued
                    else if (r_type[4:1] == TYPE_CPL[4:1]) begin    // a completion: we
                        o_drop_count <= o_drop_count + 16'd1;       // never send requests
                        r_state      <= S_IDLE;
                    end
                    else if (r_type == TYPE_MEM && r_fmt[1]) begin  // MWr
                        if (c_len_dw == 6'd0) begin
                            o_drop_count <= o_drop_count + 16'd1;
                            r_state      <= S_IDLE;
                        end
                        else begin
                            r_mask  <= dw_be(6'd0, c_len_dw, r_first_be, r_last_be);
                            r_state <= S_ACC;
                        end
                    end
                    else if (r_type == TYPE_MEM && c_len_dw != 6'd0) begin // MRd
                        r_mask  <= 4'hF;
                        r_state <= S_ACC;
                    end
                    else if (!r_fmt[1] || r_type[4:3] != 2'b10) begin
                        // Non-posted we do not serve (I/O, locked, too long): UR.
                        // Messages (type 10rrr) are posted and fall through below.
                        if (r_type[4:3] == 2'b10) begin
                            o_drop_count <= o_drop_count + 16'd1;
                            r_state      <= S_IDLE;
                        end
                        else begin
                            r_ur     <= 1'b1;
                            r_tbeat  <= '0;
                            r_tbeats <= 6'd2;
                            r_state  <= S_TX;
                        end
                    end
                    else begin
                        o_drop_count <= o_drop_count + 16'd1;
                        r_state      <= S_IDLE;
                    end
                end
                S_ACC: begin
                    if (r_mask == 4'h0) r_state <= S_NEXT;          // nothing in this DW
                    else begin
                        o_req   <= 1'b1;
                        o_wr    <= r_is_wr;
                        o_adr   <= c_base + {r_i, 2'b00} + {30'd0, c_off};
                        o_size  <= c_size;
                        o_wdata <= r_buf[r_i];
                        r_mask  <= r_mask & ~c_used;
                        r_state <= S_WAIT;
                    end
                end
                S_WAIT: if (i_ack) begin
                    o_req   <= 1'b0;
                    r_state <= (r_mask == 4'h0) ? S_NEXT : S_ACC;
                end
                S_NEXT: begin
                    if (r_i + 6'd1 < c_len_dw) begin
                        r_i     <= r_i + 6'd1;
                        r_mask  <= r_is_rd ? 4'hF
                                           : dw_be(r_i + 6'd1, c_len_dw, r_first_be, r_last_be);
                        r_state <= S_ACC;
                    end
                    else if (r_is_rd) begin
                        r_tbeat  <= '0;
                        r_tbeats <= (c_len_dw + 6'd4) >> 1;         // ceil((3 + n) / 2)
                        r_state  <= S_TX;
                    end
                    else begin
                        o_wr_count <= o_wr_count + 16'd1;
                        r_state    <= S_IDLE;
                    end
                end
                S_TX: begin
                    // Present beat r_tbeat; advance when the endpoint takes it.
                    if (o_trn_tsrc_rdy_n || !i_trn_tdst_rdy_n) begin
                        if (!o_trn_tsrc_rdy_n && !o_trn_teof_n) begin  // last beat taken
                            o_trn_tsrc_rdy_n <= 1'b1;
                            o_trn_tsof_n     <= 1'b1;
                            o_trn_teof_n     <= 1'b1;
                            if (r_ur) o_ur_count <= o_ur_count + 16'd1;
                            else      o_rd_count <= o_rd_count + 16'd1;
                            r_state <= S_IDLE;
                        end
                        else begin
                            o_trn_tsrc_rdy_n <= 1'b0;
                            o_trn_tsof_n     <= !(r_tbeat == 6'd0);
                            o_trn_teof_n     <= !(r_tbeat == r_tbeats - 6'd1);
                            if (r_tbeat == 6'd0)
                                o_trn_td <= {c_h0, c_h1};
                            else if (r_tbeat == 6'd1)
                                o_trn_td <= {c_h2, r_ur ? 32'd0 : swap32(r_buf[0])};
                            else
                                o_trn_td <= {swap32(r_buf[{r_tbeat, 1'b0} - 6'd3]),
                                             swap32(r_buf[{r_tbeat, 1'b0} - 6'd2])};
                            // 3 header DW + n data DW: an odd total ends in 63:32.
                            o_trn_trem_n <= (r_tbeat == r_tbeats - 6'd1 &&
                                             (r_ur || !c_len_dw[0])) ? REM_UPPER : REM_BOTH;
                            r_tbeat <= r_tbeat + 6'd1;
                        end
                    end
                    if (!i_trn_tdst_dsc_n) begin                    // endpoint dropped it
                        o_trn_tsrc_rdy_n <= 1'b1;
                        o_trn_tsof_n     <= 1'b1;
                        o_trn_teof_n     <= 1'b1;
                        r_state          <= S_IDLE;
                    end
                end
                default: r_state <= S_IDLE;
            endcase
        end
    end : ENGINE
endmodule : ml505_pcie_tlp
`default_nettype wire
