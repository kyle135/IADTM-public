//---------------------------------------------------------------------------------------
// File Name: ps1_timers.sv
// Company:   IADTM (Its All Digital To Me)
// Author:    Kyle D. Gilsdorf
// SPDX-License-Identifier: CERN-OHL-P-2.0
// Project:   PS1 FPGA
// Description: PS1 root counters (timers 0-2)
//      Three 16-bit counters at 0x1F801100 + 0x10*n, each with its current value
//      (+0), mode (+4) and target (+8) in the low halfword of a word; the upper
//      halfword and +0xC read 0. Timer 0 counts the system clock or the GPU's dot
//      clock and synchronizes to hblank; timer 1 counts the system clock or hblanks
//      and synchronizes to vblank; timer 2 counts the system clock or a free-running
//      system clock / 8. Each raises one interrupt (I_STAT bits 4-6).
//
//      Mode register: bit 0 sync enable, bits 1-2 sync mode, 3 reset at target
//      (ZRET), 4 IRQ at target, 5 IRQ at FFFFh, 6 repeat (0 = one-shot), 7 toggle
//      (0 = pulse), 8 timers 0/1 external clock, 9 timer 2 divide by 8, 10 interrupt
//      request (0 = requested; read only), 11 reached target, 12 reached FFFFh (read
//      only, cleared by reading the mode register). Behavior follows psx-spx, with
//      DuckStation's choices where psx-spx is silent. Everything below happens at an
//      edge of i_clk, the system clock:
//        * A write to the counter or the mode register (which also zeroes the
//          counter, sets bit 10 and re-arms one-shot mode) holds the new value for
//          two cycles: the next edge does not count.
//        * An increment that makes the counter equal the target is a target event
//          (as is a wrap to 0 with target 0, and a mode write with target 0). With
//          ZRET set and a target of 1-FFFEh the counter reads the target for one
//          cycle and then 0 for two, so the period is target + 2.
//        * The step from FFFFh to 0 is an FFFFh event; 0 lasts one cycle.
//        * An enabled event raises the interrupt if repeat is set or none has been
//          raised since the mode write. In pulse mode bit 10 reads 0 (and o_irq is
//          high) for one cycle; in toggle mode bit 10 inverts, and o_irq is its
//          inverse, so I_STAT latches every second event.
//        * Sync (timers 0/1, gate = hblank/vblank): mode 0 pauses while the gate is
//          high, 1 zeroes the counter as the gate falls, 2 zeroes it as the gate rises
//          and counts only while it is high, 3 counts only while it is high and clears
//          bit 0 (free run from then on) as it falls. Timer 2: modes 0 and 3 stop the
//          counter, 1 and 2 run freely.
//        * External clocks count rising edges of the dot clock and of hblank; a
//          rising edge on the hold edge is lost.
//      An access commits on its first cycle (the CPU always leaves an idle cycle
//      between accesses), so a read returns the state before that edge.
//
//      The GPU timing inputs share i_clk; until Gate 5 the top level ties them low.
//---------------------------------------------------------------------------------------
`default_nettype none
module ps1_timers
(   //----------------------------------//-----------------------------------------------
    // Global signals                   // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_clk,          // System clock
    input  wire         i_rst_n,        // Active-low reset
    //----------------------------------//-----------------------------------------------
    // CPU system bus (slave)           // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_sel,          // Chip select (0x1F801100-0x1F80112F)
    input  wire  [ 5:2] i_adr,          // Word offset from 0x1F801100
    input  wire  [31:0] i_wdat,         // Write data
    input  wire  [ 3:0] i_byte_en,      // Byte-lane enables
    input  wire         i_we,           // Write enable
    input  wire         i_re,           // Read enable
    output logic [31:0] o_rdat,         // Read data
    output logic        o_ack,          // Access-complete strobe
    //----------------------------------//-----------------------------------------------
    // GPU timing                       // Descriptions
    //----------------------------------//-----------------------------------------------
    input  wire         i_dot,          // Dot clock (timer 0 external clock)
    input  wire         i_hblank,       // Horizontal blank (timer 0 gate, timer 1 clock)
    input  wire         i_vblank,       // Vertical blank (timer 1 gate)
    //----------------------------------//-----------------------------------------------
    // Interrupts                       // Descriptions
    //----------------------------------//-----------------------------------------------
    output wire  [ 2:0] o_irq           // IRQ4-6 (I_STAT bits 4-6), active high
);

    localparam logic [1:0] REG_COUNT  = 2'd0;
    localparam logic [1:0] REG_MODE   = 2'd1;
    localparam logic [1:0] REG_TARGET = 2'd2;

    // Mode register bits
    localparam int M_SYNC   = 0;
    localparam int M_ZRET   = 3;
    localparam int M_IRQ_T  = 4;
    localparam int M_IRQ_M  = 5;
    localparam int M_REPEAT = 6;
    localparam int M_TOGGLE = 7;
    localparam int M_EXT    = 8;        // timers 0/1
    localparam int M_DIV8   = 9;        // timer 2

    logic [15:0] r_count  [0:2];
    logic [ 9:0] r_mode   [0:2];        // the writable bits 0-9
    logic [15:0] r_target [0:2];
    logic [ 2:0] r_reached_target;      // mode bit 11
    logic [ 2:0] r_reached_max;         // mode bit 12
    logic [ 2:0] r_intf;                // mode bit 10 (0 = interrupt requested)
    logic [ 2:0] r_irq_done;            // an interrupt was raised since the mode write
    logic [ 2:0] r_hold;                // the next edge does not count
    logic [ 2:0] r_zero;                // reached the target with ZRET: 0 at the next edge
    logic [ 2:0] r_div8;                // free-running system clock / 8 prescaler
    logic        r_dot_last;
    logic        r_hblank_last;
    logic        r_vblank_last;

    logic [15:0] w_count_next  [0:2];
    logic [ 9:0] w_mode_next   [0:2];
    logic [15:0] w_target_next [0:2];
    logic [ 2:0] w_reached_target_next;
    logic [ 2:0] w_reached_max_next;
    logic [ 2:0] w_intf_next;
    logic [ 2:0] w_irq_done_next;
    logic [ 2:0] w_hold_next;
    logic [ 2:0] w_zero_next;
    logic [31:0] w_rdat;

    wire         w_access    = i_sel && (i_we || i_re);
    wire         w_commit    = w_access && !o_ack;          // first cycle of the access
    wire  [ 1:0] w_timer     = i_adr[5:4];
    wire  [ 1:0] w_reg       = i_adr[3:2];
    // A write must enable a lane of the low halfword; lanes 2-3 hold no register bits
    wire         w_write     = w_commit && i_we && (i_byte_en[1:0] != 2'b00);
    wire  [15:0] w_lanes     = {{8{i_byte_en[1]}}, {8{i_byte_en[0]}}};
    wire         w_dot_rise    = i_dot && !r_dot_last;
    wire         w_hblank_rise = i_hblank && !r_hblank_last;
    wire         w_hblank_fall = !i_hblank && r_hblank_last;
    wire         w_vblank_rise = i_vblank && !r_vblank_last;
    wire         w_vblank_fall = !i_vblank && r_vblank_last;
    wire         w_div8_tick   = (r_div8 == 3'd7);

    // Inputs the counters ignore
    wire w_unused = &{1'b0, i_wdat[31:16], i_byte_en[3:2], w_lanes[15:10]};

    assign o_irq = ~r_intf;

    //-----------------------------------------------------------------------------------
    // Next state of each counter
    //-----------------------------------------------------------------------------------
    always_comb begin
        for (int n = 0; n < 3; n++) begin
            logic        sel;
            logic        wr_count;
            logic        wr_mode;
            logic        wr_target;
            logic        rd_mode;
            logic        gate;
            logic        gate_rise;
            logic        gate_fall;
            logic        ext_tick;
            logic        use_ext;
            logic        run;
            logic        sync_zero;
            logic        tick;
            logic        target_hit;
            logic        max_hit;
            logic        fire;
            logic [ 9:0] mode_data;

            sel       = w_commit && (w_timer == 2'(n));
            wr_count  = sel && w_write && (w_reg == REG_COUNT);
            wr_mode   = sel && w_write && (w_reg == REG_MODE);
            wr_target = sel && w_write && (w_reg == REG_TARGET);
            rd_mode   = sel && i_re && (w_reg == REG_MODE);

            case (n)
                0: begin
                    gate = i_hblank; gate_rise = w_hblank_rise; gate_fall = w_hblank_fall;
                    ext_tick = w_dot_rise;    use_ext = r_mode[n][M_EXT];
                end
                1: begin
                    gate = i_vblank; gate_rise = w_vblank_rise; gate_fall = w_vblank_fall;
                    ext_tick = w_hblank_rise; use_ext = r_mode[n][M_EXT];
                end
                default: begin
                    gate = 1'b0; gate_rise = 1'b0; gate_fall = 1'b0;
                    ext_tick = w_div8_tick;   use_ext = r_mode[n][M_DIV8];
                end
            endcase

            w_count_next[n]  = r_count[n];
            w_mode_next[n]   = r_mode[n];
            w_target_next[n] = r_target[n];
            w_hold_next[n]   = 1'b0;
            w_zero_next[n]   = 1'b0;
            target_hit       = 1'b0;
            max_hit          = 1'b0;
            mode_data        = 10'd0;

            // Synchronization
            run       = 1'b1;
            sync_zero = 1'b0;
            if (r_mode[n][M_SYNC]) begin
                if (n == 2) begin
                    run = (r_mode[n][2:1] == 2'd1) || (r_mode[n][2:1] == 2'd2);
                end else begin
                    case (r_mode[n][2:1])
                        2'd0: run = !gate;
                        2'd1: sync_zero = gate_fall;
                        2'd2: begin
                            run       = gate;
                            sync_zero = gate_rise;
                        end
                        default: begin
                            run = gate;
                            if (gate_fall) w_mode_next[n][M_SYNC] = 1'b0;
                        end
                    endcase
                end
            end
            tick = run && (use_ext ? ext_tick : 1'b1);

            // Counter
            if (wr_mode) begin
                mode_data       = (r_mode[n] & ~w_lanes[9:0]) | (i_wdat[9:0] & w_lanes[9:0]);
                w_mode_next[n]  = mode_data;
                w_count_next[n] = 16'd0;
                w_hold_next[n]  = 1'b1;
                target_hit      = (r_target[n] == 16'd0);
            end else if (wr_count) begin
                w_count_next[n] = (r_count[n] & ~w_lanes) | (i_wdat[15:0] & w_lanes);
                w_hold_next[n]  = 1'b1;
            end else if (r_zero[n]) begin
                w_count_next[n] = 16'd0;
                w_hold_next[n]  = 1'b1;
            end else if (sync_zero) begin
                w_count_next[n] = 16'd0;
            end else if (!r_hold[n] && tick) begin
                w_count_next[n] = r_count[n] + 16'd1;
                max_hit         = (r_count[n] == 16'hFFFF);
                target_hit      = (w_count_next[n] == r_target[n]);
                w_zero_next[n]  = target_hit && r_mode[n][M_ZRET]
                                  && (r_target[n] != 16'h0000) && (r_target[n] != 16'hFFFF);
            end
            if (wr_target) begin
                w_target_next[n] = (r_target[n] & ~w_lanes) | (i_wdat[15:0] & w_lanes);
            end

            // Flags: reading the mode register clears them after returning them
            w_reached_target_next[n] = (r_reached_target[n] && !rd_mode) || target_hit;
            w_reached_max_next[n]    = (r_reached_max[n] && !rd_mode) || max_hit;

            // Interrupt
            if (wr_mode) begin
                fire                  = target_hit && w_mode_next[n][M_IRQ_T];
                w_irq_done_next[n]    = fire;
                w_intf_next[n]        = !fire;
            end else begin
                fire = ((target_hit && r_mode[n][M_IRQ_T]) || (max_hit && r_mode[n][M_IRQ_M]))
                       && (!r_irq_done[n] || r_mode[n][M_REPEAT]);
                w_irq_done_next[n]    = r_irq_done[n] || fire;
                w_intf_next[n]        = r_mode[n][M_TOGGLE] ? (r_intf[n] ^ fire) : !fire;
            end
        end
    end

    //-----------------------------------------------------------------------------------
    // Read data
    //-----------------------------------------------------------------------------------
    always_comb begin
        w_rdat = 32'd0;
        if (w_timer != 2'd3) begin
            case (w_reg)
                REG_COUNT:  w_rdat = {16'd0, r_count[w_timer]};
                REG_MODE:   w_rdat = {19'd0, r_reached_max[w_timer], r_reached_target[w_timer],
                                      r_intf[w_timer], r_mode[w_timer]};
                REG_TARGET: w_rdat = {16'd0, r_target[w_timer]};
                default:    w_rdat = 32'd0;
            endcase
        end
    end

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk or negedge i_rst_n) begin
        if (!i_rst_n) begin
            for (int n = 0; n < 3; n++) begin
                r_count[n]  <= 16'd0;
                r_mode[n]   <= 10'd0;
                r_target[n] <= 16'd0;
            end
            r_reached_target <= 3'd0;
            r_reached_max    <= 3'd0;
            r_intf           <= 3'b111;
            r_irq_done       <= 3'd0;
            r_hold           <= 3'd0;
            r_zero           <= 3'd0;
            r_div8           <= 3'd0;
            r_dot_last       <= 1'b0;
            r_hblank_last    <= 1'b0;
            r_vblank_last    <= 1'b0;
            o_ack            <= 1'b0;
            o_rdat           <= 32'd0;
        end else begin
            for (int n = 0; n < 3; n++) begin
                r_count[n]  <= w_count_next[n];
                r_mode[n]   <= w_mode_next[n];
                r_target[n] <= w_target_next[n];
            end
            r_reached_target <= w_reached_target_next;
            r_reached_max    <= w_reached_max_next;
            r_intf           <= w_intf_next;
            r_irq_done       <= w_irq_done_next;
            r_hold           <= w_hold_next;
            r_zero           <= w_zero_next;
            r_div8           <= r_div8 + 3'd1;
            r_dot_last       <= i_dot;
            r_hblank_last    <= i_hblank;
            r_vblank_last    <= i_vblank;
            o_ack            <= w_access;
            if (w_commit && i_re) begin
                o_rdat <= w_rdat;
            end
        end
    end

endmodule : ps1_timers
`default_nettype wire
