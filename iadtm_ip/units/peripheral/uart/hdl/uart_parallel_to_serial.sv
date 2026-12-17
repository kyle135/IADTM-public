// Author: Kyle D. Gilsdorf




`default_nettype none
module uart_parallel_to_serial
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int D = 8                     // Width of the data bus
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // Clock signal
    input  wire         rst_n,               // Active low reset
    //--------------------------------------//-------------------------------------------
    // Data to be serialized                // Descriptions
    //--------------------------------------//-------------------------------------------
    output reg          parallel_in_ready,  // Indicates that the module is ready to accept parallel input
    input  wire         parallel_in_valid,  // Valid signal for parallel input (Single Clock pulse)
    input  wire [D-1:0] parallel_in,        // Parallel input data
    //--------------------------------------//-------------------------------------------
    // Serialized Data                      // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         serial_out_ready,   // Indicates that the serial interface wants a new bit
    output reg          serial_out_valid,   // Valid signal for serial output
    output reg          serial_out          // Serial output data
);


    typedef enum int {
        IDLE,
        PARALLEL_IN,
        SERIAL_OUT
    } state_t;

    reg [D-1:0] parallel_in_r;

    always@(posedge clk, negedge rst_n) begin
        if (~rst_n) begin
            serial_out_valid  <= 1'b0;
            serial_out        <= 1'b0;
            parallel_in_ready <= 1'b1;  // FIX: reset HIGH so transmitter can start
            parallel_in_r     <= '0;
        end
        else if (parallel_in_valid && parallel_in_ready) begin
            // Load new byte; mark not-ready while serialising
            serial_out_valid  <= 1'b0;
            serial_out        <= 1'b0;
            parallel_in_ready <= 1'b0;
            parallel_in_r     <= parallel_in;
        end
        else if (!parallel_in_ready && serial_out_ready) begin
            // FIX: output LSB, shift, restore ready for subsequent shifts
            serial_out        <= parallel_in_r[0];
            parallel_in_r     <= {1'b0, parallel_in_r[D-1:1]};
            parallel_in_ready <= 1'b1;
        end
        else if (serial_out_ready) begin
            // Shift out next bit (parallel_in_ready is already 1 here)
            serial_out        <= parallel_in_r[0];
            parallel_in_r     <= {1'b0, parallel_in_r[D-1:1]};
        end
    end

endmodule : uart_parallel_to_serial
`default_nettype wire
