package axim_xbar_hvl_pkg;
  // Deterministic power-on content shared by the SRAM models and the
  // masters' reference models, so reads of never-written bytes are checked.
  function automatic logic [63:0] init_word(input int unsigned slv,
                                            input int unsigned widx);
    logic [31:0] a, b;
    a = (widx * 32'h9E37_79B1) ^ (slv * 32'h85EB_CA6B);
    b = ~widx ^ (slv << 12) ^ 32'h5A5A_0000;
    return {a, b};
  endfunction
endpackage
