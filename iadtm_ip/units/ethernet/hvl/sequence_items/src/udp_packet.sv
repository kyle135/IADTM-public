// Author: Kyle D. Gilsdorf
import uvm_pkg::*;
`include "uvm_macros.svh"

class udp_packet extends uvm_sequence_item;
   typedef udp_packet this_type_t;

	//------------------------------------------//---------------------------------------------------------------------
	// Attributes								// Description(s)
	//------------------------------------------//---------------------------------------------------------------------
	rand byteStream_t	udp_data;				// [???:112] [UDP Data]
	rand bit [10:0]		udp_packet_count;		// [111:101] [UDP Count] Which UDP Packet of the stripe are we currently
												// processing.
	rand bit			udp_packet_raw;			// [100:100] [RAW Video Flag] If the incoming data is not encoded.
	rand bit [ 3:0]		udp_stripe_count;		// [ 99: 96] [Stripe Count] Which stripe of the frame are we currently
												// processing
		 bit [31:0]		udp_reserved;			// [ 95: 64] [Reserved]
	rand bit [15:0]		udp_checksum;			// [ 63: 48] [Checksum] The checksum field may be used for error-
												// checking of the header and data.
	rand bit [15:0]		udp_length;				// [ 47: 32] [Length] This field specifies the length in bytes of the
												// UDP header and UDP data. The minimum length is 8 bytes, the length
												// of the header.
	rand bit [15:0]		udp_destination_port;	// [ 31: 16] [Destination port number] This field identifies the
												// receiver port and is required. Similar to source port number, if the
												// client is the destination host then the port number will likely be
												// an ephemeral port number and if the destination host is the server
												// then the port number will likely be a well-known port number.
	rand bit [15:0]		udp_source_port;		// [ 15:  0] [Source port number] This field identifies the sender's
												// port, when used, and should be assumed to be the port to reply to if
												// needed. If not used, it should be zero. If the source host is the
												// client, the port number is likely to be an ephemeral port number.
	// Meta Attrribute(s)						//---------------------------------------------------------------------
		 bit			isIPv6;					// Used to determine child class (IPv4 vs. IPv6).

	`uvm_object_utils (udp_packet)

	//-----------------------------------------------------------------------------------------------------------------
	// Constructor
	//-----------------------------------------------------------------------------------------------------------------
	function new ( string name = "udp_packet");
	begin
		super.new ( name );
	end
	endfunction : new
	//------------------------------------------------------------------//---------------------------------------------
	// OOP Support Functions											// Description(s)
	//------------------------------------------------------------------//---------------------------------------------
	function void set_isIPv6 ( bit value = TRUE );
	begin
		this.isIPv6 = value;
	end
	endfunction
	//------------------------------------------------------------------//---------------------------------------------
	// UVM Utility Functions											// Description(s)
	//------------------------------------------------------------------//---------------------------------------------
	virtual function string convert2string ( );							//
	// Local Variable(s)												//---------------------------------------------
		string	returnValueString 	= "";								// return string with the information contained in the instance of this class
		string	byteDataString		= "";								//
		int		i			= 'd0;										//
		int		localMSb	= 'd0;										//
		int		localLSb	= 'd0;										//
		int		globalMSb	= 'd0;										//
		int		globalLSb	= 'd0;										//
		int		MSBIndex	= 'd0;
		int		LSBIndex	= 'd0;										//
	begin																//
		MSBIndex = this.udp_data.size ( );								//
		for ( i = MSBIndex - 1; i >= 0; i = i - 1 ) begin				//
			byteDataString = { byteDataString, $psprintf ( "%02x", this.udp_data[i] )  };

			if ( i % 16 == 0 ) begin									// We are at a 128-bit boundary (16-byte)
				LSBIndex = i;											//
				localMSb	= ( MSBIndex * $size ( byte ) ) - 1;		//
				localLSb	= ( LSBIndex * $size ( byte ) ) - 0;		//
				if ( this.isIPv6 == TRUE ) begin : IPV6_UDP_DATA_MSB	//
					globalMSb	= ( MSBIndex * $size ( byte ) ) + 512 - 1;
					globalLSb	= ( LSBIndex * $size ( byte ) ) + 512 - 0;
				end
				else begin
					globalMSb	= ( MSBIndex * $size ( byte ) ) + 384 - 1;
					globalLSb	= ( LSBIndex * $size ( byte ) ) + 384 - 0;
				end
				returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.data[%7d:%7d]           0x%s", globalMSb, globalLSb, localMSb, localLSb, byteDataString ) };
				// Set the MSB index
				MSBIndex		= i;
				byteDataString	= "";
			end															//
		end

		if ( this.isIPv6 == TRUE ) begin
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.packet_count[10:0]              0x%03x (%d)",	511, 501,	this.udp_packet_count[10:0],	this.udp_packet_count[10:0]		) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.video_raw                       0x%01x",		500, 500,	this.udp_packet_raw												) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.stripe_count[3:0]               0x%01x (%d)",	499, 496,	this.udp_stripe_count[3:0],		this.udp_stripe_count[3:0]		) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.checksum[15:0]                  0x%04x",		495, 480,	this.udp_checksum[15:0] 										) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.length[15:0]                    0x%04x (%6d)",479, 464,	this.udp_length[15:0],			this.udp_length[15:0] 			) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.destination_port[15:0]          0x%04x (%6d)",463, 448,	this.udp_destination_port[15:0],this.udp_destination_port[15:0] ) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.source_port[15:0]               0x%04x (%6d)",447, 432,	this.udp_source_port[15:0],		this.udp_source_port[15:0]		) };
		end else begin
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.packet_count[10:0]              0x%03x (%d)",	383, 373,	this.udp_packet_count[10:0],	this.udp_packet_count[10:0]		) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.packet_raw                      0x%01x",		372, 372,	this.udp_packet_raw												) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.stripe_count[3:0]               0x%01x (%d)",	371, 368,	this.udp_stripe_count[3:0],		this.udp_stripe_count[3:0]		) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.reserved[31:16]                 0x%08x",		367, 336,	this.udp_reserved[31:16]										) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.checksum[15: 0]                 0x%04x",		335, 320,	this.udp_checksum[15:0]											) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.length[15:0]                    0x%04x (%6d)",319, 304,	this.udp_length[15:0], 			this.udp_length[15:0]			) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.destination_port[15:0]          0x%04x (%6d)",303, 288,	this.udp_destination_port[15:0],this.udp_destination_port[15:0] ) };
			returnValueString = { returnValueString, $psprintf ( "\n[%7d:%7d] udp.source_port[15:0]               0x%04x (%6d)",287, 272,	this.udp_source_port[15:0],		this.udp_source_port[15:0]		) };
		end
		return returnValueString;
	end
	endfunction : convert2string

	
	virtual function void unpack;										//---------------------------------------------
	ref		byteStream_t	byteStream;									// @param byteStream -
	// Local Variable(s)												//---------------------------------------------
			string		s				= "";							//
			string		byteDataString	= "";							//
			int			i				= 'd0;							// We need the index variable i to be global to 
			//															// the function's name-space so that it can be 
			//															// used after the foreach loop for termination 
			//															// condition checking.
			int 		globalMSb		= 'd0;							//
			int 		globalLSb		= 'd0;							//
			int 		localMSb		= 'd0;							//
			int 		localLSb		= 'd0;							//
			int			MSBIndex		= 'd0;							//
			int			LSBIndex		= 'd0;							//			
	// Main Function													//---------------------------------------------
	begin																//
		this.udp_source_port[15:8]		= byteStream.pop_front( );		//
		this.udp_source_port[ 7:0]		= byteStream.pop_front( );		//
		this.udp_destination_port[15:8]	= byteStream.pop_front( );		//
		this.udp_destination_port[ 7:0]	= byteStream.pop_front( );		//
		this.udp_length[15:8]			= byteStream.pop_front( );		//
		this.udp_length[ 7:0]			= byteStream.pop_front( );		//
		this.udp_checksum[15:8]			= byteStream.pop_front( );		//
		this.udp_checksum[ 7:0]			= byteStream.pop_front( );		//
		if ( this.isIPv6 ) begin
			{ this.udp_stripe_count[3:0], this.udp_packet_raw, this.udp_packet_count[10:8] } = byteStream.pop_front( );
			{                                                  this.udp_packet_count[ 7:0] } = byteStream.pop_front( );
		end else begin
			{                                                  this.udp_reserved[31:24]    } = byteStream.pop_front( );
			{                                                  this.udp_reserved[23:16]    } = byteStream.pop_front( );
			{                                                  this.udp_reserved[15: 8]    } = byteStream.pop_front( );
			{                                                  this.udp_reserved[ 7: 0]    } = byteStream.pop_front( );
			{ this.udp_stripe_count[3:0], this.udp_packet_raw, this.udp_packet_count[10:8] } = byteStream.pop_front( );
			{                                                  this.udp_packet_count[ 7:0] } = byteStream.pop_front( );
		end

		this.udp_data.delete ( ) ;										// Don't want stale data from anything previously done.
		foreach ( byteStream[i] ) begin									//
			this.udp_data.push_back ( byteStream[i] );					//
		end																//
		byteStream.delete ( );											// Memory cleanup

		if ( this.isIPv6 == TRUE ) begin
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.source_port[15:0]      0x%04x", 447, 432, this.udp_source_port[15:0]		), UVM_FULL )
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.destination_port[15:0] 0x%04x", 463, 448, this.udp_destination_port[15:0]	), UVM_FULL )
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.length[15:0]           0x%04x", 479, 464, this.udp_length[15:0]			), UVM_FULL )
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.checksum[15:0]         0x%04x", 495, 480, this.udp_checksum[15:0]			), UVM_FULL )
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.stripe_count[3:0]      0x%01x", 499, 496, this.udp_stripe_count[3:0]		), UVM_FULL )
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.video_raw              0x%01x", 500, 500, this.udp_packet_raw				), UVM_FULL )
			`uvm_info ( "UNPACK", $sformatf ( "[%7d:%7d] udp.packet_count[10:0]     0x%03x", 511, 501, this.udp_packet_count[10:0]		), UVM_FULL )
		end else begin
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.source_port[15:0]      0x%04x", 287, 272, this.udp_source_port[15:0]		), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.destination_port[15:0] 0x%04x", 303, 288, this.udp_destination_port[15:0]	), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.length[15:0]           0x%04x", 319, 304, this.udp_length[15:0]			), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.checksum[15:0]         0x%04x", 303, 288, this.udp_checksum[15:0]			), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp_reserved[31:0]         0x%08x", 367, 352, this.udp_reserved[31:0]			), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.stripe_count[3:0]      0x%01x", 371, 368, this.udp_stripe_count[3:0]		), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.video_raw              0x%01x", 372, 372, this.udp_packet_raw				), UVM_FULL )
			`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.packet_count[10:0]     0x%03x", 383, 373, this.udp_packet_count[10:0]		), UVM_FULL )
		end
		//																//
		MSBIndex = this.udp_data.size ( );								//
		for ( i = MSBIndex - 1; i >= 0; i = i - 1 ) begin				//
			byteDataString = { byteDataString, $psprintf ( "%02x", this.udp_data[i] )  };
			// /
			if ( i % 16 == 0 ) begin									// We are at a 128-bit boundary (16-byte)
				LSBIndex	= i;										//
				localMSb	= ( MSBIndex * $size ( byte ) ) - 1;		//
				localLSb	= ( LSBIndex * $size ( byte ) ) - 0;		//
				if ( this.isIPv6 == TRUE ) begin : IPV6_UDP_DATA_MSB	//
					globalMSb	= ( MSBIndex * $size ( byte ) ) + 512 - 1;
					globalLSb	= ( LSBIndex * $size ( byte ) ) + 512 - 0;
				end
				else begin
					globalMSb	= ( MSBIndex * $size ( byte ) ) + 384 - 1;
					globalLSb	= ( LSBIndex * $size ( byte ) ) + 384 - 0;
				end
				`uvm_info ( "UNPACK", $psprintf ( "[%7d:%7d] udp.data[%7d:%7d]           0x%s", globalMSb, globalLSb, localMSb, localLSb, byteDataString ), UVM_FULL )
				
				MSBIndex		= i;									// Set the MSB index
				byteDataString	= "";									// Clear the byte string.
			end															//
		end
	end																	//
	endfunction : unpack												//

	//@param byteStream -												//
	virtual function void pack;											// Put all packet components into a bytestream.
	// Function Parameter(s)											//---------------------------------------------
	ref		byteStream_t	byteStream;									// The bystream we will be filling
	// Local Variables													//---------------------------------------------
			int				x 				= 0;						//
			string			s				= "";						//
	begin																// Main block
		if ( this.isIPv6 == TRUE ) begin : IPV6_UDP_DATA_BIT_LOCATION	//
			x = 512;													//
		end else begin : IPV4_UDP_DATA_BIT_LOCATION						//
			x = 272;													//
		end	: IPV4_UDP_DATA_BIT_LOCATION

		foreach ( this.udp_data[i] ) begin								//
			if ( i % 16 == 0 ) begin									//
				s = $psprintf ( "[%7d:%7d] udp.data[%7d:%7d]   0x",
					( ( i + 16 ) * 8 ) - 1 + x,
					( ( i +  0 ) * 8 ) - 0 + x,
					( ( i + 16 ) * 8 ) - 1,
					( ( i +  0 ) * 8 ) - 0);
			end
			s = $psprintf ( "%s%02x", s, this.udp_data[i] );
			if ( i % 16 == 15 ) begin
				`uvm_info ( "PACK", s, UVM_FULL )
			end
		end
		`uvm_info ( "PACK", s, UVM_FULL )

		if ( this.isIPv6 == TRUE  ) begin
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.packet_count[10:0]      0x%03x", 511, 501, this.udp_packet_count[10:0]		), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.video_raw               0x%01x", 500, 500, this.udp_packet_raw				), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.stripe_count[3:0]       0x%01x", 499, 496, this.udp_stripe_count[3:0]		), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.checksum[15:0]          0x%04x", 495, 480, this.udp_checksum[15:0]			), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.length[15:0]            0x%04x", 479, 464, this.udp_length[15:0]				), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.destination_port[15:0]  0x%04x", 463, 448, this.udp_destination_port[15:0]	), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.source_port[15:0]       0x%04x", 447, 432, this.udp_source_port[15:0]		), UVM_FULL )
		end else begin
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.packet_count[10:0]      0x%03x", 383, 373, this.udp_packet_count[10:0]		), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.packet_raw              0x%01x", 372, 372, this.udp_packet_raw				), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.stripe_count[3:0]       0x%01x", 371, 368, this.udp_stripe_count[3:0]		), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp_reserved[31:0]          0x%08x", 367, 352, this.udp_reserved[31:0]			), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.checksum[15:0]          0x%04x", 303, 288, this.udp_checksum[15:0]			), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.length[15:0]            0x%04x", 319, 304, this.udp_length[15:0]				), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.destination_port[15:0]  0x%04x", 303, 288, this.udp_destination_port[15:0]	), UVM_FULL )
			`uvm_info ( "PACK", $psprintf ( "[%7d:%7d] udp.source_port[15:0]       0x%04x", 287, 272, this.udp_source_port[15:0]		), UVM_FULL )
		end

		for ( int i = 0; i < this.udp_data.size ( ); i = i + 1 ) begin
			byteStream.push_back  ( this.udp_data[i] );
		end

		if ( this.isIPv6 ) begin
			byteStream.push_front ( {                                                  this.udp_packet_count[ 7:0] } );
			byteStream.push_front ( { this.udp_stripe_count[3:0], this.udp_packet_raw, this.udp_packet_count[10:8] } );
		end else begin
			byteStream.push_front ( {                                                  this.udp_packet_count[ 7:0] } );
			byteStream.push_front ( { this.udp_stripe_count[3:0], this.udp_packet_raw, this.udp_packet_count[10:8] } );
			byteStream.push_front ( {                                                  this.udp_reserved[ 7: 0]    } );
			byteStream.push_front ( {                                                  this.udp_reserved[15: 8]    } );
			byteStream.push_front ( {                                                  this.udp_reserved[23:16]    } );
			byteStream.push_front ( {                                                  this.udp_reserved[31:24]    } );
		end

		byteStream.push_front ( this.udp_checksum[ 7:0] );				//
		byteStream.push_front ( this.udp_checksum[15:8] );				//
		byteStream.push_front ( this.udp_length[ 7:0] );				//
		byteStream.push_front ( this.udp_length[15:8] );				//
		byteStream.push_front ( this.udp_destination_port[ 7:0] );		//
		byteStream.push_front ( this.udp_destination_port[15:8] );		//
		byteStream.push_front ( this.udp_source_port[ 7:0] );			//
		byteStream.push_front ( this.udp_source_port[15:8] );			//
	end																	//
	endfunction : pack													//

	function bit do_compare	(											//----------------------------------
		uvm_object rhs, 												//
		uvm_comparer comparer											//
	);																	//
	bit			optVerbose = TRUE;										// Debug verbosity
	udp_packet	packet;													// Target for casting upwards.
	begin																//---------------------------------
		//--------------------------------------------------------------//---------------------------------------------
		if ( $cast ( packet, rhs ) == FALSE ) begin	: COMP_CAST			//
			`uvm_fatal	( "COMPARE", "$cast failed..." )				//
			return FAILURE;												//
		end
		`uvm_info	( "COMPARE", "$cast passed...", UVM_FULL )			//
		//--------------------------------------------------------------//---------------------------------------------
		if ( packet.udp_data.size ( ) != this.udp_data.size ( ) ) begin	//
			`uvm_error ( "COMPARE", $psprintf ( "udp_data.size ( ) comparison failed [GLD] %d [ACT] %d", this.udp_data.size ( ), packet.udp_data.size ( ) ) )
			return FAILURE;
		end
		//--------------------------------------------------//---------------------------------------------------------
		for ( int i = 0; i < this.udp_data.size ( ); i = i + 1 )
			if ( !comparer.compare_field(					// Call the UVM Comparer utility functions.
				.name	( "udp.data"					),	// The name is used for storing and printing a miscompare.
				.lhs	( this.udp_data[i]				),	// The left-hand-side object used for comparison.
				.rhs	( packet.udp_data[i]			),	// The right-hand side object used for comparison.
				.size	(  8							) )	// The size variable indicates the number of bits to compare.
			) return FAILURE;								//
		`uvm_info	( "COMPARE", "udp.data comparison passed.", UVM_FULL )
		//--------------------------------------------------//---------------------------------------------------------
		if ( !comparer.compare_field(						// Call the UVM Comparer utility functions.
			.name		( "udp.packet_count[10:0]"		),	// The name used for storing and printing miscompares.
			.lhs		( this.udp_packet_count[10:0]	),	// The left-hand side object use for comparison.
			.rhs		( packet.udp_packet_count[10:0] ),	// The right-hand side object used for comparison.
			.size		( 11							) )	// The size variable indicates the number of bits to compare.
		) return FAILURE;									// Head home in failure.
		`uvm_info ( "COMPARE", "udp.packet_count[10:0] comparison passed.", UVM_FULL )
		//--------------------------------------------------//---------------------------------------------------------
		if ( !comparer.compare_field(						// Call the UVM Comparer utility functions.
			.name		( "udp.packet_raw"				),	// The name used for storing and printing miscompares.
			.lhs		( this.udp_packet_raw			),	// The left-hand side object use for comparison.
			.rhs		( packet.udp_packet_raw			),	// The right-hand side object used for comparison.
			.size		( 1								) )	// The size variable indicates the number of bits to compare.
		) return FAILURE;									//
		`uvm_info ( "COMPARE", "udp.packet_raw comparison passed", UVM_FULL )
		//--------------------------------------------------//-----------------------------------------------------------
