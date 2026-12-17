// Author: Kyle D. Gilsdorf


package cache_controller_design_package;
    parameter BYTE_WIDTH_IN_BITS             = 8;                                                             //
    parameter DATA_WIDTH_IN_BITS             = 32;                                                            //
    parameter DATA_WIDTH_IN_BYTES            = DATA_WIDTH_IN_BITS/BYTE_WIDTH_IN_BITS;                         // 4

    parameter CACHE_LINE_SIZE_IN_BITS        = 512                                                            //
    parameter CACHE_LINE_SIZE_IN_BYTES       = CACHE_LINE_SIZE_IN_BITS/BYTE_WIDTH_IN_BITS;                    // 64

    parameter DIRECT_MAPPED_CACHE_INDEX_WIDTH = $log2(CACHE_LINE_SIZE_IN_BYTES) - $log2(DATA_WIDTH_IN_BYTES); // 16

    
    typedef bit [DIRECT_MAPPED_CACHE_INDEX_WIDTH-1:0] cache_tag;
    typedef bit [             DATA_WIDTH_IN_BITS-1:0] cache_data 

    typedef struct {
        bit                       valid, // [37]     1 indicates the cache line is storing valid data, 0 - indicates invalid (garbage)
        bit                       dirty, // [36]   
        direct_mapped_cache_tag   tag,   // [35:32]
        direct_mapped_cache_data  data   // [31: 0]
    } direct_mapped_cache_entry;

endpackage : cache_controller_design_package
