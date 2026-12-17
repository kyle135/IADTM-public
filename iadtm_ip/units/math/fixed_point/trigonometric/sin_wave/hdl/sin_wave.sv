// Author: Kyle D. Gilsdorf
//-----------------------------------------------------------------------------
// sin_wave: 16-entry sin lookup. phase[7:4] selects one of 16 points around the
// circle (phase is a fraction of a full turn); sample is round(127 * sin(angle)) as a
// signed two's-complement byte. Only WIDTH = 8 is supported. (Until 2026-12-07 the
// table was not a sin: it mixed 0x80 = -128 in as a peak and was not symmetric.)
//-----------------------------------------------------------------------------
module sin_wave #(parameter integer WIDTH = 8) (   // Only 8 is supported
    input  wire [WIDTH-1:0] phase,
    output reg  [WIDTH-1:0] sample
);
    always @(*) begin
        case (phase[7:4])
            4'h0: sample = 8'h00;  // sin(2*pi*0/16) * 127 =    0
            4'h1: sample = 8'h31;  // sin(2*pi*1/16) * 127 =   49
            4'h2: sample = 8'h5A;  // sin(2*pi*2/16) * 127 =   90
            4'h3: sample = 8'h75;  // sin(2*pi*3/16) * 127 =  117
            4'h4: sample = 8'h7F;  // sin(2*pi*4/16) * 127 =  127
            4'h5: sample = 8'h75;  // sin(2*pi*5/16) * 127 =  117
            4'h6: sample = 8'h5A;  // sin(2*pi*6/16) * 127 =   90
            4'h7: sample = 8'h31;  // sin(2*pi*7/16) * 127 =   49
            4'h8: sample = 8'h00;  // sin(2*pi*8/16) * 127 =    0
            4'h9: sample = 8'hCF;  // sin(2*pi*9/16) * 127 =  -49
            4'hA: sample = 8'hA6;  // sin(2*pi*10/16) * 127 =  -90
            4'hB: sample = 8'h8B;  // sin(2*pi*11/16) * 127 = -117
            4'hC: sample = 8'h81;  // sin(2*pi*12/16) * 127 = -127
            4'hD: sample = 8'h8B;  // sin(2*pi*13/16) * 127 = -117
            4'hE: sample = 8'hA6;  // sin(2*pi*14/16) * 127 =  -90
            default: sample = 8'hCF;  // sin(2*pi*15/16) * 127 =  -49
        endcase
    end
endmodule
