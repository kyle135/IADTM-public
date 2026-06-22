
`default_nettype none
module uart_serial_to_parallel
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int D = 8,                    // Width of the data bus
    parameter int C = $clog2(D)             // Width of the counter
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // Clock signal
    input  wire         rstn,               // Active low reset
    //--------------------------------------//-------------------------------------------
    // Data to be serialized                // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg          serial_in_ready,    // 
    input  wire         serial_in_valid,    // 
    input  wire         serial_in,          // 
    //--------------------------------------//-------------------------------------------
    // Serialized Data                      // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         parallel_out_ready, // 
    output reg          parallel_out_valid, // 
    output reg          parallel_out        // 
);


    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------

    //-----------------------------------------------------------------------------------
    // Type definitions
    //-----------------------------------------------------------------------------------
    typedef enum int {
        IDLE,
        SERIAL_IN,
        PARALLEL_OUT
    } state_t;

    //-----------------------------------------------------------------------------------
    // Local Signals
    //----------------------------------------------------------------------------------
    state_t     state_r;
    state_t     state_c;
    reg [C-1:0] serial_count;
    reg [D-1:0] serial_in_r;
    wire        w_unused_serial_in_r;   // Sink for the unused MSB of serial_in_r

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    // Sink the unused MSB of the shift register (parallel_out is only 1 bit wide,
    // so the top bit of serial_in_r is never observed). Behavior unchanged.
    assign w_unused_serial_in_r = &{1'b0, serial_in_r[D-1]};

    always@*
        case(IDLE)
            IDLE: begin
                serial_in_ready = 1'b1;
                if (serial_in_valid) begin
                    state_c = SERIAL_IN;
                end else begin
                    state_c = IDLE;
                end
            end

            SERIAL_IN: begin
                serial_in_ready = 1'b1;
                parallel_out_valid = 1'b0;                
                if (serial_count == C'(D-1)) begin

                    state_c = PARALLEL_OUT;
                end else begin
                    state_c = SERIAL_IN;
                end
            end
            PARALLEL_OUT: begin
                parallel_out_valid = 1'b1;
                if (parallel_out_ready) begin
                    state_c = IDLE;
                end else begin
                    state_c = PARALLEL_OUT;
                end
            end
            default: begin 
                state_c = IDLE;
            end
        endcase

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always@ (posedge clk or negedge rstn) begin
        if (!rstn) begin
            state_r <= IDLE;
        end else begin
            if (serial_in_ready & serial_in_valid) begin
                serial_count <= serial_count + 1;
                serial_in_r <= {serial_in_r[D-2:0], serial_in};
            end
            else if (state_r == PARALLEL_OUT) begin
                serial_count <= {C{1'b0}};
                // NOTE (lint/behavior-preserving): parallel_out is a 1-bit reg
                // while serial_in_r is D bits, so only the LSB is retained. The
                // explicit bit-select preserves the pre-existing truncating
                // behavior and makes it visible to Verilator.
                // SUSPECTED LATENT BUG: parallel_out almost certainly should be
                // [D-1:0] to deliver the assembled byte. Left functionally
                // unchanged per instructions; flag for review.
                parallel_out <= serial_in_r[0];
            end
            state_r <= state_c;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

endmodule : uart_serial_to_parallel
`default_nettype wire
