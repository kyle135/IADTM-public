//---------------------------------------------------------------------------------------
// File Name: ps1_cpu_coprocessor_2.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 Geometry Transformation Engine (GTE / COP2)
//      Fixed-point vector/matrix math coprocessor used to accelerate 3D
//      rotation/translation/projection, lighting, and colour calculations
//      (matrix/vector multiply-add, perspective transform, outer product,
//      interpolation, depth cueing, Z averaging for the ordering table).
//      Exposes the same 32-entry data and control register files that
//      MFC2/MTC2/CFC2/CTC2/LWC2/SWC2 address, plus a command port for COP2
//      opcodes (the GTE's own fixed-point instruction set, e.g. RTPS,
//      NCLIP, AVSZ3...). Intended to be instantiated alongside ps1_cpu and
//      wired to its COP2 port at the ps1 top level (see ps1.sv).
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_cpu_coprocessor_2
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // CPU clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // COP2 register interface (from ps1_cpu)         //-----------------------------------
    //----------------------------------//-----------------------------------------------
    input  wire  [ 4:0] i_reg_adr,      // Register index (0-31)
    input  wire         i_cn,           // 0 = data register file, 1 = control register file
    input  wire         i_wr,           // Register write strobe (MTC2/CTC2/LWC2 write)
    input  wire         i_rd,           // Register read strobe (MFC2/CFC2/SWC2 read)
    input  wire  [31:0] i_wdat,         // Write data
    output logic [31:0] o_rdat,         // Read data
    //----------------------------------//-----------------------------------------------
    // COP2 command interface           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire  [24:0] i_cmd,          // GTE command opcode field (COP2 imm25)
    input  wire         i_cmd_valid,    // Command issue strobe
    output wire          o_busy         // GTE executing a command
);

    //-----------------------------------------------------------------------------------
    // Register file. Write and read rules, as psx-spx and DuckStation give them:
    //   data 1, 3, 5 (VZ0-2), 8-11 (IR0-3); control 4 (RT33), 12 (L33), 20 (LB3),
    //     26 (H), 27 (DQA), 29 (ZSF3), 30 (ZSF4): stored sign-extended from 16 bits
    //     (H is unsigned but reads back sign-extended, as on the hardware)
    //   data 7 (OTZ), 16-19 (SZ0-3): stored zero-extended from 16 bits
    //   data 15 (SXYP): a write pushes the SXY FIFO (SXY0 <- SXY1 <- SXY2 <- value);
    //     a read returns SXY2
    //   data 28 (IRGB): a write keeps bits 14:0 and sets IR1-3 to its 5-bit fields
    //     times 0x80; reads of IRGB and ORGB (29) return IR1-3 / 0x80, saturated to
    //     0-31, as 5-bit fields
    //   data 30 (LZCS): LZCR (31) reads its count of leading sign bits (32 for 0 and
    //     for all ones); ORGB and LZCR ignore writes
    //   control 31 (FLAG): bits 30:12 are kept; bit 31 reads as the OR of bits 30:23
    //     and 18:13; bits 11:0 read 0
    //   everything else is stored and read as written
    //
    // Commands (psx-spx; all 22): a command clears FLAG and keeps o_busy high for the hardware's cycle count
    // while the steps below compute; the CPU does not touch the GTE meanwhile. Each
    // MAC1-3 accumulation is checked against 44 bits (FLAG 30-28 positive, 27-25
    // negative) and wrapped to 44 bits; MAC0 results against 32 bits (FLAG 16/15).
    // The colour and lighting commands run as sequences of psx-spx's shared steps
    // (light matrix, colour matrix with BK, RGB multiply, depth cue toward FC in two
    // halves, GPF/GPL) and push the colour FIFO with MAC >> 4 saturated to 0-255 (FLAG
    // 21-19) and RGBC's CODE byte. MVMVA's bugged cv=2 (FC) translation follows
    // DuckStation: each row checks FC << 12 plus its first product (FLAG 30-25, and IR's
    // saturation flag with lm=0) and then writes MAC and IR from the other two products
    // alone. Undefined opcodes change nothing.
    //-----------------------------------------------------------------------------------
    logic [31:0] r_data [0:31];
    logic [31:0] r_ctrl [0:31];

    localparam logic [5:0] OP_RTPS  = 6'h01;
    localparam logic [5:0] OP_NCLIP = 6'h06;
    localparam logic [5:0] OP_OP    = 6'h0C;
    localparam logic [5:0] OP_MVMVA = 6'h12;
    localparam logic [5:0] OP_SQR   = 6'h28;
    localparam logic [5:0] OP_AVSZ3 = 6'h2D;
    localparam logic [5:0] OP_AVSZ4 = 6'h2E;
    localparam logic [5:0] OP_RTPT  = 6'h30;
    localparam logic [5:0] OP_DPCS  = 6'h10;
    localparam logic [5:0] OP_INTPL = 6'h11;
    localparam logic [5:0] OP_NCDS  = 6'h13;
    localparam logic [5:0] OP_CDP   = 6'h14;
    localparam logic [5:0] OP_NCDT  = 6'h16;
    localparam logic [5:0] OP_NCCS  = 6'h1B;
    localparam logic [5:0] OP_CC    = 6'h1C;
    localparam logic [5:0] OP_NCS   = 6'h1E;
    localparam logic [5:0] OP_NCT   = 6'h20;
    localparam logic [5:0] OP_DCPL  = 6'h29;
    localparam logic [5:0] OP_DPCT  = 6'h2A;
    localparam logic [5:0] OP_GPF   = 6'h3D;
    localparam logic [5:0] OP_GPL   = 6'h3E;
    localparam logic [5:0] OP_NCCT  = 6'h3F;

    // What a step computes in its three lanes
    localparam logic [2:0] L_NONE    = 3'd0;   // no lane result
    localparam logic [2:0] L_ROWS    = 3'd1;   // matrix x vector + translation
    localparam logic [2:0] L_SQR     = 3'd2;
    localparam logic [2:0] L_OP      = 3'd3;
    localparam logic [2:0] L_IN      = 3'd4;   // the start value itself (R*IR << 4)
    localparam logic [2:0] L_INTERP1 = 3'd5;   // (FC << 12) - start
    localparam logic [2:0] L_INTERP2 = 3'd6;   // IR * IR0 + start
    localparam logic [2:0] L_GP      = 3'd7;   // IR * IR0 (+ MAC << shift for GPL)
    // Where the start value comes from
    localparam logic [1:0] IN_RGBIR  = 2'd0;   // R*IR1, G*IR2, B*IR3 << 4
    localparam logic [1:0] IN_RGBC   = 2'd1;   // RGBC bytes << 16
    localparam logic [1:0] IN_RGB0   = 2'd2;   // RGB0 bytes << 16
    localparam logic [1:0] IN_IR     = 2'd3;   // IR1-3 << 12

    localparam logic signed [63:0] MAC_MAX  = 64'sh0000_07FF_FFFF_FFFF;   //  2^43 - 1
    localparam logic signed [63:0] MAC_MIN  = -64'sh0000_0800_0000_0000;  // -2^43
    localparam logic signed [63:0] MAC0_MAX = 64'sh0000_0000_7FFF_FFFF;
    localparam logic signed [63:0] MAC0_MIN = -64'sh0000_0000_8000_0000;

    function automatic logic signed16(input logic cn, input logic [4:0] adr);
        return cn ? (adr == 5'd4 || adr == 5'd12 || adr == 5'd20 || adr == 5'd26 ||
                     adr == 5'd27 || adr == 5'd29 || adr == 5'd30)
                  : (adr == 5'd1 || adr == 5'd3 || adr == 5'd5 || (adr >= 5'd8 && adr <= 5'd11));
    endfunction

    function automatic logic unsigned16(input logic cn, input logic [4:0] adr);
        return !cn && (adr == 5'd7 || (adr >= 5'd16 && adr <= 5'd19));
    endfunction

    // IR / 0x80, rounded toward zero, saturated to 0-31
    function automatic logic [4:0] to_555(input logic [31:0] ir);
        if (ir[31])            return 5'd0;
        else if (|ir[30:12])   return 5'd31;
        else                   return ir[11:7];
    endfunction

    function automatic logic [5:0] leading_sign_bits(input logic [31:0] value);
        logic [5:0] count;
        count = 6'd32;
        for (int bit_index = 31; bit_index >= 0; bit_index--) begin
            if (value[bit_index] != value[31] && count == 6'd32) begin
                count = 6'(31 - bit_index);
            end
        end
        return count;
    endfunction

    function automatic logic [4:0] leading_zeros16(input logic [15:0] value);
        logic [4:0] count;
        count = 5'd16;
        for (int bit_index = 15; bit_index >= 0; bit_index--) begin
            if (value[bit_index] && count == 5'd16) count = 5'(15 - bit_index);
        end
        return count;
    endfunction

    function automatic logic signed [63:0] wrap44(input logic signed [63:0] value);
        return {{20{value[43]}}, value[43:0]};
    endfunction

    function automatic logic out_of(input logic signed [63:0] value,
                                    input logic signed [63:0] low, input logic signed [63:0] high);
        return value < low || value > high;
    endfunction

    function automatic logic signed [63:0] clamp(input logic signed [63:0] value,
                                                 input logic signed [63:0] low, input logic signed [63:0] high);
        return value < low ? low : (value > high ? high : value);
    endfunction

    function automatic logic [5:0] command_cycles(input logic [5:0] opcode);
        case (opcode)
            6'h01: return 6'd15;  6'h06: return 6'd8;   6'h0C: return 6'd6;   6'h10: return 6'd8;
            6'h11: return 6'd8;   6'h12: return 6'd8;   6'h13: return 6'd19;  6'h14: return 6'd13;
            6'h16: return 6'd44;  6'h1B: return 6'd17;  6'h1C: return 6'd11;  6'h1E: return 6'd14;
            6'h20: return 6'd30;  6'h28: return 6'd5;   6'h29: return 6'd8;   6'h2A: return 6'd17;
            6'h2D: return 6'd5;   6'h2E: return 6'd6;   6'h30: return 6'd23;  6'h3D: return 6'd5;
            6'h3E: return 6'd5;   6'h3F: return 6'd39;
            default: return 6'd2;
        endcase
    endfunction

    // UNR table (psx-spx): max(0, (0x40000 / (i + 0x100) + 1) / 2 - 0x101), i = 0..256
    function automatic logic [7:0] unr_table(input logic [8:0] index);
        case (index)
            9'd0: return 8'hFF;  9'd1: return 8'hFD;  9'd2: return 8'hFB;  9'd3: return 8'hF9;  9'd4: return 8'hF7;  9'd5: return 8'hF5;  9'd6: return 8'hF3;  9'd7: return 8'hF1;
            9'd8: return 8'hEF;  9'd9: return 8'hEE;  9'd10: return 8'hEC;  9'd11: return 8'hEA;  9'd12: return 8'hE8;  9'd13: return 8'hE6;  9'd14: return 8'hE4;  9'd15: return 8'hE3;
            9'd16: return 8'hE1;  9'd17: return 8'hDF;  9'd18: return 8'hDD;  9'd19: return 8'hDC;  9'd20: return 8'hDA;  9'd21: return 8'hD8;  9'd22: return 8'hD6;  9'd23: return 8'hD5;
            9'd24: return 8'hD3;  9'd25: return 8'hD1;  9'd26: return 8'hD0;  9'd27: return 8'hCE;  9'd28: return 8'hCD;  9'd29: return 8'hCB;  9'd30: return 8'hC9;  9'd31: return 8'hC8;
            9'd32: return 8'hC6;  9'd33: return 8'hC5;  9'd34: return 8'hC3;  9'd35: return 8'hC1;  9'd36: return 8'hC0;  9'd37: return 8'hBE;  9'd38: return 8'hBD;  9'd39: return 8'hBB;
            9'd40: return 8'hBA;  9'd41: return 8'hB8;  9'd42: return 8'hB7;  9'd43: return 8'hB5;  9'd44: return 8'hB4;  9'd45: return 8'hB2;  9'd46: return 8'hB1;  9'd47: return 8'hB0;
            9'd48: return 8'hAE;  9'd49: return 8'hAD;  9'd50: return 8'hAB;  9'd51: return 8'hAA;  9'd52: return 8'hA9;  9'd53: return 8'hA7;  9'd54: return 8'hA6;  9'd55: return 8'hA4;
            9'd56: return 8'hA3;  9'd57: return 8'hA2;  9'd58: return 8'hA0;  9'd59: return 8'h9F;  9'd60: return 8'h9E;  9'd61: return 8'h9C;  9'd62: return 8'h9B;  9'd63: return 8'h9A;
            9'd64: return 8'h99;  9'd65: return 8'h97;  9'd66: return 8'h96;  9'd67: return 8'h95;  9'd68: return 8'h94;  9'd69: return 8'h92;  9'd70: return 8'h91;  9'd71: return 8'h90;
            9'd72: return 8'h8F;  9'd73: return 8'h8D;  9'd74: return 8'h8C;  9'd75: return 8'h8B;  9'd76: return 8'h8A;  9'd77: return 8'h89;  9'd78: return 8'h87;  9'd79: return 8'h86;
            9'd80: return 8'h85;  9'd81: return 8'h84;  9'd82: return 8'h83;  9'd83: return 8'h82;  9'd84: return 8'h81;  9'd85: return 8'h7F;  9'd86: return 8'h7E;  9'd87: return 8'h7D;
            9'd88: return 8'h7C;  9'd89: return 8'h7B;  9'd90: return 8'h7A;  9'd91: return 8'h79;  9'd92: return 8'h78;  9'd93: return 8'h77;  9'd94: return 8'h75;  9'd95: return 8'h74;
            9'd96: return 8'h73;  9'd97: return 8'h72;  9'd98: return 8'h71;  9'd99: return 8'h70;  9'd100: return 8'h6F;  9'd101: return 8'h6E;  9'd102: return 8'h6D;  9'd103: return 8'h6C;
            9'd104: return 8'h6B;  9'd105: return 8'h6A;  9'd106: return 8'h69;  9'd107: return 8'h68;  9'd108: return 8'h67;  9'd109: return 8'h66;  9'd110: return 8'h65;  9'd111: return 8'h64;
            9'd112: return 8'h63;  9'd113: return 8'h62;  9'd114: return 8'h61;  9'd115: return 8'h60;  9'd116: return 8'h5F;  9'd117: return 8'h5E;  9'd118: return 8'h5D;  9'd119: return 8'h5D;
            9'd120: return 8'h5C;  9'd121: return 8'h5B;  9'd122: return 8'h5A;  9'd123: return 8'h59;  9'd124: return 8'h58;  9'd125: return 8'h57;  9'd126: return 8'h56;  9'd127: return 8'h55;
            9'd128: return 8'h54;  9'd129: return 8'h53;  9'd130: return 8'h53;  9'd131: return 8'h52;  9'd132: return 8'h51;  9'd133: return 8'h50;  9'd134: return 8'h4F;  9'd135: return 8'h4E;
            9'd136: return 8'h4D;  9'd137: return 8'h4D;  9'd138: return 8'h4C;  9'd139: return 8'h4B;  9'd140: return 8'h4A;  9'd141: return 8'h49;  9'd142: return 8'h48;  9'd143: return 8'h48;
            9'd144: return 8'h47;  9'd145: return 8'h46;  9'd146: return 8'h45;  9'd147: return 8'h44;  9'd148: return 8'h43;  9'd149: return 8'h43;  9'd150: return 8'h42;  9'd151: return 8'h41;
            9'd152: return 8'h40;  9'd153: return 8'h3F;  9'd154: return 8'h3F;  9'd155: return 8'h3E;  9'd156: return 8'h3D;  9'd157: return 8'h3C;  9'd158: return 8'h3C;  9'd159: return 8'h3B;
            9'd160: return 8'h3A;  9'd161: return 8'h39;  9'd162: return 8'h39;  9'd163: return 8'h38;  9'd164: return 8'h37;  9'd165: return 8'h36;  9'd166: return 8'h36;  9'd167: return 8'h35;
            9'd168: return 8'h34;  9'd169: return 8'h33;  9'd170: return 8'h33;  9'd171: return 8'h32;  9'd172: return 8'h31;  9'd173: return 8'h31;  9'd174: return 8'h30;  9'd175: return 8'h2F;
            9'd176: return 8'h2E;  9'd177: return 8'h2E;  9'd178: return 8'h2D;  9'd179: return 8'h2C;  9'd180: return 8'h2C;  9'd181: return 8'h2B;  9'd182: return 8'h2A;  9'd183: return 8'h2A;
            9'd184: return 8'h29;  9'd185: return 8'h28;  9'd186: return 8'h28;  9'd187: return 8'h27;  9'd188: return 8'h26;  9'd189: return 8'h26;  9'd190: return 8'h25;  9'd191: return 8'h24;
            9'd192: return 8'h24;  9'd193: return 8'h23;  9'd194: return 8'h22;  9'd195: return 8'h22;  9'd196: return 8'h21;  9'd197: return 8'h20;  9'd198: return 8'h20;  9'd199: return 8'h1F;
            9'd200: return 8'h1E;  9'd201: return 8'h1E;  9'd202: return 8'h1D;  9'd203: return 8'h1D;  9'd204: return 8'h1C;  9'd205: return 8'h1B;  9'd206: return 8'h1B;  9'd207: return 8'h1A;
            9'd208: return 8'h19;  9'd209: return 8'h19;  9'd210: return 8'h18;  9'd211: return 8'h18;  9'd212: return 8'h17;  9'd213: return 8'h16;  9'd214: return 8'h16;  9'd215: return 8'h15;
            9'd216: return 8'h15;  9'd217: return 8'h14;  9'd218: return 8'h14;  9'd219: return 8'h13;  9'd220: return 8'h12;  9'd221: return 8'h12;  9'd222: return 8'h11;  9'd223: return 8'h11;
            9'd224: return 8'h10;  9'd225: return 8'h0F;  9'd226: return 8'h0F;  9'd227: return 8'h0E;  9'd228: return 8'h0E;  9'd229: return 8'h0D;  9'd230: return 8'h0D;  9'd231: return 8'h0C;
            9'd232: return 8'h0C;  9'd233: return 8'h0B;  9'd234: return 8'h0A;  9'd235: return 8'h0A;  9'd236: return 8'h09;  9'd237: return 8'h09;  9'd238: return 8'h08;  9'd239: return 8'h08;
            9'd240: return 8'h07;  9'd241: return 8'h07;  9'd242: return 8'h06;  9'd243: return 8'h06;  9'd244: return 8'h05;  9'd245: return 8'h05;  9'd246: return 8'h04;  9'd247: return 8'h04;
            9'd248: return 8'h03;  9'd249: return 8'h03;  9'd250: return 8'h02;  9'd251: return 8'h02;  9'd252: return 8'h01;  9'd253: return 8'h01;  9'd254: return 8'h00;  9'd255: return 8'h00;
            9'd256: return 8'h00;
            default: return 8'h00;
        endcase
    endfunction

    //-----------------------------------------------------------------------------------
    // Command state
    //-----------------------------------------------------------------------------------
    logic        r_busy;
    logic        r_done;            // results written; waiting out the cycle count
    logic [5:0]  r_count;
    logic [5:0]  r_op;
    logic        r_sf;
    logic        r_lm;
    logic [1:0]  r_mx;
    logic [1:0]  r_vx;
    logic [1:0]  r_cv;
    logic [1:0]  r_phase;           // RTPS/RTPT: 0 rows, 1 divide (4 steps), 2 screen XY
    logic [1:0]  r_vertex;          // RTPT: 0-2
    logic [16:0] r_n;               // RTPS/RTPT: H / SZ3
    logic signed [31:0] r_in [0:2]; // depth cue: the start values, for its second half

    wire  [5:0]  w_shift = r_sf ? 6'd12 : 6'd0;
    wire         w_rtp   = r_op == OP_RTPS || r_op == OP_RTPT;
    wire         w_last  = r_op == OP_RTPS || r_vertex == 2'd2;

    //-----------------------------------------------------------------------------------
    // Step decode for the commands that write MAC1-3/IR1-3 (all but RTPS/RTPT, NCLIP,
    // AVSZ3/4): what the step at r_phase computes, where its matrix rows come from,
    // whether it pushes the colour FIFO, and whether it ends a vertex.
    //-----------------------------------------------------------------------------------
    logic [2:0] w_lane;
    logic [1:0] w_in;
    logic       w_lm_eff;
    logic       w_push;
    logic       w_step_last;
    logic [1:0] w_vertices;         // 1 or 3
    logic [1:0] w_sel_mx;
    logic [1:0] w_sel_vx;
    logic [1:0] w_sel_cv;

    always_comb begin
        logic light;               // NCS/NCT, NCCS/NCCT, NCDS/NCDT: light matrix first
        logic colour;              // ... and CC, CDP: then the colour matrix
        logic [1:0] first;         // the phase after the matrix steps
        w_lane      = L_NONE;
        w_in        = IN_RGBIR;
        w_lm_eff    = r_lm;
        w_push      = 1'b0;
        w_step_last = 1'b1;
        w_vertices  = 2'd1;
        w_sel_mx    = 2'd0;
        w_sel_vx    = r_vertex;
        w_sel_cv    = 2'd0;
        light  = r_op == OP_NCS || r_op == OP_NCT || r_op == OP_NCCS || r_op == OP_NCCT ||
                 r_op == OP_NCDS || r_op == OP_NCDT;
        colour = light || r_op == OP_CC || r_op == OP_CDP;
        first  = light ? 2'd2 : (colour ? 2'd1 : 2'd0);
        if (r_op == OP_NCT || r_op == OP_NCCT || r_op == OP_NCDT || r_op == OP_DPCT) w_vertices = 2'd3;
        case (r_op)
            OP_MVMVA: begin
                w_lane   = L_ROWS;
                w_sel_mx = r_mx;
                w_sel_vx = r_vx;
                w_sel_cv = r_cv;
            end
            OP_SQR: w_lane = L_SQR;
            OP_OP:  w_lane = L_OP;
            OP_RTPS, OP_RTPT: w_lane = L_ROWS;
            OP_GPF, OP_GPL: begin
                w_lane = L_GP;
                w_push = 1'b1;
            end
            default: begin
                if (light && r_phase == 2'd0) begin                 // LLM * V<vertex>
                    w_lane      = L_ROWS;
                    w_sel_mx    = 2'd1;
                    w_sel_cv    = 2'd3;
                    w_step_last = 1'b0;
                end else if (colour && r_phase == first - 2'd1) begin   // BK + LCM * IR
                    w_lane      = L_ROWS;
                    w_sel_mx    = 2'd2;
                    w_sel_vx    = 2'd3;
                    w_sel_cv    = 2'd1;
                    w_push      = r_op == OP_NCS || r_op == OP_NCT;
                    w_step_last = w_push;
                end else if (r_op == OP_NCCS || r_op == OP_NCCT || r_op == OP_CC) begin
                    w_lane = L_IN;                                      // R*IR << 4
                    w_push = 1'b1;
                end else if (r_phase == first) begin                    // depth cue, half 1
                    w_lane      = L_INTERP1;
                    w_lm_eff    = 1'b0;
                    w_step_last = 1'b0;
                    case (r_op)
                        OP_DPCS:  w_in = IN_RGBC;
                        OP_DPCT:  w_in = IN_RGB0;
                        OP_INTPL: w_in = IN_IR;
                        default:  w_in = IN_RGBIR;
                    endcase
                end else begin                                          // depth cue, half 2
                    w_lane = L_INTERP2;
                    w_push = 1'b1;
                end
                if (!(r_op == OP_NCS || r_op == OP_NCT || r_op == OP_NCCS || r_op == OP_NCCT ||
                      r_op == OP_NCDS || r_op == OP_NCDT || r_op == OP_CC || r_op == OP_CDP ||
                      r_op == OP_DCPL || r_op == OP_DPCS || r_op == OP_DPCT || r_op == OP_INTPL)) begin
                    w_lane = L_NONE;                                    // undefined opcode
                    w_push = 1'b0;
                    w_step_last = 1'b1;
                end
            end
        endcase
    end

    //-----------------------------------------------------------------------------------
    // Matrix x vector + translation (RTPS/RTPT: RT, V<vertex>, TR; MVMVA: its fields;
    // colour commands: LLM x V<vertex>, or BK + LCM x IR)
    //-----------------------------------------------------------------------------------
    logic        [1:0]  w_mx;
    logic        [1:0]  w_vx;
    logic        [1:0]  w_cv;
    logic        [4:0]  w_mbase;
    logic signed [15:0] w_m [0:2][0:2];
    logic signed [15:0] w_v [0:2];
    logic signed [31:0] w_t [0:2];
    logic signed [63:0] w_row [0:2];
    logic        [2:0]  w_row_pos;
    logic        [2:0]  w_row_neg;
    logic        [2:0]  w_row_ir_flag;   // cv=2: IR flags from the discarded first part

    always_comb begin
        w_mx = w_sel_mx;
        w_vx = w_sel_vx;
        w_cv = w_sel_cv;
        w_mbase = (w_mx == 2'd1) ? 5'd8 : (w_mx == 2'd2) ? 5'd16 : 5'd0;
        if (w_mx == 2'd3) begin
            // psx-spx's garbage matrix: -R*10h, +R*10h, IR0; RT13 x3; RT22 x3
            w_m[0][0] = -$signed({4'd0, r_data[6][7:0], 4'd0});
            w_m[0][1] = $signed({4'd0, r_data[6][7:0], 4'd0});
            w_m[0][2] = r_data[8][15:0];
            for (int c = 0; c < 3; c++) begin
                w_m[1][c] = r_ctrl[1][15:0];
                w_m[2][c] = r_ctrl[2][15:0];
            end
        end else begin
            w_m[0][0] = r_ctrl[w_mbase    ][15:0];   w_m[0][1] = r_ctrl[w_mbase    ][31:16];
            w_m[0][2] = r_ctrl[w_mbase + 1][15:0];   w_m[1][0] = r_ctrl[w_mbase + 1][31:16];
            w_m[1][1] = r_ctrl[w_mbase + 2][15:0];   w_m[1][2] = r_ctrl[w_mbase + 2][31:16];
            w_m[2][0] = r_ctrl[w_mbase + 3][15:0];   w_m[2][1] = r_ctrl[w_mbase + 3][31:16];
            w_m[2][2] = r_ctrl[w_mbase + 4][15:0];
        end
        if (w_vx == 2'd3) begin
            w_v[0] = r_data[9][15:0];
            w_v[1] = r_data[10][15:0];
            w_v[2] = r_data[11][15:0];
        end else begin
            w_v[0] = r_data[5'({w_vx, 1'b0})][15:0];
            w_v[1] = r_data[5'({w_vx, 1'b0})][31:16];
            w_v[2] = r_data[5'({w_vx, 1'b1})][15:0];
        end
        for (int r = 0; r < 3; r++) begin
            case (w_cv)
                2'd0:    w_t[r] = r_ctrl[5 + r];
                2'd1:    w_t[r] = r_ctrl[13 + r];
                2'd2:    w_t[r] = r_ctrl[21 + r];
                default: w_t[r] = 32'sd0;
            endcase
        end
        for (int r = 0; r < 3; r++) begin
            logic signed [63:0] acc;
            logic signed [31:0] partial;
            acc = 64'(w_t[r]) <<< 12;
            w_row_pos[r] = 1'b0;
            w_row_neg[r] = 1'b0;
            w_row_ir_flag[r] = 1'b0;
            for (int c = 0; c < 3; c++) begin
                acc = acc + 64'(w_m[r][c]) * 64'(w_v[c]);
                if (acc > MAC_MAX) w_row_pos[r] = 1'b1;
                if (acc < MAC_MIN) w_row_neg[r] = 1'b1;
                acc = wrap44(acc);
                if (c == 0 && w_cv == 2'd2) begin
                    // Bugged FC translation: the first part only sets flags
                    partial = 32'(acc >>> w_shift);
                    w_row_ir_flag[r] = out_of(64'(partial), -64'sd32768, 64'sd32767);
                    acc = 64'sd0;
                end
            end
            w_row[r] = acc;
        end
    end

    //-----------------------------------------------------------------------------------
    // RTPS/RTPT division: the hardware's UNR algorithm (psx-spx), over phase 1's four
    // steps (r_dstep), one multiply each, so no step is a long path:
    //   0: normalise SZ3 and H by SZ3's leading zeros; the table's reciprocal estimate u
    //   1: d1 = (2000080h - d x u) >> 8
    //   2: d2 = (80h + d1 x u) >> 8
    //   3: n = (H' x d2 + 8000h) >> 16, saturated to 1FFFFh (also on overflow)
    //-----------------------------------------------------------------------------------
    logic [1:0]  r_dstep;
    logic [31:0] r_dv_n, r_dv_d1, r_dv_d2;
    logic [15:0] r_dv_d;
    logic [9:0]  r_dv_u;
    logic        r_dv_ovf;

    logic [15:0] w_div_h;
    logic [15:0] w_div_sz3;
    logic        w_div_ovf;
    logic [4:0]  w_div_z;
    logic [15:0] w_div_dn;
    logic [9:0]  w_div_u;
    logic [31:0] w_div_d1, w_div_d2;
    logic [63:0] w_div_q;
    logic [16:0] w_div_n;

    always_comb begin
        w_div_h   = r_ctrl[26][15:0];
        w_div_sz3 = r_data[19][15:0];
        w_div_ovf = !({1'b0, w_div_h} < {w_div_sz3, 1'b0});
        w_div_z   = leading_zeros16(w_div_sz3);
        w_div_dn  = w_div_sz3 << w_div_z;
        w_div_u   = {2'd0, unr_table(9'((w_div_dn - 16'h7FC0) >> 7))} + 10'h101;
        w_div_d1  = (32'h0200_0080 - 32'(r_dv_d) * 32'(r_dv_u)) >> 8;
        w_div_d2  = (32'h0000_0080 + r_dv_d1 * 32'(r_dv_u)) >> 8;
        w_div_q   = (64'(r_dv_n) * 64'(r_dv_d2) + 64'h8000) >> 16;
        w_div_n   = r_dv_ovf ? 17'h1FFFF : (w_div_q > 64'h1FFFF ? 17'h1FFFF : w_div_q[16:0]);
    end

    //-----------------------------------------------------------------------------------
    // The other datapaths
    //-----------------------------------------------------------------------------------
    // MAC<k> = row >> shift (32 bits) and IR<k> saturated with lm
    logic signed [31:0] w_mac [0:2];
    logic signed [31:0] w_ir  [0:2];
    logic        [2:0]  w_ir_flag;
    // RTPS/RTPT: IR3 stored with lm, flagged from MAC3 >> 12 with lm = 0; SZ3
    logic signed [31:0] w_rtp_ir3;
    logic               w_rtp_ir3_flag;
    logic        [15:0] w_sz3;
    logic               w_sz3_flag;
    // RTPS/RTPT screen XY and depth cue
    logic signed [63:0] w_sx64;
    logic signed [63:0] w_sy64;
    logic signed [63:0] w_dz64;
    logic signed [15:0] w_sx;
    logic signed [15:0] w_sy;
    // NCLIP, AVSZ3/4
    logic signed [63:0] w_mac0_64;
    // The three lanes of a MAC1-3/IR1-3 step, and the colour a push would add
    logic signed [63:0] w_vec64 [0:2];
    logic signed [63:0] w_in64  [0:2];
    logic        [2:0]  w_vec_pos;
    logic        [2:0]  w_vec_neg;
    logic        [7:0]  w_rgb [0:2];
    logic        [2:0]  w_rgb_flag;

    always_comb begin
        logic signed [15:0] sx [0:2];
        logic signed [15:0] sy [0:2];
        logic signed [15:0] ir [0:3];
        for (int k = 0; k < 4; k++) ir[k] = r_data[8 + k][15:0];
        for (int k = 0; k < 3; k++) begin
            sx[k] = r_data[12 + k][15:0];
            sy[k] = r_data[12 + k][31:16];
        end

        // Lane values (SQR, OP, colour steps; matrix steps take the rows)
        for (int k = 0; k < 3; k++) begin
            case (w_in)
                IN_RGBIR: w_in64[k] = (64'(r_data[6][8*k +: 8]) * 64'(ir[k + 1])) <<< 4;
                IN_RGBC:  w_in64[k] = 64'(r_data[6][8*k +: 8]) << 16;
                IN_RGB0:  w_in64[k] = 64'(r_data[20][8*k +: 8]) << 16;
                default:  w_in64[k] = 64'(ir[k + 1]) <<< 12;
            endcase
        end
        case (w_lane)
            L_SQR: for (int k = 0; k < 3; k++) w_vec64[k] = 64'(ir[k + 1]) * 64'(ir[k + 1]);
            L_OP: begin
                w_vec64[0] = 64'(ir[3]) * 64'($signed(r_ctrl[2][15:0])) - 64'(ir[2]) * 64'($signed(r_ctrl[4][15:0]));
                w_vec64[1] = 64'(ir[1]) * 64'($signed(r_ctrl[4][15:0])) - 64'(ir[3]) * 64'($signed(r_ctrl[0][15:0]));
                w_vec64[2] = 64'(ir[2]) * 64'($signed(r_ctrl[0][15:0])) - 64'(ir[1]) * 64'($signed(r_ctrl[2][15:0]));
            end
            L_IN:      for (int k = 0; k < 3; k++) w_vec64[k] = w_in64[k];
            L_INTERP1: for (int k = 0; k < 3; k++) w_vec64[k] = (64'($signed(r_ctrl[21 + k])) <<< 12) - w_in64[k];
            L_INTERP2: for (int k = 0; k < 3; k++) w_vec64[k] = 64'(ir[k + 1]) * 64'(ir[0]) + 64'(r_in[k]);
            L_GP: for (int k = 0; k < 3; k++)
                w_vec64[k] = 64'(ir[k + 1]) * 64'(ir[0])
                           + ((r_op == OP_GPL) ? (64'($signed(r_data[25 + k])) <<< w_shift) : 64'sd0);
            default:   for (int k = 0; k < 3; k++) w_vec64[k] = w_row[k];
        endcase
        for (int k = 0; k < 3; k++) begin
            logic signed [63:0] shifted;
            logic signed [31:0] colour;
            shifted   = w_vec64[k] >>> w_shift;
            w_mac[k]  = shifted[31:0];
            w_ir[k]   = 32'(clamp(64'(w_mac[k]), w_lm_eff ? 64'sd0 : -64'sd32768, 64'sd32767));
            w_ir_flag[k] = out_of(64'(w_mac[k]), w_lm_eff ? 64'sd0 : -64'sd32768, 64'sd32767);
            w_vec_pos[k] = (w_lane == L_ROWS) ? w_row_pos[k] : w_vec64[k] > MAC_MAX;
            w_vec_neg[k] = (w_lane == L_ROWS) ? w_row_neg[k] : w_vec64[k] < MAC_MIN;
            colour        = w_mac[k] >>> 4;
            w_rgb[k]      = 8'(clamp(64'(colour), 64'sd0, 64'sd255));
            w_rgb_flag[k] = out_of(64'(colour), 64'sd0, 64'sd255);
        end

        w_rtp_ir3      = 32'(clamp(64'(w_mac[2]), r_lm ? 64'sd0 : -64'sd32768, 64'sd32767));
        w_rtp_ir3_flag = out_of(w_row[2] >>> 12, -64'sd32768, 64'sd32767);
        w_sz3          = 16'(clamp(w_row[2] >>> 12, 64'sd0, 64'sd65535));
        w_sz3_flag     = out_of(w_row[2] >>> 12, 64'sd0, 64'sd65535);

        w_sx64 = 64'($signed({1'b0, r_n})) * 64'(ir[1]) + 64'($signed(r_ctrl[24]));
        w_sy64 = 64'($signed({1'b0, r_n})) * 64'(ir[2]) + 64'($signed(r_ctrl[25]));
        w_dz64 = 64'($signed({1'b0, r_n})) * 64'($signed(r_ctrl[27][15:0])) + 64'($signed(r_ctrl[28]));
        w_sx   = 16'(clamp(w_sx64 >>> 16, -64'sd1024, 64'sd1023));
        w_sy   = 16'(clamp(w_sy64 >>> 16, -64'sd1024, 64'sd1023));

        case (r_op)
            OP_NCLIP: w_mac0_64 = 64'(sx[0]) * 64'(sy[1]) + 64'(sx[1]) * 64'(sy[2]) + 64'(sx[2]) * 64'(sy[0])
                                - 64'(sx[0]) * 64'(sy[2]) - 64'(sx[1]) * 64'(sy[0]) - 64'(sx[2]) * 64'(sy[1]);
            OP_AVSZ3: w_mac0_64 = 64'($signed(r_ctrl[29][15:0])) *
                                  (64'(r_data[17][15:0]) + 64'(r_data[18][15:0]) + 64'(r_data[19][15:0]));
            default:  w_mac0_64 = 64'($signed(r_ctrl[30][15:0])) *
                                  (64'(r_data[16][15:0]) + 64'(r_data[17][15:0]) +
                                   64'(r_data[18][15:0]) + 64'(r_data[19][15:0]));
        endcase
    end

    // FLAG bits a step sets
    function automatic logic [31:0] mac_flags(input logic [2:0] pos, input logic [2:0] neg);
        return {1'b0, pos[0], pos[1], pos[2], neg[0], neg[1], neg[2], 25'd0};
    endfunction

    function automatic logic [31:0] mac0_flags(input logic signed [63:0] value);
        return {15'd0, value > MAC0_MAX, value < MAC0_MIN, 15'd0};
    endfunction


    //-----------------------------------------------------------------------------------
    // Register writes: the CPU's while idle, the command's while busy
    //-----------------------------------------------------------------------------------
    always_comb begin
        if (i_cn) begin
            o_rdat = (i_reg_adr == 5'd31) ? {|(r_ctrl[31] & 32'h7F87_E000), r_ctrl[31][30:12], 12'd0}
                                          : r_ctrl[i_reg_adr];
        end else begin
            case (i_reg_adr)
                5'd15:         o_rdat = r_data[14];
                5'd28, 5'd29:  o_rdat = {17'd0, to_555(r_data[11]), to_555(r_data[10]), to_555(r_data[9])};
                5'd31:         o_rdat = {26'd0, leading_sign_bits(r_data[30])};
                default:       o_rdat = r_data[i_reg_adr];
            endcase
        end
    end

    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            for (int i = 0; i < 32; i++) begin
                r_data[i] <= 32'd0;
                r_ctrl[i] <= 32'd0;
            end
            r_busy   <= 1'b0;
            r_done   <= 1'b0;
            r_count  <= 6'd0;
            r_op     <= 6'd0;
            r_sf     <= 1'b0;
            r_lm     <= 1'b0;
            r_mx     <= 2'd0;
            r_vx     <= 2'd0;
            r_cv     <= 2'd0;
            r_phase  <= 2'd0;
            r_vertex <= 2'd0;
            r_n      <= 17'd0;
            r_dstep  <= 2'd0;
            r_dv_n   <= 32'd0;  r_dv_d1 <= 32'd0;  r_dv_d2 <= 32'd0;
            r_dv_d   <= 16'd0;  r_dv_u  <= 10'd0;  r_dv_ovf <= 1'b0;
            for (int k = 0; k < 3; k++) r_in[k] <= 32'sd0;
        end else if (r_busy) begin
            r_count <= r_count - 6'd1;
            if (r_count == 6'd1) r_busy <= 1'b0;
            if (!r_done) begin
                if (w_rtp) begin
                    case (r_phase)
                        2'd0: begin
                            r_data[25] <= w_mac[0];
                            r_data[26] <= w_mac[1];
                            r_data[27] <= w_mac[2];
                            r_data[9]  <= w_ir[0];
                            r_data[10] <= w_ir[1];
                            r_data[11] <= w_rtp_ir3;
                            r_data[16] <= r_data[17];
                            r_data[17] <= r_data[18];
                            r_data[18] <= r_data[19];
                            r_data[19] <= {16'd0, w_sz3};
                            r_ctrl[31] <= r_ctrl[31] | mac_flags(w_row_pos, w_row_neg)
                                        | {7'd0, w_ir_flag[0], w_ir_flag[1], w_rtp_ir3_flag, 3'd0, w_sz3_flag, 18'd0};
                            r_phase    <= 2'd1;
                        end
                        2'd1: begin
                            r_dstep <= r_dstep + 2'd1;
                            case (r_dstep)
                                2'd0: begin
                                    r_dv_n   <= {16'd0, w_div_h} << w_div_z;
                                    r_dv_d   <= w_div_dn;
                                    r_dv_u   <= w_div_u;
                                    r_dv_ovf <= w_div_ovf;
                                end
                                2'd1: r_dv_d1 <= w_div_d1;
                                2'd2: r_dv_d2 <= w_div_d2;
                                default: begin
                                    r_n        <= w_div_n;
                                    r_ctrl[31] <= r_ctrl[31] | {14'd0, r_dv_ovf, 17'd0};
                                    r_phase    <= 2'd2;
                                end
                            endcase
                        end
                        default: begin
                            r_data[12] <= r_data[13];
                            r_data[13] <= r_data[14];
                            r_data[14] <= {w_sy, w_sx};
                            r_ctrl[31] <= r_ctrl[31] | mac0_flags(w_sx64) | mac0_flags(w_sy64)
                                        | {17'd0, out_of(w_sx64 >>> 16, -64'sd1024, 64'sd1023),
                                                  out_of(w_sy64 >>> 16, -64'sd1024, 64'sd1023), 13'd0}
                                        | (w_last ? (mac0_flags(w_dz64) |
                                                     {19'd0, out_of(w_dz64 >>> 12, 64'sd0, 64'sd4096), 12'd0})
                                                  : 32'd0);
                            if (w_last) begin
                                r_data[24] <= w_dz64[31:0];
                                r_data[8]  <= 32'(clamp(w_dz64 >>> 12, 64'sd0, 64'sd4096));
                                r_done     <= 1'b1;
                            end else begin
                                r_vertex <= r_vertex + 2'd1;
                            end
                            r_phase <= 2'd0;
                        end
                    endcase
                end else begin
                    case (r_op)
                        OP_NCLIP: begin
                            r_data[24] <= w_mac0_64[31:0];
                            r_ctrl[31] <= r_ctrl[31] | mac0_flags(w_mac0_64);
                            r_done     <= 1'b1;
                        end
                        OP_AVSZ3, OP_AVSZ4: begin
                            r_data[24] <= w_mac0_64[31:0];
                            r_data[7]  <= 32'(clamp(w_mac0_64 >>> 12, 64'sd0, 64'sd65535));
                            r_ctrl[31] <= r_ctrl[31] | mac0_flags(w_mac0_64)
                                        | {13'd0, out_of(w_mac0_64 >>> 12, 64'sd0, 64'sd65535), 18'd0};
                            r_done     <= 1'b1;
                        end
                        default: begin
                            // MVMVA, SQR, OP and the colour commands, one step a cycle
                            if (w_lane != L_NONE) begin
                                r_data[25] <= w_mac[0];
                                r_data[26] <= w_mac[1];
                                r_data[27] <= w_mac[2];
                                r_data[9]  <= w_ir[0];
                                r_data[10] <= w_ir[1];
                                r_data[11] <= w_ir[2];
                            end
                            if (w_lane == L_INTERP1) begin
                                for (int k = 0; k < 3; k++) r_in[k] <= w_in64[k][31:0];
                            end
                            if (w_push) begin
                                r_data[20] <= r_data[21];
                                r_data[21] <= r_data[22];
                                r_data[22] <= {r_data[6][31:24], w_rgb[2], w_rgb[1], w_rgb[0]};
                            end
                            r_ctrl[31] <= r_ctrl[31]
                                        | ((w_lane != L_NONE) ? (mac_flags(w_vec_pos, w_vec_neg) |
                                                                 {7'd0, w_ir_flag[0], w_ir_flag[1], w_ir_flag[2], 22'd0})
                                                              : 32'd0)
                                        | ((w_lane == L_ROWS) ? {7'd0, w_row_ir_flag[0], w_row_ir_flag[1],
                                                                 w_row_ir_flag[2], 22'd0} : 32'd0)
                                        | (w_push ? {10'd0, w_rgb_flag[0], w_rgb_flag[1], w_rgb_flag[2], 19'd0} : 32'd0);
                            if (!w_step_last) begin
                                r_phase <= r_phase + 2'd1;
                            end else if (r_vertex == w_vertices - 2'd1) begin
                                r_done <= 1'b1;
                            end else begin
                                r_vertex <= r_vertex + 2'd1;
                                r_phase  <= 2'd0;
                            end
                        end
                    endcase
                end
            end
        end else begin
            if (i_wr) begin
                if (signed16(i_cn, i_reg_adr)) begin
                    if (i_cn) r_ctrl[i_reg_adr] <= {{16{i_wdat[15]}}, i_wdat[15:0]};
                    else      r_data[i_reg_adr] <= {{16{i_wdat[15]}}, i_wdat[15:0]};
                end else if (unsigned16(i_cn, i_reg_adr)) begin
                    r_data[i_reg_adr] <= {16'd0, i_wdat[15:0]};
                end else if (i_cn) begin
                    r_ctrl[i_reg_adr] <= (i_reg_adr == 5'd31) ? {1'b0, i_wdat[30:12], 12'd0} : i_wdat;
                end else begin
                    case (i_reg_adr)
                        5'd15: begin
                            r_data[12] <= r_data[13];
                            r_data[13] <= r_data[14];
                            r_data[14] <= i_wdat;
                        end
                        5'd28: begin
                            r_data[28] <= {17'd0, i_wdat[14:0]};
                            r_data[9]  <= {20'd0, i_wdat[4:0],   7'd0};
                            r_data[10] <= {20'd0, i_wdat[9:5],   7'd0};
                            r_data[11] <= {20'd0, i_wdat[14:10], 7'd0};
                        end
                        5'd29, 5'd31: ;
                        default: r_data[i_reg_adr] <= i_wdat;
                    endcase
                end
            end
            if (i_cmd_valid) begin
                r_busy     <= 1'b1;
                r_done     <= 1'b0;
                r_count    <= command_cycles(i_cmd[5:0]);
                r_op       <= i_cmd[5:0];
                r_sf       <= i_cmd[19];
                r_lm       <= i_cmd[10];
                r_mx       <= i_cmd[18:17];
                r_vx       <= i_cmd[16:15];
                r_cv       <= i_cmd[14:13];
                r_phase    <= 2'd0;
                r_dstep    <= 2'd0;
                r_vertex   <= 2'd0;
                r_ctrl[31] <= 32'd0;
            end
        end
    end

    assign o_busy = r_busy;

    // The read strobe is not needed: reads are combinational
    wire _unused_ok = &{1'b0, i_rd, i_cmd[24:20], i_cmd[12:11], i_cmd[9:6], 1'b0};

endmodule : ps1_cpu_coprocessor_2
`default_nettype wire
