// Author: Kyle D. Gilsdorf
module phase_generator #(parameter integer PHASE_WIDTH = 16, parameter integer STEP = 1) (
    input  wire              clk,
    input  wire              rst_n,
    output reg  [PHASE_WIDTH-1:0] phase
);
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            phase <= {PHASE_WIDTH{1'b0}};
        end else begin
            phase <= phase + STEP;
        end
    end
endmodule
