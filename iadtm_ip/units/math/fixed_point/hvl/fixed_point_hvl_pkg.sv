// Author: Kyle D. Gilsdorf
package fixed_point_hvl_pkg;


    //------------------------------------------------------------------------------------
    // DPI
    //-----------------------------------------------------------------------------------
    // - A context function is aware of the Verilog scope in which it is imported
    // In our case we don't need to maintain state so pure will be the best approach.
    import "DPI-C" pure function int64_t signed_multiply_32(
        input int32_t a,
        input int32_t b);
    import "DPI-C" pure function uint64_t unsigned_multiply_32(
        input uint32_t a,
        input uint32_t b);
    import "DPI-C" pure function uint64_t signed_add_32(
        input int32_t a,
        input int32_t b);
    import "DPI-C" pure function uint64_t unsigned_add_32(
        input uint32_t a,
        input uint32_t b);
    import "DPI-C" pure function uint64_t SignedSub_32(
        input int32_t a,
        input int32_t b);
    import "DPI-C" pure function uint64_t UnsignedSub_32(
        input uint32_t a,
        input uint32_t b);
    import "DPI-C" pure function uint32_t LogicalShift_32(
        input uint32_t a, 
        input uint8_t shift_direction, 
        input uint8_t shift_amount);
    import "DPI-C" pure function int32_t ArithmeticShift_32(
        input int32_t a, 
        input uint8_t shift_direction, 
        input uint8_t shift_amount);
    import "DPI-C" pure function uint32_t CircularShift_32(
        input uint32_t a, 
        input uint8_t shift_direction, 
        input uint8_t shift_amount);


endpackage : fixed_point_hvl_pkg