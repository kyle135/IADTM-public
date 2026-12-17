// Author: Kyle D. Gilsdorf

`default_nettype none
module uart_serial_to_parallel
#(  //--------------------------------------//-------------------------------------------
    // Parameters                           // Descriptions
    //--------------------------------------//-------------------------------------------
    parameter int D = 8,                    // Width of the data bus
    parameter int C = clogb2(D)             // Width of the counter
)  (//--------------------------------------//-------------------------------------------
    // Global Signals                       // Descriptions
    //--------------------------------------//-------------------------------------------
    input  wire         clk,                // Clock signal
    input  wire         rst_n,               // Active low reset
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
    output reg [D-1:0]  parallel_out        // 
);

    //-----------------------------------------------------------------------------------
    // Local Parameters
    //-----------------------------------------------------------------------------------
    // XST 14.7 does not support the $clog2 system function in parameter
    // expressions; this is the standard Xilinx-template recursive-shift
    // replacement (same result, portable to every toolchain in this repo).
    function integer clogb2(input integer bit_depth);
        for (clogb2 = 0; bit_depth > 0; clogb2 = clogb2 + 1)
            bit_depth = bit_depth >> 1;
    endfunction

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

    //-----------------------------------------------------------------------------------
    // Continuous Assignments and Combinational Logic
    //-----------------------------------------------------------------------------------
    always @* begin
        serial_in_ready = 1'b0;
        parallel_out_valid = 1'b0;
        state_c = state_r;

        case (state_r)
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
    end

    //-----------------------------------------------------------------------------------
    // Sequential Logic
    //-----------------------------------------------------------------------------------
    always@ (posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state_r <= IDLE;
            serial_count <= {C{1'b0}};
            serial_in_r <= {D{1'b0}};
            parallel_out <= {D{1'b0}};
        end else begin
            if (serial_in_ready & serial_in_valid) begin
                serial_count <= serial_count + 1;
                serial_in_r <= {serial_in_r[D-2:0], serial_in};
                if ((state_r == SERIAL_IN) && (serial_count == C'(D-1))) begin
                    parallel_out <= {serial_in_r[D-2:0], serial_in};
                end
            end
            else if (state_r == PARALLEL_OUT) begin
                serial_count <= {C{1'b0}};
            end
            state_r <= state_c;
        end
    end

    //-----------------------------------------------------------------------------------
    // Module Instances
    //-----------------------------------------------------------------------------------

endmodule : uart_serial_to_parallel
`default_nettype wire
