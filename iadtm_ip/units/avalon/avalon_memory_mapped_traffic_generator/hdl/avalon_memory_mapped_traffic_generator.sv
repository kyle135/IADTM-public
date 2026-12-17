// Author: Kyle D. Gilsdorf
`default_nettype none
module avalon_memory_mapped_traffic_generator
#(
    //---------------------------------------------------------------//-------------------------------------
    // Parameter(s)                                                  // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    parameter int dataWidth     = 512,                               //
    parameter int addressWidth  =  32,                               //
    parameter int maxBurstCount = 128,                               // The DDR controller has a burst limit of 128 (this can be changed)
    parameter int epochLimit    = 10000,                             // Statistics epoch in clock_10ns cycles (10000 = 100 us at 100 MHz)
    parameter int memoryTestBytes = 1 << 20                          // MEMORY_TEST window from address 0: a multiple of dataWidth/8, at least one word
)  (//---------------------------------------------------------------//---------------------------------------------
    //                                                               // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    input  wire                            clock_10ns,               // Clock used for statistics gathering.
    //---------------------------------------------------------------//---------------------------------------------
    // Configuration                                                 // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    input  wire                             cfg_enable,              //
    input  wire  [                2:0]      cfg_transaction,         //
    input  wire  [                7:0]      cfg_burst_count,         // Beats per burst, 1..maxBurstCount: 0 is taken as 1, larger values as maxBurstCount
    //---------------------------------------------------------------//---------------------------------------------
    //                                                               // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    input  wire                             avalon_clk,              // Core Clock (DDR Frequency)
    input  wire                             avalon_rst,              // Core Reset
    input  wire                             avalon_mm_waitrequest,   //
    input  wire [            dataWidth-1:0] avalon_mm_readdata,      //
    input  wire                             avalon_mm_readdatavalid, //
    output reg  [  $clog2(maxBurstCount):0] avalon_mm_burstcount,    // Beats in the burst; $clog2(maxBurstCount) + 1 bits carry 1..maxBurstCount
    output reg  [            dataWidth-1:0] avalon_mm_writedata,     //
    output reg  [         addressWidth-1:0] avalon_mm_address,       // Byte address of the burst's first word, held for the whole burst
    output reg                              avalon_mm_write,         //
    output reg                              avalon_mm_read,          //
    output reg  [        (dataWidth/8)-1:0] avalon_mm_byteenable,    //
    output reg                              avalon_mm_debugaccess,   //
    //---------------------------------------------------------------//---------------------------------------------
    // Performance Statistics                                        // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    output wire [                     31:0] avalon_sts_reads_count,  //
    output wire [                     31:0] avalon_sts_reads_average,//
    output wire [                     31:0] avalon_sts_writes_count, //
    output wire [                     31:0] avalon_sts_writes_average,//
    //---------------------------------------------------------------//---------------------------------------------
    // Memory Test Results (cleared when a MEMORY_TEST run starts)   // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    output wire [                     31:0] avalon_sts_test_beats,   // Read beats compared
    output wire [                     31:0] avalon_sts_test_errors,  // Read beats that differed from what was written
    output wire [                     31:0] avalon_sts_test_passes   // Whole-window write-then-read passes completed
);
//


    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Includes/Defines/Parameters
    `include "rtl_common.vh"

    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Parameters, Type Definition, etc..                               ///////////////////////////////////////////////
    localparam int burstCountWidth = $clog2(maxBurstCount) + 1;         // Avalon-MM: n bits carry bursts of up to 2**(n-1) beats
    localparam int patternRepeat   = (dataWidth + burstCountWidth - 1) / burstCountWidth;
    localparam int bytesPerWord    = dataWidth / 8;
    localparam int memoryTestWords = memoryTestBytes / bytesPerWord;    // words in the MEMORY_TEST window
    localparam int laneCount       = (dataWidth + 31) / 32;

    typedef enum {                                                      //
        STATE_IDLE,                                                     //
        STATE_READ_REQUEST,                                             // Read command presented until accepted
        STATE_READ_BURST,                                               // Read command accepted, data returning
        STATE_WRITE_REQUEST,                                            // First write beat presented until accepted
        STATE_WRITE_BURST,                                              // Remaining write beats
        STATE_WAIT                                                      // One idle clock between bursts
    } traffic_generator_state_t;                                        //

    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Variable Declaration                                             ///////////////////////////////////////////////
    traffic_generator_state_t             nxt_state;                    // Combinational
    traffic_generator_state_t             cur_state;                    // Synchronous
    traffic_generator_transaction_type_t  nxt_transaction;              // Combinational
    traffic_generator_transaction_type_t  cur_transaction;              // Synchronous
    wire   [burstCountWidth-1:0]          cfg_burst_length;             // cfg_burst_count limited to 1..maxBurstCount
    reg    [burstCountWidth-1:0]          cur_burst_length;             // Synchronous: beats in this burst, latched when it starts
    reg    [burstCountWidth-1:0]          cur_beat_count;               // Synchronous: beats written or returned so far in this burst
    wire                                  last_beat;                    // cur_beat_count is the final beat of the burst
    wire   [patternRepeat*burstCountWidth-1:0] beat_pattern;            // Beat index repeated across the data word
    wire   [addressWidth-1:0]             base_address;                 //
    // MEMORY_TEST: write the whole window, read it all back comparing every beat, then again with
    // the data inverted. The data depends on the word address, so aliased addresses are caught.
    reg                                   cur_memtest;                  // Synchronous: this burst is part of a memory test
    wire                                  nxt_memtest;                  // cur_memtest for a burst starting now
    reg                                   mt_phase;                     // 0 writing the window, 1 reading it back
    reg    [addressWidth-1:0]             mt_addr;                      // Byte address of the next (or current) burst
    reg    [31:0]                         mt_pass;                      // Passes completed; bit 0 inverts the data
    reg    [31:0]                         mt_beats;                     // Read beats compared
    reg    [31:0]                         mt_errors;                    // Read beats that differed
    wire   [31:0]                         mt_word;                      // Word index of mt_addr
    wire   [31:0]                         mt_words_left;                // Words from mt_addr to the end of the window
    wire                                  mt_start;                     // A memory test run starts from idle
    wire   [dataWidth-1:0]                mt_data;                      // Data of the current beat (write) or expected (read)
    //                                                                  ///////////////////////////////////////////////


    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Combinational Logic                                                          //
    assign base_address     = {addressWidth {1'b0}};                                // We can make this programmable later
    assign cfg_burst_length = (    cfg_burst_count  == 8'd0         ) ? burstCountWidth'(1)             :
                              (32'(cfg_burst_count) >  maxBurstCount) ? burstCountWidth'(maxBurstCount) :
                                                                        burstCountWidth'(cfg_burst_count);
    assign last_beat        = (cur_beat_count == cur_burst_length - 1'b1);
    assign beat_pattern     = {patternRepeat {cur_beat_count}};

    // Memory-test data for word w: 32-bit lanes w ^ (lane x $01010101), all inverted on odd passes
    function automatic [dataWidth-1:0] test_word(input [31:0] w, input inv);
        reg [laneCount*32-1:0] v;
        for (int k = 0; k < laneCount; k++) v[k*32 +: 32] = w ^ (32'h0101_0101 * k) ^ {32{inv}};
        return v[dataWidth-1:0];
    endfunction

    assign mt_word       = 32'(mt_addr) / bytesPerWord;
    assign mt_words_left = memoryTestWords - mt_word;
    assign mt_data       = test_word(mt_word + 32'(cur_beat_count), mt_pass[0]);
    assign mt_start      = (cur_state == STATE_IDLE) && (nxt_state == STATE_WRITE_REQUEST) &&
                           (cfg_transaction == TRANSACTION_MEMORY_TEST);
    assign nxt_memtest   = (cfg_transaction == TRANSACTION_MEMORY_TEST) &&
                           ((nxt_state == STATE_WRITE_REQUEST) || cur_memtest);

    always_comb case (cur_state)
        STATE_IDLE: begin : STATE_IDLE_BLOCK                                        ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                               //---------------------------------
            avalon_mm_burstcount  = {$bits (avalon_mm_burstcount) {1'b0}};          // We don't have any address in mind.
            avalon_mm_writedata   = {                     dataWidth {1'b0}};        // We are not writing. So no..
            avalon_mm_address     = {                  addressWidth {1'b0}};        //
            avalon_mm_write       = 1'b0;                                           //
            avalon_mm_read        = 1'b0;                                           //
            avalon_mm_byteenable  = {$bits (avalon_mm_byteenable) {1'b0}};          //
            avalon_mm_debugaccess = 1'b0;                                           //
            // State-Machine Control                                                //---------------------------------
            case ({cfg_enable, cfg_transaction})
                {ENABLE, TRANSACTION_READ_CONTINUOUSLY      } : {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY,  STATE_READ_REQUEST};
                {ENABLE, TRANSACTION_WRITE_CONTINUOUSLY     } : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                {ENABLE, TRANSACTION_WRITE_READ_CONTINUOUSLY} : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                {ENABLE, TRANSACTION_MEMORY_TEST            } : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                default                                       : {nxt_transaction, nxt_state} = {TRANSACTION_DO_NOTHING,         STATE_IDLE        };
            endcase                                                                  //
        end : STATE_IDLE_BLOCK                                                       ///////////////////////////////////


    // Avalon Memory Mapped Burst Read (cfg_burst_count = 4): the slave holds off the command for one clock and
    // returns the data two clocks after accepting it, with a one-clock gap. One command per burst; the next
    // burst starts after the last beat has returned.
    //---------------------------------------------------------------------------------------------------------------
    //   clock            0       1       2       3       4       5       6       7       8       9
    //   cur_state        IDLE    RD_REQ  RD_REQ  RD_BRST RD_BRST RD_BRST RD_BRST RD_BRST RD_BRST WAIT
    //   read             0       1       1       0       0       0       0       0       0       0
    //   waitrequest      -       1       0       -       -       -       -       -       -       -
    //   address          0       A       A       A       A       A       A       A       A       0
    //   burstcount       0       4       4       4       4       4       4       4       4       0
    //   readdatavalid    0       0       0       0       1       1       0       1       1       0
    //   cur_beat_count   0       0       0       0       0       1       2       2       3       0
    //---------------------------------------------------------------------------------------------------------------
        STATE_READ_REQUEST: begin : READ_REQUEST_STATE_BLOCK
            // Avalon Memory-Mapped Interface Control                            ///////////////////////////////////
            avalon_mm_burstcount  = cur_burst_length;                            // Held until the command is accepted
            avalon_mm_writedata   = {dataWidth {1'b0}};                          // We are not writing. So no..
            avalon_mm_address     = cur_memtest ? mt_addr : base_address;        // Held until the command is accepted
            avalon_mm_write       = FALSE;                                       //
            avalon_mm_read        = TRUE;                                        //
            avalon_mm_byteenable  = {$bits (avalon_mm_byteenable) {1'b1}};       //
            avalon_mm_debugaccess = 1'b0;                                        //
            // State-Machine Control                                             //---------------------------------
            if (avalon_mm_waitrequest == FALSE) begin : READ_ACCEPTED            // One command carries the whole burst
                {nxt_transaction, nxt_state} = {cur_transaction, STATE_READ_BURST};
            end : READ_ACCEPTED                                                  //
            else begin                                                           //
                {nxt_transaction, nxt_state} = {cur_transaction, STATE_READ_REQUEST};
            end                                                                  //
        end    : READ_REQUEST_STATE_BLOCK                                        ///////////////////////////////////

        // One burst is outstanding at a time. Issuing the next command before the data returns (pipelined
        // reads) would hide the read latency.
        STATE_READ_BURST: begin : READ_BURST_STATE_BLOCK                         ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                            //---------------------------------
            avalon_mm_burstcount  = cur_burst_length;                            // Held for the burst; ignored while read is low
            avalon_mm_writedata   = {dataWidth {1'b0}};                          // We are not writing. So no..
            avalon_mm_address     = cur_memtest ? mt_addr : base_address;        // Held for the burst; ignored while read is low
            avalon_mm_write       = FALSE;                                       //
            avalon_mm_read        = FALSE;                                       // The command was accepted; wait for the data
            avalon_mm_byteenable  = {$bits (avalon_mm_byteenable) {1'b1}};       // Held from STATE_READ_REQUEST
            avalon_mm_debugaccess = 1'b0;                                        //
            // State-Machine Control                                             //---------------------------------
            if ((avalon_mm_readdatavalid == TRUE) && last_beat) begin : READ_BURST_DONE
                {nxt_transaction, nxt_state} = {cur_transaction, STATE_WAIT};
            end : READ_BURST_DONE                                                //
            else begin                                                           //
                {nxt_transaction, nxt_state} = {cur_transaction, STATE_READ_BURST};
            end                                                                  //
        end : READ_BURST_STATE_BLOCK                                             ///////////////////////////////////

    // Avalon Memory Mapped Burst Write (cfg_burst_count = 3): the slave holds off the second beat for one clock.
    // Address and burstcount are held for every beat, so slaves that sample them only on the first beat and
    // slaves that expect them constant both work.
    //---------------------------------------------------------------------------------------------------------------
    //   clock            0       1       2       3       4       5
    //   cur_state        IDLE    WR_REQ  WR_BRST WR_BRST WR_BRST WAIT
    //   write            0       1       1       1       1       0
    //   waitrequest      -       0       1       0       0       -
    //   address          0       A       A       A       A       0
    //   burstcount       0       3       3       3       3       0
    //   writedata        0       D0      D1      D1      D2      0
    //   cur_beat_count   0       0       1       1       2       0
    //---------------------------------------------------------------------------------------------------------------
        STATE_WRITE_REQUEST,
        STATE_WRITE_BURST: begin : STATE_WRITE_BLOCK                            ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                            //---------------------------------
            avalon_mm_burstcount  = cur_burst_length;                            // Held for every beat
            avalon_mm_writedata   = cur_memtest ? mt_data                        // Memory test: data from the word address
                                                : beat_pattern[dataWidth-1:0];   // Otherwise the beat index, repeated
            avalon_mm_address     = cur_memtest ? mt_addr : base_address;        // Held for every beat
            avalon_mm_write       = TRUE;                                        //
            avalon_mm_read        = FALSE;                                       //
            avalon_mm_byteenable  = {$bits (avalon_mm_byteenable) {1'b1}};       //
            avalon_mm_debugaccess = 1'b0;                                        // Never asserted by any state
            // State-Machine Control                                             //---------------------------------
            if      ((avalon_mm_waitrequest == FALSE) && last_beat) {nxt_transaction, nxt_state} = {cur_transaction, STATE_WAIT       };
            else if  (avalon_mm_waitrequest == FALSE)               {nxt_transaction, nxt_state} = {cur_transaction, STATE_WRITE_BURST};
            else                                                    {nxt_transaction, nxt_state} = {cur_transaction, cur_state        };
        end : STATE_WRITE_BLOCK                                                  ///////////////////////////////////


        STATE_WAIT: begin : STATE_WAIT_BLOCK                                        ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                                //---------------------------------
            avalon_mm_burstcount    = {$bits (avalon_mm_burstcount) {1'b0}};    // We don't have any address in mind.
            avalon_mm_writedata        = {                     dataWidth {1'b0}};    // We are not writing. So no..
            avalon_mm_address        = {                  addressWidth {1'b0}};    //
            avalon_mm_write            = 1'b0;                                            //
            avalon_mm_read            = 1'b0;                                            //
            avalon_mm_byteenable    = {$bits (avalon_mm_byteenable) {1'b0}};    //
            avalon_mm_debugaccess    = 1'b0;                                            //
            // State-Machine Control                                                //---------------------------------
            if (cur_memtest && (cfg_enable == ENABLE) && (cfg_transaction == TRANSACTION_MEMORY_TEST)) begin
                if (mt_phase) {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY,  STATE_READ_REQUEST };
                else          {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
            end else
            casez ({cfg_enable, cfg_transaction, cur_transaction})
                {ENABLE, TRANSACTION_DO_NOTHING,              TRANSACTION_DO_NOTHING        } : {nxt_transaction, nxt_state} = {TRANSACTION_DO_NOTHING,         STATE_IDLE         };
                {ENABLE, TRANSACTION_READ_CONTINUOUSLY,       TRANSACTION_READ_CONTINUOUSLY } : {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY,  STATE_READ_REQUEST };
                {ENABLE, TRANSACTION_WRITE_CONTINUOUSLY,      TRANSACTION_WRITE_CONTINUOUSLY} : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                {ENABLE, TRANSACTION_WRITE_READ_CONTINUOUSLY, TRANSACTION_WRITE_CONTINUOUSLY} : {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY,  STATE_READ_REQUEST };
                {ENABLE, TRANSACTION_WRITE_READ_CONTINUOUSLY, TRANSACTION_READ_CONTINUOUSLY } : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                {ENABLE, TRANSACTION_MEMORY_TEST,             TRANSACTION_WRITE_CONTINUOUSLY} : {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY,  STATE_READ_REQUEST };
                {ENABLE, TRANSACTION_MEMORY_TEST,             TRANSACTION_READ_CONTINUOUSLY } : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                default                                                                       : {nxt_transaction, nxt_state} = {TRANSACTION_DO_NOTHING,         STATE_IDLE         };
            endcase                                                                    //
        end : STATE_WAIT_BLOCK                                                        ///////////////////////////////////


        default : begin : OTHWERWISE_BLOCK                                            ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                                //-----------------------------
            avalon_mm_burstcount    = {$bits (avalon_mm_burstcount) {1'b0}};    //
            avalon_mm_writedata        = {                     dataWidth {1'b0}};    // We are not writing. So no..
            avalon_mm_address        = {                  addressWidth {1'b0}};    // We don't have any address in mind.
            avalon_mm_write            = 1'b0;                                            //
            avalon_mm_read            = 1'b0;                                            //
            avalon_mm_byteenable    = {$bits (avalon_mm_byteenable) {1'b0}};    //
            avalon_mm_debugaccess    = 1'b0;                                            //
            // State-Machine Control                                                //---------------------------------
            {nxt_transaction, nxt_state} = {TRANSACTION_DO_NOTHING, STATE_IDLE};//
        end : OTHWERWISE_BLOCK                                                        ///////////////////////////////////
    endcase


    //-----------------------------------------------------------------------------------------------------------------
    // Synchronous Logic
    //-----------------------------------------------------------------------------------------------------------------
    always_ff @(posedge avalon_clk, posedge avalon_rst) begin
        if (avalon_rst)    cur_state    <= STATE_IDLE;
        else                cur_state    <= nxt_state;
    end

    always_ff @(posedge avalon_clk, posedge avalon_rst) begin
        if (avalon_rst)    cur_transaction    <= TRANSACTION_DO_NOTHING;
        else                cur_transaction    <= nxt_transaction;
    end

    // cfg_burst_count is sampled once per burst, so a change mid-burst takes effect at the next one
    always_ff @ (posedge avalon_clk, posedge avalon_rst) begin : BURST_LENGTH_LATCH
        if      (avalon_rst == TRUE) begin : RESET_BLOCK
            cur_burst_length <= burstCountWidth'(1);
        end : RESET_BLOCK
        else if (((cur_state == STATE_IDLE         ) || (cur_state == STATE_WAIT         )) &&
                 ((nxt_state == STATE_READ_REQUEST ) || (nxt_state == STATE_WRITE_REQUEST))) begin : BURST_START_BLOCK
            // A memory-test burst stops at the end of the window
            cur_burst_length <= (nxt_memtest && (32'(cfg_burst_length) > mt_words_left)) ? burstCountWidth'(mt_words_left)
                                                                                          : cfg_burst_length;
        end : BURST_START_BLOCK
    end : BURST_LENGTH_LATCH

    always_ff @ (posedge avalon_clk, posedge avalon_rst) begin : MEMORY_TEST
        if (avalon_rst == TRUE) begin
            cur_memtest <= 1'b0;
            mt_phase    <= 1'b0;
            mt_addr     <= '0;
            mt_pass     <= '0;
            mt_beats    <= '0;
            mt_errors   <= '0;
        end else begin
            if (((cur_state == STATE_IDLE) || (cur_state == STATE_WAIT)) &&
                ((nxt_state == STATE_READ_REQUEST) || (nxt_state == STATE_WRITE_REQUEST)))
                cur_memtest <= nxt_memtest;
            if (cur_state == STATE_IDLE) begin
                mt_phase <= 1'b0;
                mt_addr  <= '0;
                mt_pass  <= '0;
            end else if (cur_memtest && (nxt_state == STATE_WAIT)) begin        // a memory-test burst has finished
                if (mt_words_left <= 32'(cur_burst_length)) begin               // it reached the end of the window
                    mt_addr  <= '0;
                    mt_phase <= ~mt_phase;
                    if (mt_phase) mt_pass <= mt_pass + 1'b1;
                end else begin
                    mt_addr  <= mt_addr + addressWidth'(32'(cur_burst_length) * bytesPerWord);
                end
            end
            if (mt_start) begin
                mt_beats  <= '0;
                mt_errors <= '0;
            end else if (cur_memtest && (cur_state == STATE_READ_BURST) && (avalon_mm_readdatavalid == TRUE)) begin
                mt_beats  <= mt_beats + 1'b1;
                if (avalon_mm_readdata != mt_data) mt_errors <= mt_errors + 1'b1;
            end
        end
    end : MEMORY_TEST

    assign avalon_sts_test_beats  = mt_beats;
    assign avalon_sts_test_errors = mt_errors;
    assign avalon_sts_test_passes = mt_pass;

    always_ff @ (posedge avalon_clk, posedge avalon_rst) begin : BEAT_COUNT_PROGRESS_TRACKER
        if            (avalon_rst                == TRUE                   ) begin : RESET_BLOCK
            cur_beat_count <= '0;
        end : RESET_BLOCK
        else if        (nxt_state                    == STATE_IDLE           ) begin : DO_NOTHING_BLOCK
            cur_beat_count <= '0;
        end : DO_NOTHING_BLOCK
        else if        (nxt_state                    == STATE_WAIT           ) begin : DO_NOTHING_AGAIN_BLOCK
            cur_beat_count <= '0;
        end : DO_NOTHING_AGAIN_BLOCK
        else if (    (cur_state                    == STATE_READ_BURST       ) &&
                     (avalon_mm_readdatavalid      == TRUE                   )) begin : READ_BURST_IN_PROGRESS_BLOCK
            cur_beat_count <= cur_beat_count + 1'b1;
        end : READ_BURST_IN_PROGRESS_BLOCK
        else if (((cur_state                    == STATE_WRITE_REQUEST   ) ||
                    (cur_state                    == STATE_WRITE_BURST   )) &&
                    (avalon_mm_waitrequest        == FALSE               )) begin : WRITE_BURST_IN_PROGRESS_BLOCK
            cur_beat_count <= cur_beat_count + 1'b1;
        end : WRITE_BURST_IN_PROGRESS_BLOCK
    end : BEAT_COUNT_PROGRESS_TRACKER
    //


    performance_counter #(
        .EPOCH_LIMIT                    (epochLimit)
    )
    performance_counter_reads
    (   //----------------------------------------------//-------------------------------------------------------------
        //                                                //
        //----------------------------------------------//-------------------------------------------------------------
        .signal_clk      ( avalon_clk               ),    // [I][ 1]
        .signal_rst      ( avalon_rst               ),    // [I][ 1]
        .signal_event    ( avalon_mm_readdatavalid  ),    // [I][ 1] One count per returned read beat
        .signal_count    ( avalon_sts_reads_count   ),    // [O][32]
        .signal_average  ( avalon_sts_reads_average   ),    // [O][32]
        //----------------------------------------------//-------------------------------------------------------------
        //                                                //
        //----------------------------------------------//-------------------------------------------------------------
        .timer_clk       ( clock_10ns               )    // [I][ 1] Epoch Clock (Must be 100MHz)
    );

    performance_counter #(
        .EPOCH_LIMIT                    (epochLimit)
    ) performance_counter_writes    (
        //----------------------------------------------//-------------------------------------------------------------
        //                                                //
        //----------------------------------------------//-------------------------------------------------------------
        .signal_clk        (avalon_clk               ),    // [I][ 1]
        .signal_rst        (avalon_rst               ),    // [I][ 1]
        .signal_event    (avalon_mm_write &&            // [I][ 1] One count per accepted write beat
                         ~avalon_mm_waitrequest       ),
        .signal_count    (avalon_sts_writes_count   ),    // [O][32]
        .signal_average    (avalon_sts_writes_average   ),    // [O][32]
        //----------------------------------------------//-------------------------------------------------------------
        //                                                //
        //----------------------------------------------//-------------------------------------------------------------
        .timer_clk        (clock_10ns               )    // [I][ 1] Epoch Clock (Must be 100MHz)
   );
    //

endmodule : avalon_memory_mapped_traffic_generator

`default_nettype wire
