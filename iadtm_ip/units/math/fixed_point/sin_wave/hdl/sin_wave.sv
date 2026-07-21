module sin_wave #(parameter integer WIDTH = 8) (
    input  wire [WIDTH-1:0] phase,
    output reg  [WIDTH-1:0] sample
);
    always @(*) begin
        case (phase[7:4])
            4'h0: sample = 8'h00;
            4'h1: sample = 8'h10;
            4'h2: sample = 8'h20;
            4'h3: sample = 8'h40;
            4'h4: sample = 8'h60;
            4'h5: sample = 8'h7F;
            4'h6: sample = 8'h80;
            4'h7: sample = 8'h7F;
            4'h8: sample = 8'h60;
            4'h9: sample = 8'h40;
            4'hA: sample = 8'h20;
            4'hB: sample = 8'h10;
            4'hC: sample = 8'h00;
            4'hD: sample = 8'hF0;
            4'hE: sample = 8'hE0;
            default: sample = 8'hC0;
        endcase
    end
endmodule
