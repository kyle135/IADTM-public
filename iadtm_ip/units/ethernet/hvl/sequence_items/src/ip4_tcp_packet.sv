// Author: Kyle D. Gilsdorf
class ip4_tcp_packet extends udp_packet;
    typedef ip4_tcp_packet this_type_t;
    //-----------------------------------------------------------------------------------------------------------------
    // Attributes
    //-----------------------------------------------------------------------------------------------------------------
    rand bit [ 7:0]               ip4_padding;                  // [191:184]
    rand bit [23:0]               ip4_options;                  // [183:160]
    rand bit [31:0]               ip4_destination_ip_address;   // [159:128]
    rand bit [31:0]               ip4_source_ip_address;        // [127: 96]
    rand bit [15:0]               ip4_tcp_checksum;             // [ 95: 80]
    rand bit [ 7:0]               ip4_protocol;                 // [ 79: 72] Protocol
    rand bit [ 7:0]               ip4_time_to_live;             // [ 71: 64] How many seconds the packet has left before being
    // discarded. This field indicates where in the datagram this fragment belongs. The fragment
    // offset is measured in units of 8 octets (64 bits). The first fragment has offset zero.
    rand bit [12:0]               ip4_fragment_offset;          // [ 63: 51]
    rand ip4_flags_t              ip4_flags;                    // [ 50: 48] Flags
    rand bit [15:0]               ip4_identification;           // [ 47: 32] Identification (2 Bytes)
    rand bit [15:0]               ip4_total_length;             // [ 31: 16] Total Length (2 Bytes)
    rand ip4_type_of_service_t    ip4_type_of_service;          // [ 15:  8] Type of Service
    rand bit [3:0]                ip4_internet_header_length;   // [  7:  4] Internet Header Length
    rand ipx_version_t            ip4_version;                  // [  3:  0] IP Version
    // Meta Class Attributes                                    //---------------------------------
    checksum_type_t               upd_checksum_type;
    checksum_type_t               tcp_checksum_type;