//		if ( !comparer.compare_field(						// Call the UVM Compararer utility functions
//			.name		( "udp.stripe_count[3:0]"		),	// The name used for storing and printing miscompares.
//			.lhs		( this.udp_stripe_count[3:0]	),	// The left-hand side object use for comparison.
//			.rhs		( packet.udp_stripe_count[3:0]	),	// The right-hand side object used for comparison.
//			.size		( 4								) )	// The size variable indicates the number of btis to compare.
//		) return FAILURE;
		`uvm_info	( "COMPARE", "udp.stripe_count[3:0] comparison passed.", UVM_FULL )
		//-------------------------------------------------------------------------------------------------------------
		if ( !comparer.compare_field(						// Call the UVM Comparer utility functions.
			.name		( "udp.checksum[15:0]"			),	// The name is used for storing and printing a miscompare.
			.lhs		( this.udp_checksum[15:0]		),	// The left-hand-side object used for comparison.
			.rhs		( packet.udp_checksum[15:0]		),	// The right-hand side object used for comparison.
			.size		( 16							) ) // The size variable indicates the number of bits to compare.
		) return FAILURE;									//
		`uvm_info	( "COMPARE", "udp.checksum[15:0] comparison passed.", UVM_FULL )
		//--------------------------------------------------//---------------------------------------------------------
		if ( !comparer.compare_field(						// Call the UVM Comparer utility functions.
			.name	( "udp.length[15:0]"				),	// The name used for storing and printing miscompares.
			.lhs	( this.udp_length[15:0]				),	// The left-hand-side objects used for comparison.
			.rhs	( packet.udp_length[15:0]			),	// The right-hand side object used for comparison.
			.size	( 16								) )	// The size variable indicates the number of bits to compare.
		) return FAILURE;									//
		//            ___ID____  _____________________MESSAGE___________________	_VERBOSITY_
		`uvm_info	( "COMPARE", "udp.length[15:0] comparison passed.",				UVM_FULL	)
		//--------------------------------------------------//---------------------------------------------------------
		if ( !comparer.compare_field(						// Call the UVM Comparer utility functions.
			.name	( "udp.destination_port[15:0]"		),	// The name used for storing and printing miscompares.
			.lhs	( this.udp_destination_port[15:0]	),	// The left-hand-side object used for comparison.
			.rhs	( packet.udp_destination_port		),	// The right-hand side object used for comparison.
			.size	( 16								) )	// The size variable indicates the number of bits to compare.
		) return FAILURE;									//
		//            ___ID____  _____________________MESSAGE___________________	_VERBOSITY_
		`uvm_info	( "COMPARE", "udp_destination_port[15:0] comparison passed.",	UVM_FULL	)
		//----------------------------------------------//---------------------------------------------------------------
		if ( !comparer.compare_field(						// Call the UVM Comparer utility functions.
			.name	( "udp.source_port[15:0]"			),	// The name is used for storing andprinting miscompares.
			.lhs	( this.udp_source_port[15:0]		),	// The left-hand-side object used for comparison.
			.rhs	( packet.udp_source_port[15:0]		),	// The right-hand side object used for comparison.
			.size	( 16								) )	// The size variable indicates the number of bits to compare.
		) return FAILURE;									//
		`uvm_info ( "COMPARE", "udp.source_port[15:0] comparison passed.", UVM_FULL ) // The good news....
		//------------------------------ udp.reserved[31:0]	//---------------------------------------------------------
		if ( isIPv6 == FALSE ) begin						// If we are an IPv4 PAcket
			if ( !comparer.compare_field (					// Call the UVM Comparer utility functions.
				.name	( "udp.reserved.[31:0]"			),	// The name used for storing and printing miscompares.
				.lhs	( this.udp_reserved[31:0]		),	// The left-hand side object use for comparison.
				.rhs	( packet.udp_reserved[31:0]		),	// The right-hand side object used for comparison.
				.size	( 32							) )	// The size variable indicates the number of bits to compare.
			) return FAILURE;								//
			`uvm_info ( "COMPARE", "udp.reserved[31:0] comparison passed.", UVM_FULL ) // The good news...
		end
		//-------------------------------------------------------------------------------------------------------------
		return SUCCESS;
	end
	endfunction : do_compare

	function automatic void do_copy ( uvm_object rhs );
	udp_packet	packet;
	begin
		`uvm_info	( "do_copy", "do_copy - ENTER", UVM_DEBUG )

		if ( rhs == null ) begin											// Check if the object being passed in is even real.
			`uvm_error( get_name ( ), "rhs does not point to a valid memory location" )
			return;
		end else if ( ! $cast( packet, rhs ) ) begin						// Cast to see if we have the right packet type
			`uvm_error( get_name ( ), "rhs is not a udp_packet transaction" )
			return;
		end else begin														//
			this.udp_source_port		= packet.udp_source_port[15:0];		//
			this.udp_destination_port	= packet.udp_destination_port[15:0];//
			this.udp_length				= packet.udp_length[15:0];			//
			this.udp_checksum			= packet.udp_checksum[15:0];		//
			if ( isIPv6 == FALSE )  begin									// Is this an IPv6 packet? No, great!
				this.udp_reserved[31:0] = packet.udp_reserved[31:0];		//
			end
			this.udp_stripe_count[3:0]	= packet.udp_stripe_count[3:0];		//
			this.udp_packet_raw			= packet.udp_packet_raw;			//
			this.udp_packet_count[10:0]	= packet.udp_packet_count[10:0];	//
			this.udp_data.delete ( );										// Can't trust the byte array to be empty
			for ( int i = 0; i < packet.udp_data.size ( ); i = i + 1 ) begin
				this.udp_data.push_back ( packet.udp_data[i] );
			end
		end
		`uvm_info	( "do_copy", "do_copy - EXIT", UVM_DEBUG )
	end
	endfunction : do_copy

	//----------------------------------------------------------------------//-----------------------------------------
	// Crappy random functions (our license doesn't support randomize ( ))	// Description(s)
	//----------------------------------------------------------------------//-----------------------------------------
	function void do_randomize;												//
	begin																	//-----------------------------------------
		do_pre_randomize ( );												//

		// Randomize
		this.udp_destination_port	= $random ( ) & 16'hFFFF;				//
		this.udp_source_port		= $random ( ) & 16'hFFFF;				//
		this.udp_data.delete ( );											// Let's make sure this isn't putting bytes on an already existing Queue.
		if ( isIPv6 == FALSE ) begin
		   this.udp_length			= $urandom_range ( UDP_HEADER_SIZE + 32, UDP_HEADER_SIZE + 512 );
			for ( int i = 0; i < this.udp_length - UDP_HEADER_SIZE; i = i + 1 )	//
				this.udp_data.push_front ( $random ( ) & 8'hFF );				//

		end else begin
		   this.udp_length			= $urandom_range ( UDP_HEADER_SIZE + 32, UDP_HEADER_SIZE + 512 );
			for ( int i = 0; i < this.udp_length - UDP_HEADER_SIZE; i = i + 1 )	//
				this.udp_data.push_front ( $random ( ) & 8'hFF );				//

		end

		do_post_randomize ( );

		// if ( optVerbose ) begin												//
		//	`DISPLAY_VARIABLE ( "udp.checksum[15:0]",			"0x%04x", this.udp_checksum[15:0] )
		//	`DISPLAY_VARIABLE ( "udp.length[15:0]",				"0x%04x", this.udp_length[15:0] )
		//	`DISPLAY_VARIABLE ( "udp.destination_port[15:0]",	"0x%04x", this.udp_destination_port[15:0] )
		//	`DISPLAY_VARIABLE ( "udp.source_port[15:0]",		"0x%04x", this.udp_source_port[15:0] )
		//end																	//
	end																		//
	endfunction : do_randomize

	function void do_pre_randomize;
	begin																	//
		// if ( optVerbose ) $display ( "Entering do_pre_randomize ( ) at time %t", $realtime ( ) );
			if ( isIPv6 == FALSE ) begin
				this.udp_reserved = 16'h0000;
			end

			this.udp_packet_raw = FALSE;
		// if ( optVerbose ) $display ( "Exiting do_pre_randomize ( ) at time %t", $realtime ( ) );
	end
	endfunction : do_pre_randomize

	function void do_post_randomize;										//
	begin																	//
		// if ( optVerbose ) $display ( "Entering do_post_randomize ( ) at time %t", $realtime ( ) );

		if ( isIPv6 == FALSE ) begin
		   this.udp_length			= this.udp_data.size ( ) + UDP_HEADER_SIZE + 6;
		end else begin
   		   this.udp_length			= this.udp_data.size ( ) + UDP_HEADER_SIZE + 2;
		end
		// if ( optVerbose ) $display ( "Exiting do_post_randomize ( ) at time %t", $realtime ( ) );
	end							//
	endfunction  : do_post_randomize

endclass : udp_packet

