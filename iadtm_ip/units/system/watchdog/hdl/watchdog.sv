//---------------------------------------------------------------------------------------
//  Copyright (c) 2026 It's All Digital to Me
//  SPDX-License-Identifier: CERN-OHL-P-2.0
//  Company:     It's All Digital to Me
//  Author:      Kyle D. Gilsdorf (Kyle.Gilsdorf@asu.edu)
//  File:        watchdog.sv
//  Module:      watchdog
//  Description:
//      System watchdog (IADTM_1000 roadmap REL-02) on the always-on reference clock,
//      so it keeps counting when the system clock or the CPU hangs. Two-stage
//      escalation: if software does not service it within TIMEOUT ticks it raises an
//      interrupt (bark); if it is still not serviced within BITE further ticks it
//      requests a system reset (bite) for RST_PULSE cycles. Servicing is a keyed
//      two-write sequence; a wrong key, or service before WINDOW ticks in window
//      mode, bites at once. A lock bit freezes the configuration until reset. Sticky
//      status bits record why it bit, and a saturating counter how often; both
//      survive the reset it requests when i_rst_n comes from the power-on reset.
//
//  Date:        2026-12-05
//---------------------------------------------------------------------------------------
`default_nettype none
module watchdog
#(  //------------------------------------------//---------------------------------------
    // Parameters                               // Descriptions
    //------------------------------------------//---------------------------------------
    parameter int          CW              = 32,     // Counter / timeout width, 8..32
    parameter int          PS              = 0,      // Tick = 2**PS reference cycles
    parameter int          RST_PULSE       = 4,      // Reset-request length (cycles)
    parameter bit          EN_AT_RESET     = 1'b0,   // Running out of reset
    parameter longint      TIMEOUT_DEFAULT = 1 << 20,// Bark timeout after reset (ticks)
    parameter longint      BITE_DEFAULT    = 1 << 16 // Bite timeout after reset (ticks)
)  (//------------------------------------------//---------------------------------------
    // Clocks and resets                        // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_clk,            // Always-on reference clock
    // i_rst_n also resets the reused two_stage_synchronizer, which still uses the
    // legacy async reset (CODING_STANDARDS.md section 15).
    /* verilator lint_off SYNCASYNCNET */
    input  wire               i_rst_n,          // Reset, active low, synchronous (POR)
    /* verilator lint_on SYNCASYNCNET */
    //------------------------------------------//---------------------------------------
    // Control                                  // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_dbg_halt,       // CPU halted by the debugger (async)
    //------------------------------------------//---------------------------------------
    // APB slave                                // Descriptions
    //------------------------------------------//---------------------------------------
    input  wire               i_psel,           // Select
    input  wire               i_penable,        // Access phase
    input  wire               i_pwrite,         // Write
    input  wire  [7:0]        i_paddr,          // Byte address (word aligned)
    input  wire  [31:0]       i_pwdata,         // Write data
    output logic              o_pready,         // Ready (no wait states)
    output logic [31:0]       o_prdata,         // Read data
    output logic              o_pslverr,        // Error: bad address or locked
    //------------------------------------------//---------------------------------------
    // Outputs                                  // Descriptions
    //------------------------------------------//---------------------------------------
    output logic              o_irq,            // Bark interrupt (level)
    output logic              o_rst_req         // Reset request (RST_PULSE cycles)
);

    //-----------------------------------------------------------------------------------
    //  Local parameters
    //-----------------------------------------------------------------------------------
    localparam logic [15:0] ID_MAGIC  = 16'h5744;   // "WD"
    localparam logic [7:0]  KEY_ARM   = 8'hA5;      // First service write
    localparam logic [7:0]  KEY_SVC   = 8'h5A;      // Second service write
    localparam int          PW        = (PS > 0) ? PS : 1;
    localparam int          RW        = $clog2(RST_PULSE + 1);
    // Register offsets (byte addresses)
    localparam logic [7:0]  A_ID      = 8'h00;      // RO  identification
    localparam logic [7:0]  A_CTRL    = 8'h04;      // RW  control / lock
    localparam logic [7:0]  A_TIMEOUT = 8'h08;      // RW  bark timeout
    localparam logic [7:0]  A_BITE    = 8'h0C;      // RW  bite timeout
    localparam logic [7:0]  A_WINDOW  = 8'h10;      // RW  earliest service
    localparam logic [7:0]  A_SERVICE = 8'h14;      // WO  service keys
    localparam logic [7:0]  A_COUNT   = 8'h18;      // RO  counter and stage
    localparam logic [7:0]  A_STATUS  = 8'h1C;      // W1C status, bite count
    // CTRL bits
    localparam int          B_EN      = 0;          // Enable
    localparam int          B_WIN     = 1;          // Window mode
    localparam int          B_FREEZE  = 2;          // Freeze while i_dbg_halt
    localparam int          B_IRQEN   = 3;          // Bark interrupt enable
    localparam int          B_LOCK    = 31;         // Lock configuration until reset
    // STATUS bits
    localparam int          S_BARK    = 0;          // Bark pending
    localparam int          S_TIMEOUT = 1;          // Bit on timeout
    localparam int          S_BADKEY  = 2;          // Bit on a wrong service key
    localparam int          S_EARLY   = 3;          // Bit on service inside the window

    //-----------------------------------------------------------------------------------
    // Local nets
    //-----------------------------------------------------------------------------------
    // Registered
    logic                   r_en;               // Enable
    logic                   r_win;              // Window mode
    logic                   r_freeze;           // Freeze while halted
    logic                   r_irq_en;           // Interrupt enable
    logic                   r_lock;             // Configuration locked
    logic [CW-1:0]          r_timeout;          // Bark timeout (ticks)
    logic [CW-1:0]          r_bite;             // Bite timeout (ticks)
    logic [CW-1:0]          r_window;           // Earliest service (ticks)
    logic [CW-1:0]          r_cnt;              // Ticks in the current stage
    logic                   r_stage;            // 0 before bark, 1 after
    logic                   r_armed;            // First key received
    logic [PW-1:0]          r_pre;              // Prescaler
    logic [RW-1:0]          r_pulse;            // Reset-request cycles left
    logic                   r_bark;             // Bark pending
    logic [2:0]             r_why;              // Bite reasons: timeout, key, early
    logic [7:0]             r_bites;            // Bites, saturating

    // Wire / connectivity
    wire                    w_halt_s;           // i_dbg_halt on i_clk

    // Combinational
    logic                   c_tick;             // Prescaled tick
    logic                   c_count;            // Counter advances this cycle
    logic                   c_apb_wr;           // APB write access
    logic                   c_cfg_wr;           // Write to a configuration register
    logic                   c_cfg_ok;           // ... and it is allowed
    logic                   c_svc_wr;           // Write to SERVICE while enabled
    logic                   c_svc_ok;           // Correct second key, outside window
    logic                   c_bad_key;          // Wrong key
    logic                   c_early;            // Correct key inside the window
    logic                   c_bark;             // Bark timeout reached
    logic                   c_bite_to;          // Bite timeout reached
    logic                   c_fire;             // Bite this cycle

    //-----------------------------------------------------------------------------------
    // Continuous assignments and combinational logic
    //-----------------------------------------------------------------------------------
    assign c_tick      = (PS == 0) ? 1'b1 : &r_pre;
    assign c_count     = r_en && (r_pulse == '0) && c_tick && !(r_freeze && w_halt_s);
    // A limit of 0 behaves as 1
    assign c_bark      = c_count && !r_stage && (r_cnt + 1'b1 >= r_timeout);
    assign c_bite_to   = c_count &&  r_stage && (r_cnt + 1'b1 >= r_bite);

    assign c_apb_wr  = i_psel & i_penable & i_pwrite;
    assign c_cfg_wr  = c_apb_wr && (i_paddr == A_CTRL   || i_paddr == A_TIMEOUT ||
                                    i_paddr == A_BITE   || i_paddr == A_WINDOW);
    assign c_cfg_ok  = c_cfg_wr && !r_lock;
    assign c_svc_wr  = c_apb_wr && (i_paddr == A_SERVICE) && r_en && (r_pulse == '0);
    assign c_bad_key = c_svc_wr && !((!r_armed && i_pwdata[7:0] == KEY_ARM) ||
                                     ( r_armed && i_pwdata[7:0] == KEY_SVC));
    assign c_early   = c_svc_wr && r_armed && (i_pwdata[7:0] == KEY_SVC) &&
                       r_win && !r_stage && (r_cnt < r_window);
    assign c_svc_ok  = c_svc_wr && r_armed && (i_pwdata[7:0] == KEY_SVC) && !c_early;
    assign c_fire    = c_bite_to || c_bad_key || c_early;

    always_comb begin : APB_RESPONSE
        o_pready  = 1'b1;
        o_prdata  = '0;
        o_pslverr = 1'b0;
        if (i_psel && i_penable) begin
            case (i_paddr)
                A_ID:      o_prdata = {ID_MAGIC, 8'(PS), 8'(CW)};
                A_CTRL:    o_prdata = {r_lock, 27'd0, r_irq_en, r_freeze, r_win, r_en};
                A_TIMEOUT: o_prdata = 32'(r_timeout);
                A_BITE:    o_prdata = 32'(r_bite);
                A_WINDOW:  o_prdata = 32'(r_window);
                A_SERVICE: o_prdata = '0;
                A_COUNT:   o_prdata = 32'(r_cnt);
                A_STATUS:  o_prdata = {16'd0, r_bites, 3'd0, r_stage, r_why, r_bark};
                default:   o_pslverr = 1'b1;
            endcase
            if (i_pwrite && (i_paddr == A_ID || i_paddr == A_COUNT)) o_pslverr = 1'b1;
            if (c_cfg_wr && r_lock)                                o_pslverr = 1'b1;
            if (i_pwrite)                                          o_prdata  = '0;
        end
    end : APB_RESPONSE

    assign o_irq     = r_bark & r_irq_en;
    assign o_rst_req = (r_pulse != '0);

    //-----------------------------------------------------------------------------------
    // Sequential logic
    //-----------------------------------------------------------------------------------
    always_ff @(posedge i_clk) begin : CONFIG
        if (!i_rst_n) begin
            r_en      <= EN_AT_RESET;
            r_win     <= 1'b0;
            r_freeze  <= 1'b0;
            r_irq_en  <= 1'b0;
            r_lock    <= 1'b0;
            r_timeout <= CW'(TIMEOUT_DEFAULT);
            r_bite    <= CW'(BITE_DEFAULT);
            r_window  <= '0;
        end
        else if (c_cfg_ok) begin
            case (i_paddr)
                A_CTRL: begin
                    r_en     <= i_pwdata[B_EN];
                    r_win    <= i_pwdata[B_WIN];
                    r_freeze <= i_pwdata[B_FREEZE];
                    r_irq_en <= i_pwdata[B_IRQEN];
                    r_lock   <= i_pwdata[B_LOCK];
                end
                A_TIMEOUT: r_timeout <= i_pwdata[CW-1:0];
                A_BITE:    r_bite    <= i_pwdata[CW-1:0];
                A_WINDOW:  r_window  <= i_pwdata[CW-1:0];
                default:   ;
            endcase
        end
    end : CONFIG

    always_ff @(posedge i_clk) begin : COUNTER
        if (!i_rst_n) begin
            r_pre   <= '0;
            r_cnt   <= '0;
            r_stage <= 1'b0;
            r_armed <= 1'b0;
            r_pulse <= '0;
            r_bark  <= 1'b0;
            r_why   <= '0;
            r_bites <= '0;
        end
        else begin
            r_pre <= r_pre + 1'b1;

            // Status: write 1 to clear bits [3:0]; bit 16 clears the bite count.
            // A bite or bark in the same cycle wins.
            if (c_apb_wr && i_paddr == A_STATUS) begin
                r_bark <= r_bark & ~i_pwdata[S_BARK];
                r_why  <= r_why  & ~i_pwdata[S_EARLY:S_TIMEOUT];
                if (i_pwdata[16]) r_bites <= '0;
            end

            // Reset-request pulse, then a fresh first stage
            if (r_pulse != '0) r_pulse <= r_pulse - 1'b1;

            if (!r_en) begin
                r_cnt   <= '0;
                r_stage <= 1'b0;
                r_armed <= 1'b0;
            end
            else if (c_fire) begin
                r_pulse <= RW'(RST_PULSE);
                r_cnt   <= '0;
                r_stage <= 1'b0;
                r_armed <= 1'b0;
                r_bark  <= 1'b0;
                if (r_bites != 8'hFF) r_bites <= r_bites + 1'b1;
                if (c_bite_to) r_why[S_TIMEOUT - 1] <= 1'b1;
                if (c_bad_key) r_why[S_BADKEY  - 1] <= 1'b1;
                if (c_early)   r_why[S_EARLY   - 1] <= 1'b1;
            end
            else if (c_svc_ok) begin
                r_cnt   <= '0;
                r_stage <= 1'b0;
                r_armed <= 1'b0;
                r_bark  <= 1'b0;
            end
            else begin
                if (c_svc_wr) r_armed <= 1'b1;          // first key accepted
                if (c_bark) begin
                    r_cnt   <= '0;
                    r_stage <= 1'b1;
                    r_bark  <= 1'b1;
                end
                else if (c_count) begin
                    r_cnt <= r_cnt + 1'b1;
                end
            end
        end
    end : COUNTER

    //-----------------------------------------------------------------------------------
    // Module instances
    //-----------------------------------------------------------------------------------
    two_stage_synchronizer
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .N                  ( 1                 )) // One bit
    u_halt_sync                                    //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Synchroniser                            // Direction, width, description
        //-----------------------------------------//------------------------------------
        .i_sdat             ( i_dbg_halt        ), // [I][1] Debug halt
        .i_dclk             ( i_clk             ), // [I][1] Reference clock
        .i_drst_n           ( i_rst_n           ), // [I][1] Reset
        .o_ddat             ( w_halt_s          )); // [O][1] Synchronised halt

    //-----------------------------------------------------------------------------------
    // Elaboration checks
    //-----------------------------------------------------------------------------------
    if (CW < 8 || CW > 32) begin : gen_bad_cw
        $error("watchdog: CW must be 8..32");
    end
    if (PS < 0 || RST_PULSE < 2) begin : gen_bad_params
        $error("watchdog: PS must be >= 0 and RST_PULSE >= 2");
    end

endmodule : watchdog
`default_nettype wire
