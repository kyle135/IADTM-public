



`default_nettype none
module axim_uart_parallel_to_serial
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int D = 8                     // Width of the data bus
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // Clock signal
    input  wire         rstn,               // Active low reset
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

    always@(posedge clk, negedge rstn)
        if (~rstn) begin
            // Serial
            serial_out_valid <= 1'b0;
            serial_out <= 1'b0;
            // Parallel
            parallel_in_ready <= 1'b0;
            parallel_in_r <= parallel_in;            
        end

        else if (parallel_in_valid) begin
            // Serial
            serial_out_valid <= 1'b0;
            serial_out <= 1'b0;            
            // Parallel
            parallel_in_ready <= 1'b0;
            parallel_in_r <= parallel_in;
        end
        else if (~parallel_in_ready & serial_out_ready) begin
            // Serial
            serial_out_valid <= 1'b0;
            serial_out <= parallel_in_r[0]; // Output the least significant bit first
            // Parallel
            parallel_in_ready <= 1'b0;

        end else if (serial_out_ready) begin
            // Serial
            serial_out <= parallel_in_r[0];
            // If the serial output is ready, shift the next bit


            parallel_in_r <= {1'b0, parallel_in_r[D-1:1]};
            
        end else if (~parallel_in_valid
    && serial_out_ready) begin
        // Shift the parallel input data to the serial output
        serial_out <= parallel_in[0]; // Output the least significant bit first
        // Shift the data for the next clock cycle
        
    end else begin
        // Maintain the current state if not valid or ready
        serial_out <= serial_out;
    end


endmodule : axim_uart_parallel_to_serial
`default_nettype wire