`uvm_object_utils (ip4_tcp_packet)

    //------------------------------------------------------------------------------------------------------------------
    //  Group: Constraints
    //------------------------------------------------------------------------------------------------------------------

    //------------------------------------------------------------------------------------------------------------------
    // Constructor
    //------------------------------------------------------------------------------------------------------------------
    function new(string name = "ip4_tcp_packet");
    begin
        super.new ( name );
    end
    endfunction: new
    //-----------------------------------------------------------------------------------------------------------------
    // Factory Overrides
    //-----------------------------------------------------------------------------------------------------------------
    virtual function string convert2string ( );
    string s;
    begin
        s = super.convert2string ( );
        s = { s, $psprintf( "\n[%7d:%7d] ip4.destination_ip_address[31:0]    0x%08x (%d.%d.%d.%d)",        271, 240,
            this.ip4_destination_ip_address,
            this.ip4_destination_ip_address[31:24],
            this.ip4_destination_ip_address[23:16],
            this.ip4_destination_ip_address[15: 8],
            this.ip4_destination_ip_address[ 7: 0] ) };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.source_ip_address[31:0]         0x%08x (%d.%d.%d.%d)",        239, 208,
            this.ip4_source_ip_address,
            this.ip4_source_ip_address[31:24],
            this.ip4_source_ip_address[23:16],
            this.ip4_source_ip_address[15: 8],
            this.ip4_source_ip_address[ 7: 0]        ) };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.header_checksum[15:0]           0x%04x ",                    207, 192, this.ip4_tcp_checksum[15:0]                                                        )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.protocol[7:0]                   0x%02x ",                    191, 184, this.ip4_protocol[7:0]                                                            )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.time_to_live[7:0]               0x%02x (%d Seconds)",        183, 176, this.ip4_time_to_live[7:0],            this.ip4_time_to_live[7:0]                    )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.fragment_offset[12:0]           0x%04x ",                    175, 163, this.ip4_fragment_offset[12:0]                                                    )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.flags[2:0]                      0x%01x ",                    162, 160, this.ip4_flags[2:0]                                                                )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.identification[15:0]            0x%04x",                    159, 144, this.ip4_identification[15:0]                                                        )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.total_length[15:0]              0x%04x (%d Bytes)",         143, 128, this.ip4_total_length[15:0],            this.ip4_total_length[15:0]                    )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.type_of_service.reserved        0x%01x",                    127, 127, 0                                                                                    )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.type_of_service.cost            0x%01x (%s)",                126, 126, this.ip4_type_of_service.cost,        this.ip4_type_of_service.cost.name ( )        )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.type_of_service.reliability     0x%01x (%s)",                125, 125, this.ip4_type_of_service.reliability,    this.ip4_type_of_service.reliability.name ())    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.type_of_service.delay           0x%01x (%s)",                124, 124, this.ip4_type_of_service.delay,        this.ip4_type_of_service.delay.name ( )     )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.type_of_service.throughput      0x%01x (%s)",                123, 123, this.ip4_type_of_service.throughput,    this.ip4_type_of_service.throughput.name ( ))    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.type_of_service.precedence[2:0] 0x%01x (%s)",                122, 120, this.ip4_type_of_service.precedence,    this.ip4_type_of_service.precedence.name ( ))    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.internet_header_length[3:0]     0x%01x (%1d 32-bit words)",119, 116, this.ip4_internet_header_length,        this.ip4_internet_header_length                )    };
        s = { s, $psprintf( "\n[%7d:%7d] ip4.ip_version[3:0]                 0x%01x (%s)",                115, 112, this.ip4_version,                        this.ip4_version.name ( )                    )    };
        return s;
    end
    endfunction : convert2string

    virtual function void unpack;
    ref byteStream_t byteStream;
    begin
        { this.ip4_version[3:0],this.ip4_internet_header_length[3:0]   } = byteStream.pop_front( );
        {                        this.ip4_type_of_service[7:0]         } = byteStream.pop_front( );
        {                        this.ip4_total_length[15:8]           } = byteStream.pop_front( );
        {                        this.ip4_total_length[ 7:0]           } = byteStream.pop_front( );
        {                        this.ip4_identification[15:8]         } = byteStream.pop_front( );
        {                        this.ip4_identification[ 7:0]         } = byteStream.pop_front( );
        { this.ip4_flags[2:0],   this.ip4_fragment_offset[12:8]        } = byteStream.pop_front( );
        {                        this.ip4_fragment_offset[ 7:0]        } = byteStream.pop_front( );
        {                        this.ip4_time_to_live[7:0]            } = byteStream.pop_front( );
        {                        this.ip4_protocol[7:0]                } = byteStream.pop_front( );
        {                        this.ip4_tcp_checksum[15:8]           } = byteStream.pop_front( );
        {                        this.ip4_tcp_checksum[ 7:0]           } = byteStream.pop_front( );
        {                        this.ip4_source_ip_address[31:24]     } = byteStream.pop_front( );
        {                        this.ip4_source_ip_address[23:16]     } = byteStream.pop_front( );
        {                        this.ip4_source_ip_address[15: 8]     } = byteStream.pop_front( );
        {                        this.ip4_source_ip_address[ 7: 0]     } = byteStream.pop_front( );
        {                        this.ip4_destination_ip_address[31:24]} = byteStream.pop_front( );
        {                        this.ip4_destination_ip_address[23:16]} = byteStream.pop_front( );
        {                        this.ip4_destination_ip_address[15: 8]} = byteStream.pop_front( );
        {                        this.ip4_destination_ip_address[ 7: 0]} = byteStream.pop_front( );

        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.version[3:0]                 0x%01x", 115, 112, this.ip4_version[3:0]                ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.internet_header_length[3:0]  0x%01x", 119, 116, this.ip4_internet_header_length[3:0] ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.type_of_service[7:0]         0x%02x", 127, 120, this.ip4_type_of_service[7:0]        ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.total_length[15:0]           0x%02x", 143, 128, this.ip4_total_length[15:0]          ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.identification[15:0]         0x%04x", 159, 144, this.ip4_identification[15:0]        ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.flags[2:0]                   0x%01x", 162, 160, this.ip4_flags[2:0]                  ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.fragment_offset[12:0]        0x%04x", 175, 163, this.ip4_fragment_offset[12:0]       ), UVM_FULL)       
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.time_to_live[7:0]            0x%02x", 183, 176, this.ip4_time_to_live[7:0]           ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.protocol[7:0]                0x%02x", 191, 184, this.ip4_protocol[7:0]               ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.tcp_checksum[15:0]           0x%04x", 207, 192, this.ip4_tcp_checksum[15:0]          ), UVM_FULL)
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.source_ip_address[31:0]      0x%08x", 239, 208, this.ip4_source_ip_address[31:0]     ), UVM_FULL)       
        `uvm_info("UNPACK", $psprintf("[%7d:%7d] ip4.destination_ip_address[3:0]  0x%08x", 271, 240, this.ip4_destination_ip_address[31:0]), UVM_FULL)

        super.unpack( byteStream );
    end
    endfunction : unpack

    virtual function void pack;
    ref byteStream_t byteStream;
    begin
        super.pack( byteStream );

        `uvm_info("PACK",        $psprintf ( "[%7d:%7d] ip4.destination_ip_address[3:0]  0x%08x",    271, 240, this.ip4_destination_ip_address[31:0]    ), UVM_FULL )
        `uvm_info("PACK",     $psprintf ( "[%7d:%7d] ip4.source_ip_address[31:0]      0x%08x",    239, 208, this.ip4_source_ip_address[31:0]        ), UVM_FULL )
        `uvm_info("PACK",        $psprintf ( "[%7d:%7d] ip4.tcp_checksum[15:0]           0x%04x",    207, 192, this.ip4_tcp_checksum[15:0]            ), UVM_FULL )
        `uvm_info("PACK",     $psprintf ( "[%7d:%7d] ip4.protocol[7:0]                0x%02x",    191, 184, this.ip4_protocol[7:0]                ), UVM_FULL )
        `uvm_info("PACK",        $psprintf ( "[%7d:%7d] ip4.time_to_live[7:0]            0x%02x",    183, 176, this.ip4_time_to_live[7:0]            ), UVM_FULL )
        `uvm_info("PACK",     $psprintf ( "[%7d:%7d] ip4.fragment_offset[12:0]        0x%04x",    175, 163, this.ip4_fragment_offset[12:0]        ), UVM_FULL )
        `uvm_info("PACK", $psprintf ( "[%7d:%7d] ip4.flags[2:0]                   0x%01x",    162, 160, this.ip4_flags[2:0]                    ), UVM_FULL )
        `uvm_info("PACK", $psprintf ( "[%7d:%7d] ip4.identification[15:0]         0x%04x",    159, 144, this.ip4_identification[15:0]            ), UVM_FULL )
        `uvm_info("PACK", $psprintf ( "[%7d:%7d] ip4.total_length[15:0]           0x%02x",    143, 128, this.ip4_total_length[15:0]            ), UVM_FULL )
        `uvm_info("PACK", $psprintf ( "[%7d:%7d] ip4.type_of_service[7:0]         0x%02x",    127, 120, this.ip4_type_of_service[7:0]            ), UVM_FULL )
        `uvm_info("PACK", $psprintf ( "[%7d:%7d] ip4.internet_header_length[3:0]  0x%01x",    119, 116, this.ip4_internet_header_length[3:0]    ), UVM_FULL )
        `uvm_info("PACK", $psprintf ( "[%7d:%7d] ip4.version[3:0]                 0x%01x",    115, 112, this.ip4_version[3:0]                    ), UVM_FULL )

        byteStream.push_front ( 8'( {                        this.ip4_destination_ip_address[ 7: 0]} ) );
        byteStream.push_front ( 8'( {                        this.ip4_destination_ip_address[15: 8]} ) );
        byteStream.push_front ( 8'( {                        this.ip4_destination_ip_address[23:16]} ) );
        byteStream.push_front ( 8'( {                        this.ip4_destination_ip_address[31:24]} ) );
        byteStream.push_front ( 8'( {                        this.ip4_source_ip_address[ 7: 0]     } ) );
        byteStream.push_front ( 8'( {                        this.ip4_source_ip_address[15: 8]     } ) );
        byteStream.push_front ( 8'( {                        this.ip4_source_ip_address[23:16]     } ) );
        byteStream.push_front ( 8'( {                        this.ip4_source_ip_address[31:24]     } ) );
        byteStream.push_front ( 8'( {                        this.ip4_tcp_checksum[ 7:0]           } ) );
        byteStream.push_front ( 8'( {                        this.ip4_tcp_checksum[15:8]           } ) );
        byteStream.push_front ( 8'( {                        this.ip4_protocol[7:0]                } ) );
        byteStream.push_front ( 8'( {                        this.ip4_time_to_live[7:0]            } ) );
        byteStream.push_front ( 8'( {                        this.ip4_fragment_offset[ 7:0]        } ) );
        byteStream.push_front ( 8'( { this.ip4_flags[2:0],    this.ip4_fragment_offset[12:8]        } ) );
        byteStream.push_front ( 8'( {                        this.ip4_identification[ 7:0]         } ) );
        byteStream.push_front ( 8'( {                        this.ip4_identification[15:8]         } ) );
        byteStream.push_front ( 8'( {                        this.ip4_total_length[ 7:0]           } ) );
        byteStream.push_front ( 8'( {                        this.ip4_total_length[15:8]           } ) );
        byteStream.push_front ( 8'( {                        this.ip4_type_of_service[7:0]         } ) );
        byteStream.push_front ( 8'( { this.ip4_version[3:0],this.ip4_internet_header_length[3:0]  } ) );
    end
    endfunction : pack

    function bit do_compare (
        uvm_object        rhs,
        uvm_comparer    comparer
    );
    ip4_tcp_packet    packet;
    bit                optVerbose = FALSE;
    begin
        //----------------------------------------------------------//-----------------------------------------
        if ( $cast ( packet, rhs ) == FALSE ) begin                    //
            `uvm_fatal    ( "COMPARE", "$cast failed..." )            //
        end                                                            //
        `uvm_info    ( "COMPARE", "$cast passed...", UVM_FULL )
        //----------------------------------------------------------//--------------------------------------------------
        if ( super.do_compare ( packet, comparer ) == FAILURE ) return FAILURE;
        `uvm_info    ( "COMPARE", "super.do_compare ( ) passed...", UVM_FULL )
        //----------------------------------------------------------//---------------------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.destination_ip_address[31:0]"        ),    // Name for printing miscompares.
            .lhs    ( ip4_destination_ip_address[31:0]            ),    // 
            .rhs    ( packet.ip4_destination_ip_address[31:0]    ),    //
            .size    ( 32                                        ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.destination_ip_address[31:0] comparison passed...", UVM_FULL )
        ///////////////////////////////////////////////////////////////--------------------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.source_ip_address[31:0]"                ),    // Name for printing miscompares.
            .lhs    ( ip4_source_ip_address[31:0]                ),    //
            .rhs    ( packet.ip4_source_ip_address[31:0]        ),    //
            .size    ( 32                                        ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.source_ip_address comparison passed...", UVM_FULL )
        //----------------------------------------------------------//-------------------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.tcp_checksum[15:0]"                    ),    // Name for printing miscompares.
            .lhs    ( ip4_tcp_checksum[15:0]                    ),    // 
            .rhs    ( packet.ip4_tcp_checksum[15:0]                ),    //
            .size    ( 16                                        ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.tcp_checksum[15:0] comparison passed...", UVM_FULL )
        //--------------------------------------- ip4.protocol[7:0] //-----------------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.protocol[7:0]"                        ),    // Name for printing miscompares.
            .lhs    ( ip4_protocol[7:0]                            ),    //
            .rhs    ( packet.ip4_protocol[7:0]                    ),    //
            .size    ( 8                                            ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.protocol[7:0] comparison passed...", UVM_FULL )
        ///////////////////////////////////// ip4.time_to_live[7:0] //---------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.time_to_live[7:0]"                    ),    // Name for printing miscompares.
            .lhs    ( ip4_time_to_live[7:0]                        ),    // The left-hand-side 
            .rhs    ( packet.ip4_time_to_live[7:0]                ),    //
            .size    ( 8                                            ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4_time_to_live[7:0] comparison passed.", UVM_FULL )
        //----------------------------------------------------------//-------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4_fragment_offset[12:0]"                ),    // Name for printing miscompares.
            .lhs    ( ip4_fragment_offset[12:0]                    ),    //
            .rhs    ( packet.ip4_fragment_offset[12:0]            ),    //
            .size    ( 13                                        ) )    // The number of bits to compare.
        ) return FAILURE;
        `uvm_info    ( "COMPARE", "ip4.fragment_offset[12:0] comparison passed.", UVM_FULL )
        //----------------------------------------------------------//-------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.flags[2:0]"                            ),    // Name for printing miscompares.
            .lhs    ( ip4_flags[2:0]                            ),    //
            .rhs    ( packet.ip4_flags[2:0]                        ),    //
            .size    ( 3                                            ) )    // The number of bits to compare.
         ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.flags[2:0] comparison passed.", UVM_FULL )
        //----------------------------------------------------------//-------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.identification[15:0]"                ),    // Name for printing miscompares.
            .lhs    ( ip4_identification[15:0]                    ),    // The left-hand-side 
            .rhs    ( packet.ip4_identification[15:0]            ),    //
            .size    ( 16                                        ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.identification[15:0] comparison passed...", UVM_FULL )
        //----------------------------------------------------------//-----------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.total_length[15:0]"                    ),    // Name for printing miscompares.
            .lhs    ( ip4_total_length[15:0]                    ),    //
            .rhs    ( packet.ip4_total_length[15:0]                ),    //
            .size    ( 16                                        ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info ( "COMPARE", "ip4.total_length[15:0] comparison passed...", UVM_FULL )
        //----------------------------------------------------------//-----------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.type_of_service[7:0]"                ),    // Name for printing miscompares.
            .lhs    ( ip4_type_of_service[7:0]                    ),    // 
            .rhs    ( packet.ip4_type_of_service[7:0]            ),    //
            .size    ( 8                                            ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.type_of_service[7:0] comparison passed...", UVM_FULL )
        //----------------------------------------------------------//-----------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.internet_header_length[3:0]"            ),    // Name for printing miscompares.
            .lhs    ( ip4_internet_header_length[3:0]            ),    //  
            .rhs    ( packet.ip4_internet_header_length[3:0]    ),    //
            .size    ( 4                                            ) )    // The number of bits to compare.
        ) return FAILURE;                                            //
        `uvm_info    ( "COMPARE", "ip4.internet_header_length[3:0] comparison passed...", UVM_FULL )
        //-------------------------------------------------------------------------------------------------------------
        if ( !comparer.compare_field(                                // Call the UVM Comparison operation
            .name    ( "ip4.version[7:0]"                        ),    // Name for printing miscompares.
            .lhs    ( ip4_version[7:0]                            ),    // 
            .rhs    ( packet.ip4_version[7:0]                    ),    //
            .size    ( 8                                            ) )    // The number of bits to compare.
        ) return FAILURE;
        `uvm_info    ( "COMPARE", "ip4.version comparison passed...", UVM_FULL )
        //-------------------------------------------------------------------------------------------------------------
        return SUCCESS;
    end
    endfunction

    function automatic void do_copy ( uvm_object rhs );
    ip4_tcp_packet packet;
    begin
        `uvm_info    ( "do_copy", "do_copy - ENTER", UVM_DEBUG )

        if ( rhs == null ) begin                                            // Check if the object being passed in is even real.
            `uvm_error( get_name ( ), "rhs does not point to a valid memory location" )
            return;
        end else if ( ! $cast( packet, rhs ) ) begin
            `uvm_error( get_name(), "rhs is not a ip4.tcp_packet transaction" )
            return;
        end else begin
            super.do_copy ( packet );
            this.ip4_destination_ip_address = packet.ip4_destination_ip_address;
            this.ip4_source_ip_address      = packet.ip4_source_ip_address;
            this.ip4_tcp_checksum           = packet.ip4_tcp_checksum;
            this.ip4_protocol               = packet.ip4_protocol;
            this.ip4_time_to_live           = packet.ip4_time_to_live;
            this.ip4_fragment_offset        = packet.ip4_fragment_offset;
            this.ip4_flags                  = packet.ip4_flags;
            this.ip4_identification         = packet.ip4_identification;
            this.ip4_total_length           = packet.ip4_total_length;
            this.ip4_type_of_service        = packet.ip4_type_of_service;
            this.ip4_internet_header_length = packet.ip4_internet_header_length;
            this.ip4_version                = packet.ip4_version;
        end
        `uvm_info    ( "do_copy", "do_copy - EXIT", UVM_DEBUG )
    end
    endfunction : do_copy

    //-------------------------------------------------------------------------------------------------------------
    // Checksum Functions
    //-------------------------------------------------------------------------------------------------------------
    function void generate_upd_checksum;
    // Local Variables
    bit [16:0] sum                        = 32'd0;
    bit [15:0] valueToBeSummed            = 16'd0;
    bit [16:0] summedValueWithOverflow    = 17'd0;
    bit [15:0] overflowCorrectedSum        = 16'd0;
    begin
        if ( this.upd_checksum_type == GOOD ) begin : UPD_CHECKSUM
            `uvm_fatal ( "CHECKSUM", "UDP Checksum is not done for IPv4." )
        end else if ( this.upd_checksum_type == NONE ) begin : NO_UPD_CHECKSUM
            sum = 17'h1FFFF;
        end else begin : RANDOM_CHECKSUM
            sum = 17'( $random ( ) & 17'h1FFFF );
         end
        this.udp_checksum = ~sum[14:0];
    end
    endfunction : generate_upd_checksum

    function void generate_tcp_checksum;                    //--------------------------------------------------------------------------------------------------------------------------------
    // Local Variables                                        //
    bit [16:0]    sum            = 17'd0;                        //
    begin                                                    //-------------------------------------------------------------------------------------
        if ( this.tcp_checksum_type == GOOD ) begin            // We are going to generate a good checksum
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 0][ 15:  0][63:48] eth.destination_mac_address[47:32]   NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 0][ 31: 16][47:32] eth.destination_mac_address[31:16]   NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 0][ 47: 32][32:16] eth.destination_mac_address[15: 0]   NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 0][ 63: 48][15: 0] eth.source_mac_address[47:32]        NO CHECK    ", UVM_DEBUG    );    //
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//           
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 1][ 79: 64][63:48] eth.source_mac_address[31:16]        NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 1][ 95: 80][47:32] eth.source_mac_address[15: 0]        NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 1][111: 96][31:16] eth.eth_type[15:0]                   NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checkusm [CYCLE 1][115:112][15:12] ip4.ip_version[3:0]                  CHECK BELOW ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checkusm [CYCLE 1][119:116][11: 8] ip4.internet_header_length[3:0]      CHECK BELOW ", UVM_DEBUG    );    //
            sum[16:0] = update_sum ( {    this.ip4_version[3:0],                                                                                                                                //
                                        this.ip4_internet_header_length[3:0],                                                                                                                //
                                        this.ip4_type_of_service[7:0]             }, sum[16:0], "[CYCLE 1][127:120][ 7: 0] ip4.type_of_service[7:0]             CHECK HERE  "                );    //
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//
            `uvm_info ( "CHECKSUM",                                         "generate_checkusm [CYCLE 2][143:128][63:48] ip4.total_legnth[15:0]               CHECK AT END", UVM_DEBUG    );    //
            sum[15:0] = update_sum ( {    this.ip4_identification[15:0]            }, sum[16:0], "[CYCLE 2][159:144][47:32] ip4.identification[15:0]             CHECK       "                );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 2][162:160][31:29] ip4.flags[2:0]                       CHECK       ", UVM_DEBUG    );    //
            sum[16:0] = update_sum ( {    this.ip4_flags[2:0],                                                                                                                                //
                                        this.ip4_fragment_offset[12:0]            }, sum[16:0], "[CYCLE 2][175:163][28:16] ip4.fragment_offset[12:0]            CHECK       "                );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 2][183:176][15: 8] ip4.time_to_live[7:0]                CHECK       ", UVM_DEBUG    );    //
            sum[16:0] = update_sum ( {    this.ip4_time_to_live[7:0],                                                                                                                            //
                                        this.ip4_protocol[7:0]                    }, sum[16:0], "[CYCLE 2][191:184][ 7: 0] ip4.protocol[7:0]                    CHECK       "                );    //
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 3][207:192][63:48] ip4.header_checksum[15:0]            GENERATING  ", UVM_DEBUG    );    //           
            sum[16:0] = update_sum ( {    this.ip4_source_ip_address[31:16]        }, sum[16:0], "[CYCLE 3][223:208][47:32] ip4.source_ip_address[31:16]         CHECK       "                );    //
            sum[16:0] = update_sum ( {    this.ip4_source_ip_address[15: 0]        }, sum[16:0], "[CYCLE 3][239:224][31:16] ip4.source_ip_address[15: 0]         CHECK       "                );    //
            sum[16:0] = update_sum ( {    this.ip4_destination_ip_address[31:16]    }, sum[16:0], "[CYCLE 3][255:240][15: 0] ip4.destination_ip_address[31:16]    CHECK       "                );    //
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//
            sum[16:0] = update_sum ( {    this.ip4_destination_ip_address[15: 0]    }, sum[16:0], "[CYCLE 4][271:256][63:48] ip4.destination_ip_address[15:0]     CHECK       "                );    //
               `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 4][287:272][47:32] udp.source_port[15:0]                NO CHECK    ", UVM_DEBUG    );    //
               `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 4][303:288][31:16] udp.destination_port[15:0]           NO CHECK    ", UVM_DEBUG    );    //
             `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 4][319:304][15:0 ] udp.length[15:0]                     NO CHECK    ", UVM_DEBUG    );    //
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 5][335:320][63:48] udp.checksum[15: 0]                  NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 5][351:336][47:32] udp.reserved[31:16]                  NO CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 5][367:352][31:16] udp.reserved[15: 0]                  NO CHECK    ", UVM_DEBUG    );    //
               `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 5][371:368][15:12] udp.stripe_count[3:0]                NO_CHECK    ", UVM_DEBUG    );    //
               `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 5][372:372][11:11] udp.packet_raw                       NO_CHECK    ", UVM_DEBUG    );    //
            `uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE 5][383:373][10: 0] udp.packet_count[10:0]               NO_CHECK    ", UVM_DEBUG    );    //
            //------------------------------------------------------------------------------------------------------------------------------------------------------------------------------//
            sum[16:0] = update_sum ( {    this.ip4_total_length[15:0]             }, sum[16:0], "[CYCLE 2][143:128][63:48] ip4.total_length[15:0]               CHECK       "                );    // Done out of order to match the RTL flow
        end
        else if ( this.tcp_checksum_type == NONE ) begin : NO_CHECKSUM_CASE
            sum = 17'd0;
        end : NO_CHECKSUM_CASE
        else begin : RANDOM_CHECKSUM
            sum = $random ( );
        end : RANDOM_CHECKSUM

        this.ip4_tcp_checksum = 16'( ~sum[15:0] );
    end       
    endfunction : generate_tcp_checksum


    function bit [16:0] update_sum;                            // Simplified computation for easier debug
    input    bit [15:0]    valueToBeSummed;                    //
    input    bit [16:0]    sum;                                //
    input    string        fieldName;                            //
    // Local Variables                                        //---------------------------------------------------
            bit    [16:0]    summedValueWithOverflow    = 17'd0;    //
            bit    [16:0]    overflowCorrectedSum    = 17'd0;    //
       string             s                        = "";        //
      
    begin
        summedValueWithOverflow[16:0]    = 17'( { 1'd0, sum                    [15: 0] } + { 1'd0, valueToBeSummed        [15:0] } );//
         overflowCorrectedSum[16:0]        = 17'( {16'd0, summedValueWithOverflow[16:16] } + { 1'd0, summedValueWithOverflow[15:0] } );//
        sum[16:0]                        = 17'( { 1'b0, overflowCorrectedSum   [15: 0] } );                                            //
        s = "";       
        s = { s, $psprintf ( "generate_checksum %s",            fieldName                        ) };
        s = { s, $psprintf ( "[valueToBeSummed 0x%04x]",        valueToBeSummed[15:0]            ) };
        s = { s, $psprintf ( "[summedValueWithOverflow 0x%05x]",summedValueWithOverflow[16:0]    ) };
        s = { s, $psprintf ( "[overflowCorrectedSum 0x%05x]",    overflowCorrectedSum[16:0]        ) };
        s = { s, $psprintf ( "[checksum 0x%04x]",                ~sum[15:0]                        ) };
        `uvm_info ( "CHECKSUM", s, UVM_FULL );
       
        return sum[16:0];
    end
    endfunction : update_sum

    //----------------------------------------------------------------------------------------------
    // Crappy random functions (our license doesn't support randomize ( ))
    //----------------------------------------------------------------------------------------------
    function void do_randomize;
    // Local Variable(s)        //--------------------------------
    bit    optVerbose = FALSE;        // Debug Verbosity
    begin
        super.do_randomize();

        do_pre_randomize ( );

        assert ( $cast ( this.ip4_type_of_service.cost,        $random ( ) & 3'h1 ) );
        assert ( $cast ( this.ip4_type_of_service.delay,       $random ( ) & 3'h1 ) );
        assert ( $cast ( this.ip4_type_of_service.reliability, $random ( ) & 3'h1 ) );
        assert ( $cast ( this.ip4_type_of_service.throughput,  $random ( ) & 3'h1 ) );
        assert ( $cast ( this.ip4_type_of_service.precedence,  $random ( ) & 3'h7 ) );

        this.ip4_source_ip_address =
            ( ( $random ( ) & 16'hFF ) <<  0 ) |
            ( ( $random ( ) & 16'hFF ) <<  8 ) |
            ( ( $random ( ) & 16'hFF ) << 16 ) |
            ( ( $random ( ) & 16'hFF ) << 24 );
         this.ip4_destination_ip_address =
            ( ( $random ( ) & 16'hFF ) <<  0 ) |
            ( ( $random ( ) & 16'hFF ) <<  8 ) |
            ( ( $random ( ) & 16'hFF ) << 16 ) |
            ( ( $random ( ) & 16'hFF ) << 24 );

        do_post_randomize ( );
    end
    endfunction : do_randomize

    function void do_pre_randomize;                                    //
    // Local Variable(s)                                            //-------------------------------------------------
    bit    optVerbose = FALSE;                                            // Debug Verbosity
    begin                                                            //-------------------------------------------------
        super.do_pre_randomize ( );                                    //
        this.ip4_version                    = IP_VERSION_4;            //
        this.ip4_type_of_service.reserved    =  1'd 0;                //
        this.ip4_type_of_service.cost        = COST_MINIMISE;        //
        this.ip4_type_of_service.delay        = DELAY_MINIMISE;        //
        this.ip4_type_of_service.reliability= RELIABILITY_MAXIMISE;    //
        this.ip4_type_of_service.throughput    = THROUGHPUT_MAXIMISE;    //
        this.ip4_type_of_service.precedence    = PRECEDENCE_ROUTINE;    //
        this.ip4_identification                =  8'd 0;                //
        this.ip4_flags.reserved                =  1'b 0;                //
        this.ip4_flags.dont_fragment        =  1'b 1;                //
        this.ip4_flags.more_fragments        =  1'b 0;                //
        this.ip4_fragment_offset            = 13'd 0;                //
        this.ip4_time_to_live                =  8'd30;                // 30 Seconds.... because it sounds good
        // Meta Fields
        this.upd_checksum_type                = NONE;                    // We should be using the good UDP Checksum calculation
        this.tcp_checksum_type                = GOOD;                    // We should be using the good TCP Checksum calculation
    end
    endfunction : do_pre_randomize

    function void do_post_randomize;                                //
    // Local Variable(s)                                            //-------------------------------------------------
    bit    optVerbose = FALSE;                                            // Debug Verbosity
    begin                                                            //-------------------------------------------------
        super.do_post_randomize ( );
        // These items that can't be randomized
        this.ip4_internet_header_length      = IP4_HEADER_SIZE / DWORD_SIZE_B;
        this.ip4_total_length                = IP4_HEADER_SIZE + UDP_HEADER_SIZE + udp_data.size ( ) ;
        this.ip4_version                     = IP_VERSION_4;
        this.ip4_protocol                    =  8'd17;

        // generate_ip4_upd_checksum ( );
        generate_tcp_checksum ( );
    end
    endfunction  : do_post_randomize

endclass : ip4_tcp_packet

