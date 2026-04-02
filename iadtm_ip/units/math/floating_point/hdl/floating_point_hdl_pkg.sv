


package floating_point_hdl_pkg;


    // Floating Point Data Types
    typedef struct packed {
        logic [15:0] sign;   // Sign bit
        logic [7:0]  exponent; // Exponent bits
        logic [23:0] mantissa; // Mantissa bits
    } fp32_s;

    typedef struct packed {
        logic [31:0] sign;   // Sign bit
        logic [15:0] exponent; // Exponent bits
        logic [47:0] mantissa; // Mantissa bits
    } fp64_s;

    typedef struct packed {
        logic [63:0] sign;   // Sign bit
        logic [31:0] exponent; // Exponent bits
        logic [95:0] mantissa; // Mantissa bits
    } fp128_s;


endpackage : floating_point_hdl_pkg;