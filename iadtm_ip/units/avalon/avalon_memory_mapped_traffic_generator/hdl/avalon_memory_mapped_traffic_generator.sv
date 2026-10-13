`default_nettype none
module avalon_memory_mapped_traffic_generator
#(
    //---------------------------------------------------------------//-------------------------------------
    // Parameter(s)                                                  // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    parameter int dataWidth     = 512,                               //
    parameter int addressWidth  =  32,                               //
    parameter int maxBurstCount = 128,                               // The DDR controller has a burst limit of 128 (this can be changed)
    parameter int epochLimit    = 10000                              // Statistics epoch in clock_10ns cycles (10000 = 100 us at 100 MHz)
)  (//---------------------------------------------------------------//---------------------------------------------
    //                                                               // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    input  wire                            clock_10ns,               // Clock used for statistics gathering.
    //---------------------------------------------------------------//---------------------------------------------
    // Configuration                                                 // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    input  wire                             cfg_enable,              //
    input  wire  [                2:0]      cfg_transaction,         //
    input  wire  [                7:0]      cfg_burst_count,         //
    //---------------------------------------------------------------//---------------------------------------------
    //                                                               // Description(s)
    //---------------------------------------------------------------//---------------------------------------------
    input  wire                             avalon_clk,              // Core Clock (DDR Frequency)
    input  wire                             avalon_rst,              // Core Reset
    input  wire                             avalon_mm_waitrequest,   //
    input  wire [            dataWidth-1:0] avalon_mm_readdata,      //
    input  wire                             avalon_mm_readdatavalid, //
    output reg  [$clog2(maxBurstCount)-1:0] avalon_mm_burstcount,    // Used by bursting masters to indicate the number of transfers in each burst.
    output reg  [            dataWidth-1:0] avalon_mm_writedata,     //
    output reg  [         addressWidth-1:0] avalon_mm_address,       //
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
    output wire [                     31:0] avalon_sts_writes_average//
);
//


    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Includes/Defines/Parameters
    `include "rtl_common.vh"

    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Parameters, Type Definition, etc..                               ///////////////////////////////////////////////
    typedef enum {                                                      //
        STATE_IDLE,                                                     //
        STATE_READ_REQUEST,                                             //
        STATE_READ_BURST,                                               //
        STATE_WRITE_REQUEST,                                            //
        STATE_WRITE_BURST,                                              //
        STATE_WAIT                                                      //
    } traffic_generator_state_t;                                        //

    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Variable Declaration                                             ///////////////////////////////////////////////
    wire   [31:0]                         word_size_in_bytes;           //
    traffic_generator_state_t             nxt_state;                    // Combinational
    traffic_generator_state_t             cur_state;                    // Synchronous
    traffic_generator_transaction_type_t  nxt_transaction;              // Combinational
    traffic_generator_transaction_type_t  cur_transaction;              // Synchronous
    reg    [$clog2(maxBurstCount)-1:0]    cur_burst_count;              // Synchronous
    wire   [addressWidth-1:0]             base_address;                 //
    //                                                                  ///////////////////////////////////////////////


    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Combinational Logic                                                          //
    assign base_address            = {addressWidth {1'b0}};                         // We can make this programmable later
    assign word_size_in_bytes    = dataWidth / 8;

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
            case ({cfg_enable, traffic_generator_transaction_type_t'(cfg_transaction)})
                {ENABLE, TRANSACTION_READ_CONTINUOUSLY      } : {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY,  STATE_READ_REQUEST};
                {ENABLE, TRANSACTION_WRITE_CONTINUOUSLY     } : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                {ENABLE, TRANSACTION_WRITE_READ_CONTINUOUSLY} : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                {ENABLE, TRANSACTION_MEMORY_TEST            } : {nxt_transaction, nxt_state} = {TRANSACTION_WRITE_CONTINUOUSLY, STATE_WRITE_REQUEST};
                default                                       : {nxt_transaction, nxt_state} = {TRANSACTION_DO_NOTHING,         STATE_IDLE        };
            endcase                                                                  //
        end : STATE_IDLE_BLOCK                                                       ///////////////////////////////////


    // Avalon Memory Mapped Burst Read (2 transfers: 1st transfer is 4 reads, 2nd transfer 2 reads)
    //---------------.---------.---------.---------.---------.---------.---------.---------.---------.---------.----
    //               :____     :____     :____     :____     :____     :____     :____     :____     :____     :____
    // clk          _:|||||____:|||||____:|||||____:|||||____:|||||____:|||||____:|||||____:|||||____:|||||____:||||
    //               :         :         :         :         :         :         :         :         :         :
    //               :         :         :         :         :         :         :         :         :         :
    // rst          _:_________:_________:_________:_________:_________:_________:_________:_________:_________:____
    //               :         :         :         :         :         :         :         :         :         :
    //               : ________:         :_________:         :         :         :         :         :         :
    // read         _:/||||||||:\________:|||||||||:\________:_________:_________:_________:_________:_________:____
    //               :         :         :         :         :         :         :         :         :         :
    //               :         :         :         :         :         :         :         :         :         :
    // write        _:_________:_________:_________:_________:_________:_________:_________:_________:_________:____
    //               :         :         :         :         :         :         :         :         :         :
    //               : ________:         : ________:         : ________:_________:_________:_________:_________:____
    // waitrequest  _:/||||||||:\________:/||||||||:\________:/XXXXXXXX:XXXXXXXXX:XXXXXXXXX:XXXXXXXXX:XXXXXXXXX:XXXX
    //               :         :         :         :         :         :         :         :         :         :
    //               : _______ : _______ : _______ : _______ : _______ : _______ : _______ : _______ : _______ : ___
    // address      >:< Addr0 >:< Addr0 >:< Addr1 >:< Addr1 >:<XXXXXXX>:<XXXXXXX>:<XXXXXXX>:<XXXXXXX>:<XXXXXXX>:<XXX
    //               :         :         :         :         :         :         :         :         :         :
    //               :         :         :         : ________:_________:         : ________:_________:_________:____
    // readdatavalid_:_________:_________:_________:/||||||||||||||||||:\________:/||||||||:|||||||||:|||||||||:||||
    //               :         :         :         :         :         :         :         :         :         :
    //               : _______ : _______ : _______ : _______ : _______ : _______ : _______ : _______ : _______ : ___
    // readdata     >:<XXXXXXX>:<XXXXXXX>:<XXXXXXX>:<DAT 0.0>:<DAT 0.1>:<XXXXXXX>:<DAT 0.2>:<DAT 0.3>:<DAT 1.0>:<DAT
    //               :         :         :         :         :         :         :         :         :         :
    //---------------'---------'---------'---------'---------'---------'---------'---------'---------'---------'----
        STATE_READ_REQUEST: begin : READ_REQUEST_STATE_BLOCK
            // Avalon Memory-Mapped Interface Control                            ///////////////////////////////////
            avalon_mm_burstcount  = cfg_burst_count;                             // We only need to drive this until accepted by waitrequest going low. We just keep it here becase, "hey why not".
            avalon_mm_writedata   = {dataWidth {1'b0}};                          // We are not writing. So no..
            avalon_mm_address     = base_address + (cur_burst_count * word_size_in_bytes);
            avalon_mm_write       = FALSE;                                       //
            avalon_mm_read        = TRUE;                                        //
            avalon_mm_byteenable  = {$bits (avalon_mm_byteenable) {1'b1}};       //
            avalon_mm_debugaccess = 1'b0;                                        //
            // State-Machine Control                                             //---------------------------------
            if        ((avalon_mm_waitrequest == FALSE) &&     //
                      (cfg_burst_count == 0)) begin : READ_ONE_BLOCK
                {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY, STATE_WAIT};
            end : READ_ONE_BLOCK                                                 //
            else if    ((avalon_mm_waitrequest    == FALSE) &&                   //
                      (cfg_burst_count            >  0   )) begin : READ_MORE_THAN_ONE
                {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY, STATE_READ_BURST};
            end : READ_MORE_THAN_ONE                                             //
            else begin                                                           //
                {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY, STATE_READ_REQUEST};
            end                                                                  //
        end    : READ_REQUEST_STATE_BLOCK                                        ///////////////////////////////////

        // !KYLE! This can be spead up by ignoring the readdatavalid. Now, how much will that really improve things?
        STATE_READ_BURST: begin : READ_BURST_STATE_BLOCK                         ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                            //---------------------------------
            avalon_mm_burstcount  = cfg_burst_count;                             // We only need to drive this until accepted by waitrequest going low. We just keep it here becase, "hey why not".
            avalon_mm_writedata   = {dataWidth {1'b0}};                          // We are not writing. So no..
            avalon_mm_address     = base_address + (cur_burst_count * word_size_in_bytes);
            avalon_mm_write       = FALSE;                                       //
            avalon_mm_read        = TRUE;                                        //
            avalon_mm_byteenable  = {$bits (avalon_mm_byteenable) {1'b1}};       // Held from STATE_READ_REQUEST
            avalon_mm_debugaccess = 1'b0;                                        //
            // State-Machine Control                                             //---------------------------------
            if        ((avalon_mm_readdatavalid == TRUE) && (cur_burst_count != cfg_burst_count - 1)) begin : READ_BURST_DONE
                {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY, STATE_WAIT};
            end : READ_BURST_DONE                                                //
            else if    ((avalon_mm_readdatavalid == TRUE) && (cur_burst_count != cfg_burst_count - 1   )) begin : READ_BURST_NOT_DONE
                {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY, STATE_READ_BURST};
            end : READ_BURST_NOT_DONE                                            //
            else begin                                                           //
                {nxt_transaction, nxt_state} = {TRANSACTION_READ_CONTINUOUSLY, STATE_READ_BURST};
            end                                                                  //
        end : READ_BURST_STATE_BLOCK                                             ///////////////////////////////////

        // Avalon Memory Mapped Burst Write (3 transfers)
        //--------------.---------.---------.---------.---------.---------.---------.---------.---------.---------.----
        //                |____     |____     |____     |____     :____     |____     |____     |____     |____     |____
        // clk         _||||||____||||||____||||||____||||||____:|||||____||||||____||||||____||||||____||||||____|||||
        //              |         |         |         |         |         |         |         |         |         |
        // rst         _|_________|_________|_________|_________|_________|_________|_________|_________|_________|____
        //              |         |         |         |         |         |         |         |         |         |
        // read        _|_________|_________|_________|_________|_________|_________|_________|_________|_________|____
        //              | ________|_________|_________|         | ________|         |         |         |         |
        // write       _|/        |         |         |\________|/        |\________|_________|_________|_________|____
        //              | ________|         |         |         |         |         |         |         |         |
        // waitrequest X|/|||||||||\________|_________|XXXXXXXXX|\________|XXXXXXXXX|XXXXXXXXX|XXXXXXXXX|XXXXXXXXX|XXXX
        //              |         |         |         |         |         |         |         |         |         |
        // address     X|< 0010h >|< 0010h >|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXX
        //              |         |         |         |         |         |         |         |         |         |
        // burstcount  X|<   03h >|<   03h >|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXX
        //              |         |         |         |         |         |         |         |         |         |
        // byteenable  X|< BE  0 >|< BE  1 >|< BE  1 >|<XXXXXXX>|< BE  2 >|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXX
        //              |         |         |         |         |         |         |         |         |         |
        // writedata   X|< DAT 0 >|< DAT 0 >|< DAT 1 >|<XXXXXXX>|< DAT 2 >|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXXXXXX>|<XXX
        //--------------'---------'---------'---------'---------'---------'---------'---------'---------'---------'----
        STATE_WRITE_REQUEST: begin : STATE_WRITE_REQUEST_BLOCK                        ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                                //---------------------------------
            avalon_mm_burstcount= cfg_burst_count;                                    // We only need to drive this until accepted by waitrequest going low. We just keep it here becase, "hey why not".
            avalon_mm_writedata    = {64 {cur_burst_count}};                        // We are not writing. So no..
            avalon_mm_address    = base_address + (cur_burst_count);                //
            avalon_mm_write        = TRUE;                                                //
            avalon_mm_read        = FALSE;                                            //
            avalon_mm_byteenable=  {$bits (avalon_mm_byteenable) {1'b1}};        //
            avalon_mm_debugaccess = 1'b0;                                       // Never asserted by any state
            // State-Machine Control                                                //---------------------------------
            if        ((avalon_mm_waitrequest == FALSE) && (cfg_burst_count == 0)){nxt_transaction, nxt_state} = {cur_transaction, STATE_WAIT           };
            else if    ((avalon_mm_waitrequest == FALSE) && (cfg_burst_count >  0)){nxt_transaction, nxt_state} = {cur_transaction, STATE_WRITE_BURST   };
            else                                                                    {nxt_transaction, nxt_state} = {cur_transaction, STATE_WRITE_REQUEST   };
        end : STATE_WRITE_REQUEST_BLOCK                                                ///////////////////////////////////


        STATE_WRITE_BURST: begin : STATE_WRITE_BURST_BLOCK                            ///////////////////////////////////
            // Avalon Memory-Mapped Interface Control                                //---------------------------------
            avalon_mm_burstcount= cfg_burst_count;                                    // We only need to drive this until accepted by waitrequest going low. We just keep it here becase, "hey why not".
            avalon_mm_writedata    = {64 {cur_burst_count}};                        // We are not writing. So no..
            avalon_mm_address    = base_address + (cur_burst_count);                //
            avalon_mm_write        = TRUE;                                                //
            avalon_mm_read        = FALSE;                                            //
            avalon_mm_byteenable=  {$bits (avalon_mm_byteenable) {1'b1}};        // Held from STATE_WRITE_REQUEST
            avalon_mm_debugaccess = 1'b0;                                       // Never asserted by any state
            // State-Machine Control                                                //---------------------------------
            if        ((avalon_mm_waitrequest == FALSE) && (cur_burst_count != cfg_burst_count - 1   ))    {nxt_transaction, nxt_state} = {cur_transaction, STATE_WRITE_BURST};    //
            else if    ((avalon_mm_waitrequest == FALSE) && (cur_burst_count == cfg_burst_count - 1   ))    {nxt_transaction, nxt_state} = {cur_transaction, STATE_WAIT       };
            else                                                                                        {nxt_transaction, nxt_state} = {cur_transaction, STATE_WRITE_BURST};
        end : STATE_WRITE_BURST_BLOCK                                                ///////////////////////////////////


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

    always_ff @ (posedge avalon_clk, posedge avalon_rst) begin : BURST_COUNT_PROGRESS_TRACKER
        if            (avalon_rst                == TRUE                   ) begin : RESET_BLOCK
            cur_burst_count    <= 'd0;
        end : RESET_BLOCK
        else if        (nxt_state                    == STATE_IDLE           ) begin : DO_NOTHING_BLOCK
            cur_burst_count <= 0;
        end : DO_NOTHING_BLOCK
        else if        (nxt_state                    == STATE_WAIT           ) begin : DO_NOTHING_AGAIN_BLOCK
            cur_burst_count <= 0;
        end : DO_NOTHING_AGAIN_BLOCK
        else if (((cur_state                    == STATE_READ_REQUEST   ) ||
                    (cur_state                    == STATE_READ_BURST       )) &&
                    (avalon_mm_read            == TRUE                   )   &&
                    (avalon_mm_readdatavalid    == TRUE                   )) begin : READ_BURST_IN_PROGRESS_BLOCK
            cur_burst_count <= cur_burst_count + 1;
        end : READ_BURST_IN_PROGRESS_BLOCK
        else if (((cur_state                    == STATE_WRITE_REQUEST   ) ||
                    (cur_state                    == STATE_WRITE_BURST   )) &&
                    (avalon_mm_waitrequest        == FALSE               )    &&
                    (avalon_mm_write            == TRUE                   )) begin : WRITE_BURST_IN_PROGRESS_BLOCK
            cur_burst_count    <= cur_burst_count + 1;
        end : WRITE_BURST_IN_PROGRESS_BLOCK
    end : BURST_COUNT_PROGRESS_TRACKER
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
        .signal_event    ( avalon_mm_read && ~avalon_mm_waitrequest), // [I][ 1]
                         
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
        .signal_event    (avalon_mm_write &&            // [O][ 1]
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
