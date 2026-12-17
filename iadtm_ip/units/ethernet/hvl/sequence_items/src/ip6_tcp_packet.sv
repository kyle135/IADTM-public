// Author: Kyle D. Gilsdorf
class ip6_tcp_packet extends udp_packet;
	typedef ip6_tcp_packet this_type_t;
	//------------------------------------------------------//---------------------------------------------------------
	// Class Attribute(s)									// Location & Description
	//------------------------------------------------------//---------------------------------------------------------
	rand	bit [127:0]			ip6_destination_ip_address; // [288:192] This field provides the address of intended recipient of the packet.	
	rand	bit [127:0]			ip6_source_ip_address;      // [191: 64] This field indicates the address of originator of the packet.
	rand	bit [  7:0]			ip6_hop_limit;              // [ 63: 56] This field is used to stop packet to loop in the network infinitely.
	rand	ip6_next_header_t	ip6_next_header;            // [ 55: 48] This field is used to indicate either the type of Extension Header, or if the Extension Header is not presen
	rand	bit [ 15:0]			ip6_payload_length;         // [ 47: 32] This field is used to tell the routers how much information a particular packet contains in its payload
	rand	bit [ 19:0]			ip6_flow_label;             // [ 31: 12] This label is used to maintain the sequential flow of the packets
	rand	ip6_traffic_class_t	ip6_traffic_class;          // [ 11:  4] The Traffic Class field indicates class or priority of ip6 packet.
	rand	ipx_version_t		ip6_version;                // [  3:  0] IP Version
	// Meta Class Attributes								//
	checksum_type_t				udp_checksum_type;			//

	int							bitStartLocation = 112;

