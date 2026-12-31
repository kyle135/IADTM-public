//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf
//  File:        sample_engine.sv
//  Module:      sample_engine
//  Description:
//      Plays up to VOICES sounds at once from memory and mixes them to stereo. A sound is a row of
//      signed 16-bit samples, played at any pitch, once or in a loop, with a volume for each side that
//      slides to what is asked, so nothing clicks. One pair of samples comes out every PERIOD clocks.
//
//      Each period has two rounds. ASK works out, for each voice, which two samples lie beside its
//      position and reads the 64-bit words that it doesn't hold yet (it keeps two), without waiting.
//      When all have come, MIX goes through the voices again: a straight line between the two samples,
//      times the volumes, added up; then the position and the volumes move on. The pair goes out at
//      the end of the period, so its delay doesn't depend on the memory. If the memory is too slow the
//      last pair stays for another period and STATUS says so.
//
//      Registers (APB, whole words only; narrower writes and other addresses give an error):
//        0x000 ID        RO  "SMPL"
//        0x004 CAP       RO  {PERIOD, 8'd0, VOICES}
//        0x020 CTRL      RW  0: on. Off, the voices stand still and the output is 0
//        0x024 SLIDE     RW  15:0: how far a volume moves in one period at most (64)
//        0x028 KEY_ON    WO  a 1 starts that voice from its first sample
//        0x02C KEY_OFF   WO  a 1 lets that voice slide to silence and stop
//        0x030 PLAYING   RO  voices that play or are about to
//        0x034 STATUS    W1C 0: a period was too short; 1: the memory answered with an error
//        0x038 COUNT     RO  pairs so far
//      and for voice n at 0x100 + 0x20 n:
//        +0x00 START     RW  address of the first sample, even
//        +0x04 LENGTH    RW  23:0: samples, at least 1
//        +0x08 LOOP      RW  31: after the last sample goes on at sample 23:0; 30: starts from silence
//        +0x0C STEP      RW  19:0: samples a period, 4.16 fixed point
//        +0x10 VOLUME    RW  31:16 left, 15:0 right; 0x8000 is as recorded
//      A loop must be longer than 16 samples. VOLUME and STEP may change while the voice plays.
//      A 32-bit word holds the earlier sample in its bits 15:0, as the sprite engine has it.
//
//      The voices take turns, so three multipliers do for all of them.
//
//  Date:        2026-12-30
//---------------------------------------------------------------------------------------
`default_nettype none
module sample_engine
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          VOICES = 16,         // 2 to 16
    parameter int          PERIOD = 2048        // Clocks for a pair of samples
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_clk,               // Clock
    input  wire            i_rst_n,             // Active-low synchronous reset
    //------------------------------------------//---------------------------------------
    // Registers, APB                           // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire            i_psel,
    input  wire            i_penable,
    input  wire            i_pwrite,
    input  wire  [11:0]    i_paddr,
    input  wire  [31:0]    i_pwdata,
    input  wire  [3:0]     i_pstrb,
    output logic           o_pready,
    output logic [31:0]    o_prdata,
    output logic           o_pslverr,
    //------------------------------------------//---------------------------------------
    // Memory, AXI read, one beat a burst       // Descriptions
    //------------------------------------------//---------------------------------------
    output logic [31:0]    o_araddr,            // A multiple of 8
    output logic           o_arvalid,
    input  wire            i_arready,
    input  wire  [63:0]    i_rdata,             // In the order of the addresses
    input  wire  [1:0]     i_rresp,
    input  wire            i_rvalid,
    output logic           o_rready,            // Always 1
    //------------------------------------------//---------------------------------------
    // Sound                                    // Descriptions
    //------------------------------------------//---------------------------------------
    output logic signed [15:0] o_left,
    output logic signed [15:0] o_right,
    output logic           o_valid              // Pulse: a new pair; it stays until the next
);
    //-----------------------------------------------------------------------------------
    // Types and local nets
    //-----------------------------------------------------------------------------------
    localparam int V = $clog2(VOICES);
    localparam int T = $clog2(PERIOD);
    typedef enum logic [3:0] { S_IDLE, S_READ, S_PLACE, S_NEXT, S_SEEK, S_ASK_A, S_ASK_B, S_WAIT,
                               S_TAKE, S_LINE, S_LINE2, S_LOUD, S_ADD, S_MOVE } state_t;
    state_t             r_state;
    logic [T-1:0]       r_clock;
    logic               r_done;                 // This period's sum is ready
    logic [V-1:0]       r_voice;
    wire                w_last = (r_voice == V'(VOICES - 1));
    wire                w_end  = (r_clock == T'(PERIOD - 1));

    // What the program has written
    logic               r_on, r_late, r_error;
    logic [15:0]        r_slide;
    logic [31:0]        r_count;
    logic [31:1]        m_start  [0:VOICES-1];
    logic [23:0]        m_length [0:VOICES-1];
    logic [25:0]        m_loop   [0:VOICES-1];  // {loop, from silence, first sample}
    logic [19:0]        m_step   [0:VOICES-1];
    logic [31:0]        m_volume [0:VOICES-1];
    logic [VOICES-1:0]  r_key_on, r_key_off;

    // The voices
    logic [VOICES-1:0]  r_playing, r_leaving;
    logic [39:0]        m_pos    [0:VOICES-1];  // 24.16
    logic [15:0]        m_left   [0:VOICES-1];  // The volumes now
    logic [15:0]        m_right  [0:VOICES-1];
    logic [28:0]        m_tag    [0:2*VOICES-1]; // The two words that each voice holds
    logic [63:0]        m_word   [0:2*VOICES-1];
    logic [1:0]         r_held   [0:VOICES-1];
    logic [6:0]         m_pick   [0:VOICES-1];  // {no second sample, its word and place, the first's}

    // Of the voice that is on
    logic [31:1]        r_start;
    logic [23:0]        r_length, r_first;
    logic               r_loop, r_soft, r_active, r_none;
    logic [39:0]        r_pos;
    logic [23:0]        r_next;
    logic [30:0]        r_adr_a, r_adr_b;       // In samples
    logic               r_miss_a, r_miss_b, r_slot_a, r_slot_b;
    logic signed [15:0] r_a, r_b, r_s;
    logic signed [16:0] r_diff;
    logic signed [33:0] r_part;
    logic [15:0]        r_vl, r_vr;
    logic [15:0]        r_goal_l, r_goal_r, r_new_l, r_new_r; // Where the volumes go, and how far now
    logic [39:0]        r_new_pos;
    logic               r_over, r_silent;
    logic signed [32:0] r_pl, r_pr;
    logic signed [37:0] r_sum_l, r_sum_r;
    logic [5:0]         r_out;                  // Words on their way
    logic [V:0]         m_where [0:31];         // and where they go
    logic [4:0]         r_wr, r_rd;

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    wire                w_free = !o_arvalid || i_arready;
    wire                w_send = w_free && (((r_state == S_ASK_A) && r_miss_a) || ((r_state == S_ASK_B) && r_miss_b));
    wire                w_slot = (r_state == S_ASK_A) ? r_slot_a : r_slot_b;
    wire  [28:0]        w_word_a = r_adr_a[30:2];
    wire  [28:0]        w_word_b = r_adr_b[30:2];
    wire  [28:0]        w_tag0 = m_tag[{r_voice, 1'b0}];
    wire  [28:0]        w_tag1 = m_tag[{r_voice, 1'b1}];
    wire  [1:0]         w_hit_a = r_held[r_voice] & {w_tag1 == w_word_a, w_tag0 == w_word_a};
    wire  [1:0]         w_hit_b = r_held[r_voice] & {w_tag1 == w_word_b, w_tag0 == w_word_b};
    wire                w_same = (w_word_a == w_word_b) || r_none;
    logic               c_slot_a;
    assign o_rready = 1'b1;

    wire                w_access = i_psel && i_penable && !o_pready;
    wire                w_of_voice = (i_paddr[11:9] == 3'b000 && i_paddr[8]) || (i_paddr[11:8] == 4'h2);
    wire  [3:0]         w_index = 4'(i_paddr[9:5] - 5'd8);
    wire                w_known = w_of_voice ? (({1'b0, w_index} < 5'(VOICES)) && (i_paddr[4:2] <= 3'd4))
                                             : ((i_paddr[11:2] <= 10'h001) || ((i_paddr[11:2] >= 10'h008) && (i_paddr[11:2] <= 10'h00E)));
    wire                w_write = w_access && i_pwrite && w_known && (i_pstrb == 4'hF);
    wire  [V-1:0]       w_reg_voice = w_index[V-1:0];
    wire                w_unused = &{1'b0, i_paddr[1:0], r_soft};

    logic [VOICES-1:0]  c_taken, c_on, c_off;
    always_comb begin : KEYS
        c_taken = '0;
        c_taken[r_voice] = (r_state == S_READ);
        c_on  = (w_write && (i_paddr[11:2] == 10'h00A)) ? i_pwdata[VOICES-1:0] : '0;
        c_off = (w_write && (i_paddr[11:2] == 10'h00B)) ? i_pwdata[VOICES-1:0] : '0;
    end : KEYS

    always_comb begin : SLOTS                   // The first sample's word takes the place that the second's doesn't
        if      (w_hit_a != 2'b00)            c_slot_a = w_hit_a[1];
        else if (!w_same && w_hit_b != 2'b00) c_slot_a = w_hit_b[0];
        else                                  c_slot_a = 1'b0;
    end : SLOTS

    function automatic logic [15:0] slide(input logic [15:0] now, input logic [15:0] goal, input logic [15:0] by);
        if (now < goal) return ((goal - now) > by) ? now + by : goal;
        else            return ((now - goal) > by) ? now - by : goal;
    endfunction

    function automatic logic signed [15:0] limit(input logic signed [37:0] sum);
        logic signed [22:0] s;
        s = 23'(sum >>> 15);
        if      (s >  23'sd32767) return 16'sh7FFF;
        else if (s < -23'sd32768) return 16'sh8000;
        else                      return s[15:0];
    endfunction

    wire  [6:0]         w_pick   = m_pick[r_voice];
    wire  [63:0]        w_take_a = m_word[{r_voice, w_pick[2]}];
    wire  [63:0]        w_take_b = m_word[{r_voice, w_pick[5]}];
    wire  [31:0]        w_goal   = r_leaving[r_voice] ? 32'd0 : m_volume[r_voice];

    //-----------------------------------------------------------------------------------
    // The two rounds
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : ROUNDS
        o_valid <= 1'b0;
        if (!i_rst_n) begin
            r_state   <= S_IDLE;
            r_clock   <= '0;
            r_done    <= 1'b0;
            r_playing <= '0;
            r_leaving <= '0;
            r_key_on  <= '0;
            r_key_off <= '0;
            r_count   <= 32'd0;
            r_late    <= 1'b0;
            r_error   <= 1'b0;
            r_out     <= 6'd0;
            r_wr      <= 5'd0;
            r_rd      <= 5'd0;
            o_arvalid <= 1'b0;
            o_left    <= 16'sd0;
            o_right   <= 16'sd0;
            for (int i = 0; i < VOICES; i++) r_held[i] <= 2'b00;
        end
        else begin
            r_clock <= w_end ? '0 : r_clock + 1'b1;
            if (w_free) o_arvalid <= w_send;
            r_out <= r_out + 6'(w_send) - 6'(i_rvalid);
            if (w_send) begin
                o_araddr       <= {(r_state == S_ASK_A) ? w_word_a : w_word_b, 3'b000};
                m_where[r_wr]  <= {r_voice, w_slot};
                r_wr           <= r_wr + 5'd1;
            end
            if (i_rvalid) begin
                r_rd <= r_rd + 5'd1;
                if (i_rresp != 2'b00) r_error <= 1'b1;
            end

            case (r_state)
                S_IDLE: r_voice <= '0;
                S_READ: begin
                    r_start  <= m_start[r_voice];
                    r_length <= m_length[r_voice];
                    {r_loop, r_soft, r_first} <= m_loop[r_voice];
                    r_active <= r_playing[r_voice] || r_key_on[r_voice];
                    r_pos    <= r_key_on[r_voice] ? 40'd0 : m_pos[r_voice];
                    if (r_key_on[r_voice]) begin
                        r_playing[r_voice] <= 1'b1;
                        r_leaving[r_voice] <= 1'b0;
                        r_held[r_voice]    <= 2'b00;
                        m_pos[r_voice]     <= 40'd0;
                        m_left[r_voice]    <= m_loop[r_voice][24] ? 16'd0 : m_volume[r_voice][31:16];
                        m_right[r_voice]   <= m_loop[r_voice][24] ? 16'd0 : m_volume[r_voice][15:0];
                    end
                    if (r_key_off[r_voice]) r_leaving[r_voice] <= 1'b1;
                    r_state <= S_PLACE;
                end
                S_PLACE: begin
                    r_none  <= (r_pos[39:16] + 24'd1 >= r_length) && !r_loop;
                    r_next  <= (r_pos[39:16] + 24'd1 >= r_length) ? r_first : r_pos[39:16] + 24'd1;
                    r_adr_a <= r_start + 31'(r_pos[39:16]);
                    r_state <= S_NEXT;
                    if (!r_active) begin
                        r_voice <= w_last ? '0 : r_voice + 1'b1;
                        r_state <= w_last ? S_WAIT : S_READ;
                    end
                end
                S_NEXT: begin
                    r_adr_b <= r_start + 31'(r_next);
                    r_state <= S_SEEK;
                end
                S_SEEK: begin
                    r_slot_a <= c_slot_a;
                    r_slot_b <= w_same ? c_slot_a : !c_slot_a;
                    r_miss_a <= (w_hit_a == 2'b00);
                    r_miss_b <= !w_same && (w_hit_b == 2'b00);
                    m_pick[r_voice] <= {r_none, w_same ? c_slot_a : !c_slot_a, r_adr_b[1:0], c_slot_a, r_adr_a[1:0]};
                    r_state  <= S_ASK_A;
                end
                S_ASK_A: if (w_free || !r_miss_a) begin
                    if (r_miss_a) begin
                        m_tag[{r_voice, r_slot_a}]  <= w_word_a;
                        r_held[r_voice][r_slot_a]   <= 1'b1;
                    end
                    r_state <= S_ASK_B;
                end
                S_ASK_B: if (w_free || !r_miss_b) begin
                    if (r_miss_b) begin
                        m_tag[{r_voice, r_slot_b}]  <= w_word_b;
                        r_held[r_voice][r_slot_b]   <= 1'b1;
                    end
                    r_voice <= w_last ? '0 : r_voice + 1'b1;
                    r_state <= w_last ? S_WAIT : S_READ;
                end
                S_WAIT: begin
                    r_sum_l <= '0;
                    r_sum_r <= '0;
                    if (r_out == 6'd0) r_state <= S_TAKE;
                end
                S_TAKE: begin
                    r_a      <= w_take_a[16*w_pick[1:0] +: 16];
                    r_b      <= w_pick[6] ? 16'sd0 : w_take_b[16*w_pick[4:3] +: 16];
                    r_pos    <= m_pos[r_voice];
                    r_length <= m_length[r_voice];
                    {r_loop, r_soft, r_first} <= m_loop[r_voice];
                    r_vl     <= m_left[r_voice];
                    r_vr     <= m_right[r_voice];
                    r_goal_l <= w_goal[31:16];
                    r_goal_r <= w_goal[15:0];
                    r_state  <= S_LINE;
                    if (!r_playing[r_voice]) begin
                        r_voice <= w_last ? '0 : r_voice + 1'b1;
                        r_state <= w_last ? S_IDLE : S_TAKE;
                        r_done  <= w_last;
                    end
                end
                S_LINE: begin
                    r_diff  <= 17'(r_b) - 17'(r_a);
                    r_new_l <= slide(r_vl, r_goal_l, r_slide);
                    r_new_r <= slide(r_vr, r_goal_r, r_slide);
                    r_new_pos <= r_pos + {20'd0, m_step[r_voice]};
                    r_state <= S_LINE2;
                end
                S_LINE2: begin
                    r_part  <= r_diff * $signed({1'b0, r_pos[15:0]});
                    r_over   <= (r_new_pos[39:16] >= r_length);
                    r_silent <= r_leaving[r_voice] && (r_new_l == 16'd0) && (r_new_r == 16'd0);
                    r_state <= S_LOUD;
                end
                S_LOUD: begin                   // The sum lies between the two samples, so 16 bits hold it
                    r_s     <= 16'(18'(r_a) + 18'(r_part >>> 16));
                    if (r_over) r_new_pos[39:16] <= r_new_pos[39:16] - (r_length - r_first);
                    r_state <= S_ADD;
                end
                S_ADD: begin
                    r_pl    <= r_s * $signed({1'b0, r_vl});
                    r_pr    <= r_s * $signed({1'b0, r_vr});
                    r_state <= S_MOVE;
                end
                S_MOVE: begin
                    r_sum_l <= r_sum_l + 38'(r_pl);
                    r_sum_r <= r_sum_r + 38'(r_pr);
                    m_left[r_voice]  <= r_new_l;
                    m_right[r_voice] <= r_new_r;
                    m_pos[r_voice]   <= r_new_pos;
                    if ((r_over && !r_loop) || r_silent) r_playing[r_voice] <= 1'b0;
                    r_voice <= w_last ? '0 : r_voice + 1'b1;
                    r_state <= w_last ? S_IDLE : S_TAKE;
                    r_done  <= w_last;
                end
                default: r_state <= S_IDLE;
            endcase

            if (w_end) begin
                if (r_on && !r_done && (r_state != S_IDLE)) r_late <= 1'b1;
                else begin
                    o_left  <= (r_on && r_done) ? limit(r_sum_l) : 16'sd0;
                    o_right <= (r_on && r_done) ? limit(r_sum_r) : 16'sd0;
                    o_valid <= 1'b1;
                    r_count <= r_count + 32'd1;
                    r_done  <= 1'b0;
                    if (r_on) r_state <= S_READ;
                end
            end

            // A key stays pressed until its voice's turn. Off and then on: on; on and then off: both
            r_key_on  <= (r_key_on  & ~c_taken) | c_on;
            r_key_off <= (r_key_off & ~c_taken & ~c_on) | c_off;
            if (w_write && (i_paddr[11:2] == 10'h00D)) begin
                if (i_pwdata[0]) r_late  <= 1'b0;
                if (i_pwdata[1]) r_error <= 1'b0;
            end
        end
    end : ROUNDS

    always_ff @(posedge i_clk) begin : WORDS
        if (i_rvalid) m_word[m_where[r_rd]] <= i_rdata;
    end : WORDS

    //-----------------------------------------------------------------------------------
    // Registers
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : REGISTERS
        o_pready <= i_rst_n && w_access;
        if (w_access) begin
            o_pslverr <= !w_known || (i_pwrite && (i_pstrb != 4'hF));
            o_prdata  <= 32'd0;
            if (w_known && w_of_voice)
                case (i_paddr[4:2])
                    3'd0:    o_prdata <= {m_start[w_reg_voice], 1'b0};
                    3'd1:    o_prdata <= {8'd0, m_length[w_reg_voice]};
                    3'd2:    o_prdata <= {m_loop[w_reg_voice][25:24], 6'd0, m_loop[w_reg_voice][23:0]};
                    3'd3:    o_prdata <= {12'd0, m_step[w_reg_voice]};
                    default: o_prdata <= m_volume[w_reg_voice];
                endcase
            else if (w_known)
                case (i_paddr[5:2])
                    4'h0:    o_prdata <= "SMPL";
                    4'h1:    o_prdata <= {16'(PERIOD), 8'd0, 8'(VOICES)};
                    4'h8:    o_prdata <= {31'd0, r_on};
                    4'h9:    o_prdata <= {16'd0, r_slide};
                    4'hC:    o_prdata <= 32'(r_playing | r_key_on);
                    4'hD:    o_prdata <= {30'd0, r_error, r_late};
                    4'hE:    o_prdata <= r_count;
                    default: ;
                endcase
        end
        if (!i_rst_n) begin
            r_on    <= 1'b0;
            r_slide <= 16'd64;
        end
        else if (w_write && !w_of_voice) begin
            if (i_paddr[5:2] == 4'h8) r_on    <= i_pwdata[0];
            if (i_paddr[5:2] == 4'h9) r_slide <= i_pwdata[15:0];
        end
        if (w_write && w_of_voice)
            case (i_paddr[4:2])
                3'd0:    m_start [w_reg_voice] <= i_pwdata[31:1];
                3'd1:    m_length[w_reg_voice] <= i_pwdata[23:0];
                3'd2:    m_loop  [w_reg_voice] <= {i_pwdata[31:30], i_pwdata[23:0]};
                3'd3:    m_step  [w_reg_voice] <= i_pwdata[19:0];
                default: m_volume[w_reg_voice] <= i_pwdata;
            endcase
    end : REGISTERS

endmodule : sample_engine
`default_nettype wire
