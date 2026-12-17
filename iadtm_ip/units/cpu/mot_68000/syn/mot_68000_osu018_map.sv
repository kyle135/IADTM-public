// Author: Kyle D. Gilsdorf
// Gate 11 (OSU018): map Yosys's tri-state buffer onto the library. TBUFX1 inverts
// (Y = !A while EN is high), so the data is inverted ahead of it. Used for the two
// tri-state ports, t_dat and t_halt_n.
module \$_TBUF_ (input A, input E, output Y);
    wire w_a_n;
    INVX1  u_inv  (.A(A),     .Y(w_a_n));
    TBUFX1 u_tbuf (.A(w_a_n), .EN(E), .Y(Y));
endmodule