`uvm_object_utils (ip6_tcp_packet)

	//------------------------------------------------------------------------------------------------------------------
	//  Group: Constraints
	//------------------------------------------------------------------------------------------------------------------

	//------------------------------------------------------------------------------------------------------------------
	// Constructor
	//------------------------------------------------------------------------------------------------------------------
	function new(string name = "ip6_tcp_packet");
	begin
		super.new ( name );
	end
	endfunction: new
	//-------------------------------------------------------------------------------------------------------------
	// Factory Overrides
	//-------------------------------------------------------------------------------------------------------------
	function string convert2string ( );
		string s;
		int currentBeg = bitStartLocation;
		int currentEnd = bitStartLocation;
	begin
		s = super.convert2string();
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.destination_ip_address[127:0]   0x%016x (%5d.%5d.%5d.%5d.%5d.%5d.%5d.%5d)",
			431, 304,									//
			this.ip6_destination_ip_address,			//
			this.ip6_destination_ip_address[127:112],	// WORD 7
			this.ip6_destination_ip_address[111: 96],	// WORD 6
			this.ip6_destination_ip_address[ 95: 80],	// WORD 5
			this.ip6_destination_ip_address[ 79: 64],	// WORD 4
			this.ip6_destination_ip_address[ 63: 48],	// WORD 3
			this.ip6_destination_ip_address[ 47: 32],	// WORD 2
			this.ip6_destination_ip_address[ 31: 16],	// WORD 1
			this.ip6_destination_ip_address[ 15:  0]	// WORD 0
		)};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.source_ip_address[127:0]        0x%016x (%5d.%5d.%5d.%5d.%5d.%5d.%5d.%5d)",
			303, 176,
			this.ip6_source_ip_address,
			this.ip6_source_ip_address[127:112],	// WORD 7
			this.ip6_source_ip_address[111: 96],	// WORD 6
			this.ip6_source_ip_address[ 95: 80],	// WORD 5
			this.ip6_source_ip_address[ 79: 64],	// WORD 4
			this.ip6_source_ip_address[ 63: 48],	// WORD 3
			this.ip6_source_ip_address[ 47: 32],	// WORD 2
			this.ip6_source_ip_address[ 31: 16],	// WORD 1
			this.ip6_source_ip_address[ 15:  0]		// WORD 0
			)};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.hop_limit[7:0]                  0x%02x",		175, 168, this.ip6_hop_limit[7:0]								)	};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.next_header[7:0]                0x%02x",		167, 160, this.ip6_next_header[7:0]								)	};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.payload_length[15:0]            0x%04x",		159, 144, this.ip6_payload_length[15:0]							)	};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.flow_label[19:0]                0x%05x",		143, 124, this.ip6_flow_label[19:0]								)	};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.traffic_class[7:0]              0x%02x",		123, 116, this.ip6_traffic_class[7:0]							)	};
		s = { s, $psprintf ( "\n[%7d:%7d] ip6.version[3:0]                    0x%01x (%s)",	115, 112, this.ip6_version[3:0], 		this.ip6_version.name( ))	};

		return s;
	end
	endfunction : convert2string

	virtual function void unpack (							//
		ref byteStream_t byteStream							//
	);														//
	bit optVerbose = TRUE;									// Enable debug verbosity
	begin																				//---------------------------------
		{ this.ip6_version					[  3:  0], 									//
		  this.ip6_traffic_class			[  7:  4]	}	= byteStream.pop_front();	//
		{ this.ip6_traffic_class			[  3:  0], 									//
		  this.ip6_flow_label				[ 19: 16]	}	= byteStream.pop_front();	//
		{ this.ip6_flow_label				[ 15:  8]	}	= byteStream.pop_front();	//
		{ this.ip6_flow_label				[  7:  0]	}	= byteStream.pop_front();	//
		{ this.ip6_payload_length			[ 15:  8]	}	= byteStream.pop_front();	//
		{ this.ip6_payload_length			[  7:  0]	}	= byteStream.pop_front();	//
		{ this.ip6_next_header				[  7:  0]	}	= byteStream.pop_front();	//
		{ this.ip6_hop_limit				[  7:  0]	}	= byteStream.pop_front();	//
		{ this.ip6_source_ip_address		[127:120]	}	= byteStream.pop_front();	// Byte 15
		{ this.ip6_source_ip_address		[119:112]	}	= byteStream.pop_front();	// Byte 14
		{ this.ip6_source_ip_address		[111:104]	}	= byteStream.pop_front();	// Byte 13
		{ this.ip6_source_ip_address		[103: 96]	}	= byteStream.pop_front();	// Byte 12
		{ this.ip6_source_ip_address		[ 95: 88]	}	= byteStream.pop_front();	// Byte 11
		{ this.ip6_source_ip_address		[ 87: 80]	}	= byteStream.pop_front();	// Byte 10
		{ this.ip6_source_ip_address		[ 79: 72]	}	= byteStream.pop_front();	// Byte  9
		{ this.ip6_source_ip_address		[ 71: 64]	}	= byteStream.pop_front();	// Byte  8
		{ this.ip6_source_ip_address		[ 63: 56]	}	= byteStream.pop_front();	// Byte  7
		{ this.ip6_source_ip_address		[ 55: 48]	}	= byteStream.pop_front();	// Byte  6
		{ this.ip6_source_ip_address		[ 47: 40]	}	= byteStream.pop_front();	// Byte  5
		{ this.ip6_source_ip_address		[ 39: 32]	}	= byteStream.pop_front();	// Byte  4
		{ this.ip6_source_ip_address		[ 31: 24]	}	= byteStream.pop_front();	// Byte  3
		{ this.ip6_source_ip_address		[ 23: 16]	}	= byteStream.pop_front();	// Byte  2
		{ this.ip6_source_ip_address		[ 15:  8]	}	= byteStream.pop_front();	// Byte  1
		{ this.ip6_source_ip_address		[  7:  0]	}	= byteStream.pop_front();	// Byte  0
		{ this.ip6_destination_ip_address	[127:120]	}	= byteStream.pop_front();	// Byte 15
		{ this.ip6_destination_ip_address	[119:112]	}	= byteStream.pop_front();	// Byte 14
		{ this.ip6_destination_ip_address	[111:104]	}	= byteStream.pop_front();	// Byte 13
		{ this.ip6_destination_ip_address	[103: 96]	}	= byteStream.pop_front();	// Byte 12
		{ this.ip6_destination_ip_address	[ 95: 88]	}	= byteStream.pop_front();	// Byte 11
		{ this.ip6_destination_ip_address	[ 87: 80]	}	= byteStream.pop_front();	// Byte 10
		{ this.ip6_destination_ip_address	[ 79: 72]	}	= byteStream.pop_front();	// Byte  9
		{ this.ip6_destination_ip_address	[ 71: 64]	}	= byteStream.pop_front();	// Byte  8
		{ this.ip6_destination_ip_address	[ 63: 56]	}	= byteStream.pop_front();	// Byte  7
		{ this.ip6_destination_ip_address	[ 55: 48]	}	= byteStream.pop_front();	// Byte  6
		{ this.ip6_destination_ip_address	[ 47: 40]	}	= byteStream.pop_front();   // Byte  5
		{ this.ip6_destination_ip_address	[ 39: 32]	}	= byteStream.pop_front();	// Byte  4
		{ this.ip6_destination_ip_address	[ 31: 24]	}	= byteStream.pop_front();	// Byte  3
		{ this.ip6_destination_ip_address	[ 23: 16]	}	= byteStream.pop_front();	// Byte  2
		{ this.ip6_destination_ip_address	[ 15:  8]	}	= byteStream.pop_front();	// Byte  1
		{ this.ip6_destination_ip_address	[  7:  0]	}	= byteStream.pop_front();	// Byte  0
		
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_version[3:0]                   0x%01x",	115, 112,	this.ip6_version[3:0]					), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_traffic_class[7:0]             0x%02x",	123, 116,	this.ip6_traffic_class[7:0]				), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_flow_label[19:0]               0x%05x",	143, 124,	this.ip6_flow_label[19:0]				), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_payload_length[15:0]           0x%04x",	159, 144,	this.ip6_payload_length[15:0]			), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_next_header[7:0]               0x%02x",	167, 160,	this.ip6_next_header[7:0]				), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_hop_limit[7:0]                 0x%02x",	175, 168,	this.ip6_hop_limit[7:0]					), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_source_ip_address[127:0]       0x%032x",	303, 176,	this.ip6_source_ip_address[127:0]		), UVM_FULL )
		`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] ip6_destination_ip_address[127:0]  0x%32x",	431, 304,	this.ip6_destination_ip_address[127:0]	), UVM_FULL )

		super.unpack ( byteStream );													//
	end																					//---------------------------------
	endfunction : unpack																//

	virtual function void pack(
		ref byteStream_t byteStream
	);
	// Local Variable(s)
	bit optVerbose = TRUE; // Enable debug verbosity
	begin
		super.pack ( byteStream );

		`uvm_info ( "PACK",	$psprintf ( "[%7d:%7d] ip6_destination_ip_address[127:0]  0x%32x",	431, 304,	this.ip6_destination_ip_address[127:0]	), UVM_FULL )
		`uvm_info ( "PACK",	$psprintf ( "[%7d:%7d] ip6_source_ip_address[127:0]       0x%032x",	303, 176,	this.ip6_source_ip_address[127:0]		), UVM_FULL )
		`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] ip6_hop_limit[7:0]                 0x%02x",	175, 168,	this.ip6_hop_limit[7:0]					), UVM_FULL )
		`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] ip6_next_header[7:0]               0x%02x",	167, 160,	this.ip6_next_header[7:0]				), UVM_FULL )
		`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] ip6_payload_length[15:0]           0x%04x",	159, 144,	this.ip6_payload_length[15:0]			), UVM_FULL )
		`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] ip6_flow_label[19:0]               0x%05x",	143, 124,	this.ip6_flow_label[19:0]				), UVM_FULL )
		`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] ip6_traffic_class[7:0]             0x%02x",	123, 116,	this.ip6_traffic_class[7:0]				), UVM_FULL )
		`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] ip6_version[3:0]                   0x%01x",	115, 112,	this.ip6_version[3:0]					), UVM_FULL )
		
		byteStream.push_front(8'({this.ip6_destination_ip_address	[  7:  0] } ) );	// Byte  0
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 15:  8] } ) );	// Byte  1
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 23: 16] } ) );	// Byte  2
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 31: 24] } ) );	// Byte  3
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 39: 32] } ) );	// Byte  4
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 47: 40] } ) );	// Byte  5
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 55: 48] } ) );	// Byte  6
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 63: 56] } ) );	// Byte  7
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 71: 64] } ) );	// Byte  8
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 79: 72] } ) );	// Byte  9
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 87: 80] } ) );	// Byte 10
		byteStream.push_front(8'({this.ip6_destination_ip_address	[ 95: 88] } ) );	// Byte 11
		byteStream.push_front(8'({this.ip6_destination_ip_address	[103: 96] } ) );	// Byte 12
		byteStream.push_front(8'({this.ip6_destination_ip_address	[111:104] } ) );	// Byte 13
		byteStream.push_front(8'({this.ip6_destination_ip_address	[119:112] } ) );	// Byte 14
		byteStream.push_front(8'({this.ip6_destination_ip_address	[127:120] } ) );	// Byte 15
		byteStream.push_front(8'({this.ip6_source_ip_address		[  7:  0] } ) );	// Byte  0
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 15:  8] } ) );	// Byte  1
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 23: 16] } ) );	// Byte  2
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 31: 24] } ) );	// Byte  3
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 39: 32] } ) );	// Byte  4
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 47: 40] } ) );	// Byte  5
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 55: 48] } ) );	// Byte  6
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 63: 56] } ) );	// Byte  7
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 71: 64] } ) );	// Byte  8
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 79: 72] } ) );	// Byte  9
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 87: 80] } ) );	// Byte 10
		byteStream.push_front(8'({this.ip6_source_ip_address		[ 95: 88] } ) );	// Byte 11
		byteStream.push_front(8'({this.ip6_source_ip_address		[103: 96] } ) );	// Byte 12
		byteStream.push_front(8'({this.ip6_source_ip_address		[111:104] } ) );	// Byte 13
		byteStream.push_front(8'({this.ip6_source_ip_address		[119:112] } ) );	// Byte 14
		byteStream.push_front(8'({this.ip6_source_ip_address		[127:120] } ) );	// Byte 15
		byteStream.push_front(8'({this.ip6_hop_limit				[  7:  0] } ) );	//
		byteStream.push_front(8'({this.ip6_next_header				[  7:  0] } ) );	//
		byteStream.push_front(8'({this.ip6_payload_length			[  7:  0] } ) );	//
		byteStream.push_front(8'({this.ip6_payload_length			[ 15:  8] } ) );	//
		byteStream.push_front(8'({this.ip6_flow_label				[  7:  0] } ) );	//
		byteStream.push_front(8'({this.ip6_flow_label				[ 15:  8] } ) );	//
		byteStream.push_front(8'({this.ip6_traffic_class			[  3:  0], 			//
								  this.ip6_flow_label				[ 19: 16] } ) );	//
		byteStream.push_front(8'({this.ip6_version					[  3:  0], 			//
								  this.ip6_traffic_class			[  7:  4] } ) );	//
	end
	endfunction : pack

	function bit do_compare(
		uvm_object		rhs,											//
		uvm_comparer	comparer										//
		);																//
		ip6_tcp_packet	packet;											// Cast target for proper class attribute access
		bit				optVerbose	= FALSE;							// Debug Verbosity
		begin
			/////////////////////////////////////////// $cast /////////////////////////////////////////////////////////
			if ( $cast(packet, rhs) == FALSE) begin						//
				`uvm_fatal	( "COMPARE", "$cast failed..." );			//
				return FAILURE;											//
			end															//
			`uvm_info ( "COMPARE", "$cast passed...", UVM_FULL );
			//////////////////////////////////////// do_compare ///////////////////////////////////////////////////////
			if (super.do_compare(packet, comparer) == FAILURE ) 
				return FAILURE;
			`uvm_info ( "COMPARE", "super.do_compare ( ) passed.", UVM_FULL );
			//----------------------- ip6_destination_ip_address[127:0] //---------------------------------------------
			if ( !comparer.compare_field (								//
				.name	( "ip6_destination_ip_address[127:0]"		),	// Name used for printing a miscompare.
				.lhs	( this.ip6_destination_ip_address[127:0]	),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_destination_ip_address[127:0]	),	// The right-hand-side object used for comparison.
				.size	( 128										))	// The number of bits to compare.
			) return FAILURE;											// Let's talk about failure.
			`uvm_info ( "COMPARE", "ip6_destination_ip_address[127:0] comparison passed.", UVM_FULL );
			//----------------------------- ip6_source_ip_address[127:0] //---------------------------------------------
			if ( !comparer.compare_field (								//
				.name	( "ip6_source_ip_address[127:0]"			),	// Name used for printing a miscompare.
				.lhs	( this.ip6_source_ip_address[127:0]			),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_source_ip_address[127:0]		),	// The right-hand-side object used for comparison.
				.size	( 128										))	// The number of bits to compare.
			) return FAILURE;											// Let's talk about failure.
			`uvm_info ( "COMPARE", "ip6_source_ip_address[127:0] comparison passed.", UVM_FULL);
			///////////////////////////////////////////// ip6_hop_limit //---------------------------------------------
			if ( !comparer.compare_field (								//
				.name	( "ip6_hop_limit[7:0]"						),	// Name used for printing a miscompare.
				.lhs	( this.ip6_hop_limit[7:0]					),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_hop_limit[7:0]					),	// The right-hand-side object used for comparison.
				.size	( 8											))	// The number of bits to compare.
			) return FAILURE;											// Let's talk about failure.
			`uvm_info ( "COMPARE", "ip6_hop_limit[7:0] comparison passed.", UVM_FULL );
			//------------------------------------ ip6_next_header[7:0] //---------------------------------------------
			if (!comparer.compare_field(								//
				.name	( "ip6_next_header[7:0]"					),	// Name used for printing a miscompare.
				.lhs	( this.ip6_next_header[7:0]					),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_next_header[7:0]				),	// The right-hand-side object used for comparison.
				.size	( 8											))	// The number of bits to compare.
			) return FAILURE;											// Let's talk about failure.
			`uvm_info	( "COMPARE", "ip6_next_header[7:0] comparison passed.", UVM_FULL );
			//-------------------------------- ip6_payload_length[15:0] //---------------------------------------------
			if ( !comparer.compare_field (								//
				.name	( "ip6_payload_length[15:0]"				),	// Name used for printing a miscompare.
				.lhs	( this.ip6_payload_length[15:0]				),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_payload_length[15:0]			),	// The right-hand-side object used for comparison.
				.size	( 16										))	// The number of bits to compare.
			) return FAILURE;											// Let's talk about failure.
			`uvm_info	( "COMPARE", "ip6_payload_length[15:0] comparison passed.", UVM_FULL );
			//------------------------------------ ip6_flow_label[19:0] //---------------------------------------------
			if (!comparer.compare_field	(								//
				.name	( "ip6_flow_label[19:0]"					),	// Name used for printing a miscompare.
				.lhs	( this.ip6_flow_label[19:0]					),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_flow_label[19:0]				),	// The right-hand-side object used for comparison.
				.size	( 20										))	// The number of bits to compare.
			) return FAILURE;											// Let's talk about failure.
			`uvm_info ( "COMPARE", "ip6_flow_label[19:0] comparison passed...", UVM_FULL );
			///////////////////////////////////////// ip6_traffic_class ////////////////////////////////////////////////
			if (!comparer.compare_field(								//
				.name	( "ip6_traffic_class[7:0]"					),	// Name used for printing a miscompare.
				.lhs	( this.ip6_traffic_class[7:0]				),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_traffic_class[7:0]				),	// The right-hand-side object used for comparison.
				.size	( 8											))	// The number of bits to compare.
			) begin														// Let's talk about failure.
				`uvm_error	(											// definitely an error, but processing may proceed
					"COMPARE", 
					"ip6_traffic_class[7:0] comparison failed..." )
				return FAILURE;
			end else if ( optVerbose ) `uvm_info ( "COMPARE", "ip6_traffic_class[7:0] comparison passed...", UVM_FULL );
			///////////////////////////////////////////////////////////////////////////////////////////////////////////////
			if (!comparer.compare_field(
				.name	( "ip6_version[3:0]"						),	// Name used for printing a miscompare.
				.lhs	( this.ip6_version[3:0]						),	// The left-hand-side object used for comparison.
				.rhs	( packet.ip6_version[3:0]					),	// The right-hand-side object used for comparison.
				.size	( 4											))	// The number of bits to compare.
			   ) begin													// Let's talk about failure.
				`uvm_error	( "COMPARE", "ip6_version[3:0] comparison failed..." )
				return FAILURE;
			end else if ( optVerbose ) `uvm_info	( "COMPARE", "ip6_version[3:0] comparison passed...", UVM_FULL );

			return SUCCESS;
		end
	endfunction : do_compare

	function automatic void do_copy(uvm_object rhs);
		ip6_tcp_packet	packet;
		bit				optVerbose	= FALSE;
		begin
			$cast(packet, rhs); // Dynamic casting of object
			super.do_copy(packet);

			this.ip6_destination_ip_address	= packet.ip6_destination_ip_address;
			this.ip6_source_ip_address		= packet.ip6_source_ip_address;
			this.ip6_hop_limit				= packet.ip6_hop_limit;
			this.ip6_next_header			= packet.ip6_next_header;
			this.ip6_payload_length			= packet.ip6_payload_length;
			this.ip6_flow_label				= packet.ip6_flow_label;
			this.ip6_traffic_class			= packet.ip6_traffic_class;
			this.ip6_version				= packet.ip6_version;
		end
	endfunction : do_copy

	//-------------------------------------------------------------------------------------------------------------
	// Checksum Functions
	//-------------------------------------------------------------------------------------------------------------
	function void generate_udp_checksum;
	bit[16:0]	sum			= 17'd0;
	string		s			= "";
	begin
		if ( 1 ) begin							// We are going to generate a good checksum
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     0][     15:      0][63:48] ETH.DST_MAC_ADR[47:32]  NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     0][     31:     16][47:32] ETH.DST_MAC_ADR[31:16]  NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     0][     47:     32][32:16] ETH.DST_MAC_ADR[15: 0]  NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     0][     63:     48][15: 0] ETH.SRC_MAC_ADR[47:32]  NO CHECK    ", UVM_HIGH	);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     1][     79:     64][63:48] ETH.SRC_MAC_ADR[31:16]  NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     1][     95:     80][47:32] ETH.SRC_MAC_ADR[15: 0]  NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     1][    111:     96][31:16] ETH.TYP[15:0]           NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     1][    115:    112][15:12] IP6.VER[3:0]            NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     1][    123:    116][11: 4] IP6.TFC_CLS[7:0]        NO CHECK    ", UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     1][    127:    124][ 3: 0] IP6.FLW_LBL[19:16]      NO CHECK    ", UVM_HIGH	);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     2][    143:    128][63:48] IP6.FLW_LBL[15:0]       NO CHECK    ", UVM_HIGH	);	
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     2][    159:    144][47:32] IP6.PLD_LEN[15:0]       CHECK LATER ", UVM_HIGH	);
			sum[16:0] = update_sum ( {	8'd0, this.ip6_next_header[7: 0]		},	sum[16:0],"[CYCLE     2][    167:    160][31:24] IP6_NXT_HDR[7:0]        CHECK       "				);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     2][    175:    168][23:16] IP6_HOP_LIMIT[7:0]      NO CHECK    ", UVM_HIGH	);
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[127:112]		},	sum[16:0],"[CYCLE     2][    191:    176][15: 0] IP6.SRC_IP_ADR[127:112] CHECK       "				);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[111: 96]		},	sum[16:0],"[CYCLE     3][    207:    192][63:48] IP6.SRC_IP_ADR[111: 96] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[ 95: 80]		},	sum[16:0],"[CYCLE     3][    223:    208][47:32] IP6.SRC_IP_ADR[ 95: 80] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[ 79: 64]		},	sum[16:0],"[CYCLE     3][    239:    224][31:16] IP6.SRC_IP_ADR[ 79: 64] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[ 63: 48]		},	sum[16:0],"[CYCLE     3][    255:    240][15: 0] IP6.SRC_IP_ADR[ 63: 48] CHECK       "			);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[ 47: 32]		},	sum[16:0],"[CYCLE     4][    271:    256][63:48] IP6.SRC_IP_ADR[ 47: 32] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[ 31: 16]		},	sum[16:0],"[CYCLE     4][    287:    272][47:32] IP6.SRC_IP_ADR[ 31: 16] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_source_ip_address[ 15:  0]		},	sum[16:0],"[CYCLE     4][    303:    288][31:16] IP6.SRC_IP_ADR[ 15:  0] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[127:112]},	sum[16:0],"[CYCLE     4][    319:    304][15: 0] IP6.DST_IP_ADR[127:112] CHECK       "			);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[111: 96]},	sum[16:0],"[CYCLE     5][    335:    320][63:48] IP6.DST_IP_ADR[111: 96] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[ 95: 80]},	sum[16:0],"[CYCLE     5][    351:    336][47:32] IP6.DST_IP_ADR[ 95: 80] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[ 79: 64]},	sum[16:0],"[CYCLE     5][    367:    352][31:16] IP6.DST_IP_ADR[ 79: 64] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[ 63: 48]},	sum[16:0],"[CYCLE     5][    383:    368][15: 0] IP6.DST_IP_ADR[ 63: 48] CHECK       "			);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[ 47: 32]},	sum[16:0],"[CYCLE     6][    399:    384][63:48] IP6.DST_IP_ADR[ 47: 32] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[ 31: 16]},	sum[16:0],"[CYCLE     6][    415:    400][47:32] IP6.DST_IP_ADR[ 31: 16] CHECK       "			);
			sum[16:0] = update_sum ( {	this.ip6_destination_ip_address[ 15:  0]},	sum[16:0],"[CYCLE     6][    431:    416][31:16] IP6.DST_IP_ADR[ 15:  0] CHECK       "			);
			sum[16:0] = update_sum ( {	this.udp_source_port[15:0]				},	sum[16:0],"[CYCLE     6][    447:    432][15: 0] UDP.SRC_PRT[15:0]       CHECK       "			);
			//----------------------------------------------------------------------------------------------------------------------------------------------------------------
			sum[16:0] = update_sum ( {	this.udp_destination_port[15:0]			},	sum[16:0],"[CYCLE     7][    463:    448][63:48] UDP.DST_PRT[15:0]       CHECK       "			);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     7][    479:    464][47:32] UDP.LEN[15:0]           CHECK LATER ", UVM_HIGH);
			`uvm_info ( "CHECKSUM",                                         "generate_checksum [CYCLE     7][    495:    480][31:16] UDP.CHK_SUM[15:0]       NO CHECK    ", UVM_HIGH);
			`uvm_info ( "CHECKSUM",                             $psprintf ( "generate_checksum [CYCLE     7][    499:    496][15:12] UDP.STP_CNT[3:0]        0x%01x      CHECK BELOW ", this.udp_stripe_count[3:0]	), UVM_HIGH	);
			`uvm_info ( "CHECKSUM",                             $psprintf ( "generate_checksum [CYCLE     7][    500:    500][11:11] UDP.PKT_RAW             0x%01x      CHECK BELOW ", this.udp_packet_raw			), UVM_HIGH	);
			sum[16:0] = update_sum ( {	this.udp_stripe_count[3:0],											
										this.udp_packet_raw,												
										this.udp_packet_count[10:0]				},	sum[16:0],"[CYCLE     7][    511:    501][10: 0] UDP.PKT_CNT[10:0]       CHECK HERE  "			);
			//------------------------------------------------------------------------------------------------------------------------------------------------------------------------
			for (int i = 0; i < this.udp_data.size ( ); i = i + WORD_SIZE_B) begin
					s = $psprintf (                                                           "[CYCLE %5d][%7d:%7d] UDP.DAT[%7d:%7d]       CHECK      ",
					( ( i / QWORD_SIZE_B ) + 8 ),
					512 + ( ( i + 1 ) * WORD_SIZE_B * 8 ) - 1,
					512 + ( ( i + 0 ) * WORD_SIZE_B * 8 ) - 0,
						  ( ( i + 1 ) * WORD_SIZE_B * 8 ) - 1,
					  	  ( ( i + 0 ) * WORD_SIZE_B * 8 ) - 0);						

				if	(this.udp_data.size ( ) - i == 1 )	sum[16:0] = update_sum ( { this.udp_data[i], 8'd0				} , sum[16:0], s);
				else									sum[16:0] = update_sum ( { this.udp_data[i], this.udp_data[i+1]	},	sum[16:0], s);
			end
			//------------------------------------------------------------------------------------------------------------------------------------------------------------------------			
			// Delay sum operation to match RTL design
			this.udp_length[15:0] = this.udp_data.size ( ) + UDP_HEADER_SIZE + 2;
			this.ip6_payload_length[15:0] = this.udp_data.size ( ) + UDP_HEADER_SIZE + 2;
			sum[16:0] = update_sum ( {	this.udp_length[15:0]					},	sum[16:0],"             [   479:   464] UDP.LEN[15:0]                       CHECK      "		);
			sum[16:0] = update_sum ( {	this.ip6_payload_length[15:0]			},	sum[16:0],"             [   159:   144] IP6_PLD_LEN[15:0]                   CHECK      "		);
		end else if (this.udp_checksum_type == NONE) begin: NO_UDP_CHECKSUM
			sum = 17'h1FFFF;
		end else begin
			sum = 17'($random() & 17'h1FFFF);
		end
		this.udp_checksum = ~sum[15:0];
	end
	endfunction : generate_udp_checksum
	function bit [16:0] update_sum;							// Simplified computation for easier debug
		input	bit [15:0]	valueToBeSummed;					//
		input	bit [16:0]	sum;								//
		input	string		fieldName;							//
		// Local Variables										//---------------------------------------------------
				bit	[16:0]	summedValueWithOverflow	= 17'd0;	//
				bit	[16:0]	overflowCorrectedSum	= 17'd0;	//
		   string 			s						= "";		//
		  
		begin
			summedValueWithOverflow[16:0]	= 17'( { 1'd0, sum                    [15: 0] } + { 1'd0, valueToBeSummed        [15:0] } );//
			 overflowCorrectedSum[16:0]		= 17'( {16'd0, summedValueWithOverflow[16:16] } + { 1'd0, summedValueWithOverflow[15:0] } );//
			sum[16:0]						= 17'( { 1'b0, overflowCorrectedSum   [15: 0] } );											//
			s = "";	   
			s = { s, $psprintf ( "generate_checksum %s",			fieldName						) };
			s = { s, $psprintf ( "[valueToBeSummed 0x%04x]",		valueToBeSummed[15:0]			) };
			s = { s, $psprintf ( "[summedValueWithOverflow 0x%05x]",summedValueWithOverflow[16:0]	) };
			s = { s, $psprintf ( "[overflowCorrectedSum 0x%05x]",	overflowCorrectedSum[16:0]		) };
			s = { s, $psprintf ( "[checksum 0x%04x]",				~sum[15:0]						) };
			`uvm_info ( "CHECKSUM", s, UVM_HIGH );
		   
			return sum[16:0];
		end
		endfunction : update_sum
	

	//----------------------------------------------------------------------------------------------
	// Crappy random functions (our license doesn't support randomize ( ))
	//----------------------------------------------------------------------------------------------
	function void do_randomize;
	bit	optVerbose = FALSE; // Debug Verbosity
	begin
		super.do_randomize();

		do_pre_randomize();

		this.ip6_source_ip_address =
			(($random() & 16'hFFFF) <<   0) |
			(($random() & 16'hFFFF) <<  16) |
			(($random() & 16'hFFFF) <<  32) |
			(($random() & 16'hFFFF) <<  48) |
			(($random() & 16'hFFFF) <<  64) |
			(($random() & 16'hFFFF) <<  80) |
			(($random() & 16'hFFFF) <<  96) |
			(($random() & 16'hFFFF) << 112);
		this.ip6_destination_ip_address =
			(($random() & 16'hFFFF) <<  0) |
			(($random() & 16'hFFFF) <<  16) |
			(($random() & 16'hFFFF) <<  32) |
			(($random() & 16'hFFFF) <<  48) |
			(($random() & 16'hFFFF) <<  64) |
			(($random() & 16'hFFFF) <<  80) |
			(($random() & 16'hFFFF) <<  96) |
			(($random() & 16'hFFFF) << 112);

		do_post_randomize ( );

		if (optVerbose) begin
			`DISPLAY_VARIABLE ( "ip6_version",					"%01x", this.ip6_version )
			`DISPLAY_VARIABLE ( "ip6_traffic_class",			"%01x", this.ip6_traffic_class )
			`DISPLAY_VARIABLE ( "ip6_flow_label",				"%04x", this.ip6_flow_label )
			`DISPLAY_VARIABLE ( "ip6_payload_length",			"%02x", this.ip6_payload_length )
			`DISPLAY_VARIABLE ( "ip6_next_header",				"%04x", this.ip6_next_header )
			`DISPLAY_VARIABLE ( "ip6_hop_limit",				"%02x", this.ip6_hop_limit )
			`DISPLAY_VARIABLE ( "ip6_source_ip_address",		"%012x",this.ip6_source_ip_address )
			`DISPLAY_VARIABLE ( "ip6_destination_ip_address",	"%12x",	this.ip6_destination_ip_address )
		end
	end
	endfunction : do_randomize

	function void do_pre_randomize;
	  bit	optVerbose = FALSE; // Debug Verbosity
		begin
			this.ip6_version		= IP_VERSION_6;
		end
	endfunction : do_pre_randomize

	function void do_post_randomize;
	  bit	optVerbose = FALSE; // Debug Verbosity
		begin
			this.udp_checksum_type = GOOD;
			// These items that can't be randomized
			this.udp_length			= UDP_HEADER_SIZE + this.udp_data.size ( );
			this.ip6_next_header	= NH_UDP;
			this.ip6_payload_length	= UDP_HEADER_SIZE + this.udp_data.size ( );
			this.ip6_version		= IP_VERSION_6;

			generate_udp_checksum();
		end
	endfunction : do_post_randomize

endclass : ip6_tcp_packet
