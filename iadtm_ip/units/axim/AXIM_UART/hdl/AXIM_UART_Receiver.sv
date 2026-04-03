
`default_nettype none
module axim_uart_receiver
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter CLK_FREQ = 100_000_000,       // Clock frequency in hertz
    parameter int D = 8                     // Width of the data bus
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire       clk,                  // Clock Signal
    input  wire       rstn,                 // Reset (Active-Low)
    //--------------------------------------//-------------------------------------------
    // Configuration and Status Signals     // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire        oversampling_mode,   // Oversampling mode
    input  wire [15:0] baud_rate,           // Baud rate
    input  wire        stop_count,          // Stop bit count
    input  wire [ 1:0] data_count,          // Data bit count
    input  wire        capture,              // Capture signal
    input  wire        rx_clk,                // Receive clock signal
    //--------------------------------------//-------------------------------------------
    // External uart Signals                // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire RTS,                        // Request to Send
    output reg  CTS,                        // Clear to Send
    input  wire RxD                         // Serial Receive Data
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------


    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    // The state machine for the uart receiver requires a start state for the start-bit 
    // and a data state for receiving the data along with a stop state for terminating
    // the transfer.
    //                                P
    // ________ S D D D D D D D D D D A S S _______________ S . . .
    // ////////|T|A|A|A|A|A|A|A|A|A|A|R|T|T|///////////////|T|.|.|.
    // ////////|A|T|T|T|T|T|T|T|T|T|T|I|O|O|///////////////|A|.|.|.
    // ////////|R|A|A|A|A|A|A|A|A|A|A|T|P|P|///////////////|R|.|.|.
    // ////////|T|0|1|2|3|4|5|6|7|7|8|Y|0|1|///////////////|T|.|.|.
    // '-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-'-
    typedef enum int {
        IDLE,                   // Idle state
        START,                  // Start bit state
        DATA,                   // Data bit state
        PARITY,                 // Parity bit state
        STOP                    // Stop bit state
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local Nets
    //-----------------------------------------------------------------------------------
    wire        parallel_out_ready;                 // Parallel output ready signal
    wire        parallel_out_valid;                 // Parallel output valid signal
    wire        parallel_out;                       // Parallel output data
    wire        clk_positive_edge_detect;           // Receive clock edge detect signal
    wire        clk_negative_edge_detect;           // Receive clock edge detect signal
    wire        enable_rx;                          // Enable receive
    wire        enable_sipo;                        // Enable Serial to Parallel conversion
    state_t     state_c;                            // Current state
    state_t     state_r;                            // Next state
    reg         data_count_r;                       // Data bit counter
    reg         stop_count_r;                       // Stop bit counter
    reg         rx_clk_r;                           // Registered Receive clock 
    wire        serial_in_ready;                    // Serial input ready signal

    //-----------------------------------------------------------------------------------
    // Combinational Logic and Contiunous Assignments
    //-----------------------------------------------------------------------------------
    assign clk_positive_edge_detect = rx_clk & ~rx_clk_r; // Rising edge detect
    assign clk_negative_edge_detect = ~rx_clk & rx_clk_r; // Falling edge detect
    assign enable_rx = clk_positive_edge_detect & capture & RTS & serial_in_ready;
    assign enable_sipo = clk_negative_edge_detect & capture & RTS & serial_in_ready & (state_r == DATA);

    always @*
        case(state_r)
            IDLE: begin
                if (enable_rx) begin
                    CTS = 1'b1;
                    state_c = START;
                end
                else begin
                    CTS = 1'b0;
                    state_c = START;
                end
            end
            // The uart data transmission line is normally held at a high voltage level 
            // when it’s not transmitting data. To start the transfer of data, the 
            // transmitting uart pulls the transmission line from high to low for one (1)
            // clock cycle. When the receiving uart detects the high to low voltage 
            // transition, it begins reading the bits in the data frame at the frequency 
            // of the baud rate.                
            START: begin
            
                if (enable_rx) begin
                    state_c = DATA;
                end
                else begin
                    state_c = START;
                end
            end
            // The data frame contains the actual data being transferred. It can be five
            // (5) bits up to eight (8) bits long if a parity bit is used. If no parity 
            // bit is used, the data frame can be nine (9) bits long. In most cases, the
            // data is sent with the least significant bit first.
            DATA: begin
                if (enable_rx & (data_count_r == 0)) begin
                    state_c = STOP;
                end
                else begin
                    state_c = DATA;
                end
            end
            // Parity describes the evenness or oddness of a number. The parity bit is 
            // a way for the receiving uart to tell if any data has changed during 
            // transmission. Bits can be changed by electromagnetic radiation, mismatched
            // baud rates, or long-distance data transfers.
            PARITY: begin

            end
            // To signal the end of the data packet, the sending uart drives the data 
            // transmission line from a low voltage to a high voltage for one (1) to two
            // (2) bit(s) duration.
            STOP: begin
                if (enable_rx & (stop_count_r == 0)) begin
                    state_c = IDLE;
                end
                else begin
                    state_c = STOP;
                end
            end
        endcase

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always@(posedge rx_clk, negedge rstn)
        if (~rstn) begin
            rx_clk_r <= 1'b0;
            data_count_r <= 3'b0;
            stop_count_r <= 3'b0;
            state_r <= IDLE;

        end
        else begin
            rx_clk_r <= rx_clk;

            if (state_r == IDLE) begin                
                data_count_r <= data_count;
                stop_count_r <= stop_count;
            end else if (state_r == DATA) begin
                data_count_r <= data_count - 1;
            end else if (state_r == STOP) begin
                stop_count_r <= stop_count - 1;
            end

            state_r <= state_c;
        end


    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------    
    axim_uart_serial_to_parallel
    #(  //-----------------------------------------//------------------------------------
        // Parameters                              // Descriptions
        //-----------------------------------------//------------------------------------
        .D                  ( 8                 )) // Width of the data bus
    u_AXIM_UART_SerialToParallel                   //------------------------------------
    (   //-----------------------------------------//------------------------------------
        // Global Signals                          // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .clk                ( clk               ), // [I][1] Clock signal
        .rstn               ( rstn              ), // [I][1] Active low reset
        //-----------------------------------------//------------------------------------
        // Data to be serialized                   // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .serial_in_ready    ( serial_in_ready   ), // [O][1] Ready for serial data
        .serial_in_valid    ( enable_sipo       ), // [I][1] Serial data is valid
        .serial_in          ( RxD               ), // [I][1] Serial data
        //-----------------------------------------//------------------------------------
        // Serialized Data                         // Direction, Size & Descriptions
        //-----------------------------------------//------------------------------------
        .parallel_out_ready ( parallel_out_ready), // [I][1] Parallel data is ready
        .parallel_out_valid ( parallel_out_valid), // [O][1] Parallel data is valid
        .parallel_out       ( parallel_out      ));// [O][D] Parallel data



endmodule : axim_uart_receiver
`default_nettype wire

