


module performance_counter
#(  //-------------------------------------------------------------------------
    // Parameter(s)
    //-------------------------------------------------------------------------
    parameter EPOCH_LIMIT = 'd100_000_000
)  (//-----------------------------------//------------------------------------
    //                                   //
    //-----------------------------------//------------------------------------
    input  wire         signal_clk,      //
    input  wire         signal_rst,      //
    input  wire         signal_event,    //
    output reg   [31:0] signal_count,    //
    output reg   [31:0] signal_average,  //
    //                                   //
    input  wire         timer_clk        // Must be 100MHz
);

    // Inclues:
    `include "rtl_common.vh"

    //-------------------------------------------------------------------------
    // Signals:
    //-------------------------------------------------------------------------  
    wire    timer_rst;
    int     timer_cnt;
    wire    timer_epoch;
    reg     timer_epoch_req;
    reg     signal_epoch_req_r;
    wire    signal_epoch_req;
    wire    timer_epoch_ack;
    wire    signal_epoch_ack;
    //


    //-------------------------------------------------------------------------
    // Combinational Logic:
    assign    timer_epoch = timer_cnt == ( EPOCH_LIMIT - 1 );


    //-------------------------------------------------------------------------
    // Synchronous Logic:
    always_ff @ ( posedge timer_clk, posedge timer_rst ) begin : TIMER_ONESECOND
        if      ( timer_rst   ) timer_cnt    <= 32'd0;        //
        else if ( timer_epoch ) timer_cnt    <= 32'd0;        //
        else                    timer_cnt    <= timer_cnt + 32'd1;
    end : TIMER_ONESECOND                                    //

    always_ff @ ( posedge timer_clk, posedge timer_rst ) begin : TIMER_HANDSHAKE
        if      ( timer_rst                           ) timer_epoch_req <= FALSE;
        else if ( timer_epoch                         ) timer_epoch_req <= TRUE;
        else if ( timer_epoch_req &&  timer_epoch_ack ) timer_epoch_req <= FALSE;
    end : TIMER_HANDSHAKE

    always_ff @ ( posedge signal_clk, posedge signal_rst ) begin : PERFORMANCE_AVERAGER
        if      ( signal_rst                                                        ) signal_average <= 32'd0;
        else if ( signal_epoch_req && ~signal_epoch_req_r && signal_average == 32'd0) signal_average <= signal_count;
        else if ( signal_epoch_req && ~signal_epoch_req_r && signal_average >  32'd0) signal_average <= 32'( ( signal_count + signal_average ) / 2 );
    end : PERFORMANCE_AVERAGER                                //
    //


    always_ff @ ( posedge signal_clk, posedge signal_rst ) begin : EPOCH_EDGE_DETECTION_DFF
        if ( signal_rst )    signal_epoch_req_r <= FALSE;                //
        else                signal_epoch_req_r <= signal_epoch_req;        //
    end                                                                    //
    //


    always_ff @ ( posedge signal_clk, posedge signal_rst ) begin : PERFORMANCE_COUNTER
        if            ( signal_rst                                 )    begin : GLOBAL_RESET
            signal_count        <= 32'd0;                                // Reset counter
        end else if    ( signal_epoch_req    && ~signal_epoch_req_r    )    begin : TIMER_RESET
            signal_count        <= 32'(                signal_event );    // Reset counter and add 1 to track event
        end else                                                    begin : TIMER_COUNT
            signal_count        <= 32'( signal_count + signal_event );    // Increment counter to track event
        end                                                                //
    end : PERFORMANCE_COUNTER                                            //
    //                                                                    ///////////////////////////////////////////////


    ///////////////////////////////////////////////////////////////////////////////////////////////////////////////////
    // Module Instances:
    //                                            .------.    .------.  
    //                        - signal_epoch_ack--| Q  D |<---| Q  D |<-timer_epoch_ack----------------------------.
    //                                            |      |    |      |                                             |
    //                                         .--|>     | .--|>     |                                             |
    //                                         |  '------' |  '------'                                             |
    //                                         |           |                                                       |
    //                                         |           |                                                       |
    //                .------.                 |  .------. |  .------.                    .-------.     .-------.  |
    // timer_epoch -->| D  Q |- timer_epoch_req ->| D  Q |-|->| D  Q |-signal_epoch_req ->| D   Q |---->| D   Q |--:
    //                |      |                 |  |      | |  |      |                    |       |     |       |  |
    //             .--|>     |                 :--|>     | :--|>     |                 .--|>      |  .--|>      |  |
    //             |  '------'                 |  '------' |  '------'                 |  '-------'  |  '-------'  |
    // timer_clk  -'---------------------------|-----------|---------------------------'-------------'             |
    //                                         |           |                                                       |
    // signal_clk -----------------------------'-----------'-------------------------------------------------------'
    //
    //                    :         :                   :
    //                    :____     :____     :____     :____     :____     :____     :____     :____     :____     :
    // timer_clk        __:|||||____:|||||____||||||____||||||____||||||____||||||____||||||____||||||____||||||____|__
    //                    :         :         :         :         :         :         :         :         :         :
    //                    :         : ________:_________:_________:_________:_________:_________:_________:_________:__
    // timer_epoch_req  __:_________:/||||||||:|||||||||:|||||||||:|||||||||:|||||||||:|||||||||:|||||||||:|||||||||:||
    //                    :         :         :         :         :         :         :         :         :         :
    //                    :         :         :         :         :         :         : ________:_________:_________:__
    // timer_epoch_ack  __:_________:_________:_________:_________:_________:_________:/||||||||:|||||||||:|||||||||:||
    //                    :         :         :         :         :         :         :         :         :         :
    //                    :         :         :         :         :         :         :         :         :         :
    //
    //
    //                    :___    :___    :___    :___    :___    :___    :___    :___    :___    :___    :___    :___
    // signal_clk       __|||||___|||||___|||||___|||||___|||||___|||||___|||||___|||||___|||||___|||||___|||||___|||||
    //                    :       :       :       :       :       :       :       :       :       :       :       :    
    //                    :       :       :       :       : ______:_______:_______:_______:_______:_______:_______:____
    // signal_epoch_req __:_______:_______:_______:_______:/||||||:|||||||:|||||||:|||||||:|||||||:|||||||:|||||||:||||
    //                    :       :       :       :       :       :       :       :       :       :       :       :    
    //                    :       :       :       :       :       :       :       :       :       :       : ______:____
    // signal_epoch_ack __:_______:_______:_______:_______:_______:_______:_______:_______:_______:_______:/||||||:||||
    //                    :       :       :       :       :       :       :       :       :       :       :       :    

    synchronizer   #(                     //
        .WIDTH      ( 1                ), //
        .DEPTH      ( 2                )  //
    ) synchronizer_signal_epoch_req    (  //---------------------------------------------------------------------
        .clk        ( signal_clk       ),    // [I][  1]
        .din        ( timer_epoch_req  ),    // [I][  1]
        .dout       ( signal_epoch_req )    // [O][  1]
    );                                            //
    //                                            ///////////////////////////////////////////////////////////////////////

    
    synchronizer #(
        .WIDTH        ( 1                        ),    //
        .DEPTH        ( 2                        )    //
    ) synchronizer_timer_epoch_ack    (    //---------------------------------------------
        .clk        ( timer_clk                ),    // [I][  1]
        .din        ( signal_epoch_req        ),    // [I][  1]
        .dout        ( timer_epoch_ack        )    // [O][  1]
    );                                            //
    //                                            ///////////////////////////////////////////////////////////////////////


    synchronizer #(                        //
        .WIDTH        ( 1                        ),    //
        .DEPTH        ( 2                        )    //
    ) altera_synchronizers_signal_epoch_ack    (    //---------------------------------------------------------------------
        .clk        ( signal_clk            ),    // [I][  1]
        .din        ( timer_epoch_ack        ),    // [I][  1]
        .dout        ( signal_epoch_ack        )    // [O][  1]
    );                                            //
    //            


    altera_reset_synchronizer timer_rst_synchronizer_0 (
        .reset_in    ( signal_rst            ),    // [I][ 1] Asynchronous reset (Active-High)
        .clk        ( timer_clk                ),    // [I][ 1] The core clock frequency for the H.264 incoming Byte stream.
        .reset_out    ( timer_rst                )    // [O][ 1] The synchronized reset for the H.264 incoming Byte stream.
    );
    //

endmodule : performance_counter