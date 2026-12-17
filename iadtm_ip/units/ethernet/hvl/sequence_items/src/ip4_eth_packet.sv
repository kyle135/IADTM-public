// Author: Kyle D. Gilsdorf

import uvm_pkg::*;

class ip4_eth_packet extends ip4_tcp_packet;

	`include "uvm_macros.svh"

	//---------------------------------------------------------------------------------------------
	// Type Definition(s)
	//---------------------------------------------------------------------------------------------
	typedef ip4_eth_packet this_type_t;
	//---------------------------------------------------------------------------------------------
	// Class Attributes
	//----------------------------------------------------------------------------------------------
	bit	[55:0]			preamble;						// 7 Octet Per-Amble
	bit	[ 7:0]			sdf;							// Start of Frame Detect
	bit	[47:0]			eth_destination_mac_address;	// Destination MAC Address
	bit	[47:0]			eth_source_mac_address;			// Source MAC Address
	eth_ether_type_t 	eth_ether_type;					// Ethernet Type

`uvm_object_utils (ip4_eth_packet)

	//--------------------------------------------------//-----------------------------------------
	// Constructor										// Description(s)
	//--------------------------------------------------//-----------------------------------------
	function new (string name = "ip4_eth_packet");		//
	begin												//-----------------------------------------
		super.new ( name );								//
		super.set_isIPv6 ( FALSE );						//
	end													//
	endfunction : new									//
	//----------------------------------------------------------------------------------------------
	// Utility Functions
	//----------------------------------------------------------------------------------------------
	virtual function string convert2string ( );
	// Local Variables
	string s;
	begin
		s = super.convert2string ( );
		s = { s, $psprintf( "\n[%7d:%7d] eth.ether_type[15:0]                0x%04x (%s)",
			111, 96,
			this.eth_ether_type[15:0],
			this.eth_ether_type.name ( ) ) };
		s = { s, $psprintf( "\n[%7d:%7d] eth.source_mac_address[47:0]        0x%012x (%02x:%02x:%02x:%02x:%02x:%02x)",
			95, 48,
			this.eth_source_mac_address,
			this.eth_source_mac_address[47:40],
			this.eth_source_mac_address[39:32],
			this.eth_source_mac_address[31:24],
			this.eth_source_mac_address[23:16],
			this.eth_source_mac_address[15: 8],
			this.eth_source_mac_address[ 7: 0] ) };
		s = { s, $psprintf( "\n[%7d:%7d] eth.destination_mac_address[47:0]   0x%012x (%02x:%02x:%02x:%02x:%02x:%02x)",
			47,	0,
			this.eth_destination_mac_address,
			this.eth_destination_mac_address[47:40],
			this.eth_destination_mac_address[39:32],
			this.eth_destination_mac_address[31:24],
			this.eth_destination_mac_address[23:16],
			this.eth_destination_mac_address[15: 8],
			this.eth_destination_mac_address[ 7: 0] ) };
		return s;
	end
	endfunction : convert2string

	// provide the do_unpack() override method in this class
	//@param
	virtual function void unpack;
	ref		byteStream_t	byteStream;
	begin
		this.eth_destination_mac_address[47:40] = byteStream.pop_front( );
		this.eth_destination_mac_address[39:32] = byteStream.pop_front( );
		this.eth_destination_mac_address[31:24] = byteStream.pop_front( );
		this.eth_destination_mac_address[23:16] = byteStream.pop_front( );
		this.eth_destination_mac_address[15: 8] = byteStream.pop_front( );
		this.eth_destination_mac_address[ 7: 0] = byteStream.pop_front( );
		this.eth_source_mac_address[47:40]		= byteStream.pop_front( );
		this.eth_source_mac_address[39:32]		= byteStream.pop_front( );
		this.eth_source_mac_address[31:24]		= byteStream.pop_front( );
		this.eth_source_mac_address[23:16]		= byteStream.pop_front( );
		this.eth_source_mac_address[15: 8]		= byteStream.pop_front( );
		this.eth_source_mac_address[ 7: 0]		= byteStream.pop_front( );
		this.eth_ether_type[15:8]				= byteStream.pop_front( );
		this.eth_ether_type[ 7:0]				= byteStream.pop_front( );

		`uvm_info ( "UNPACK",	$psprintf ( "[%7d:%7d] eth.destination_mac_address[47:0] 0x%12x",  47,  0, this.eth_destination_mac_address[47:0]	), UVM_FULL )
		`uvm_info ( "UNPACK",	$psprintf ( "[%7d:%7d] eth.source_mac_address[47:0]      0x%12x",  95, 48, this.eth_source_mac_address[47:0]		), UVM_FULL )
		`uvm_info ( "UNPACK",	$psprintf ( "[%7d:%7d] eth.ether_type[15:0]              0x%04x", 111, 96, this.eth_ether_type[15:0]				), UVM_FULL )

		super.unpack( byteStream );
	end
	endfunction : unpack

	// provide the do_pack() override method in this class
	virtual function void pack;
	ref		byteStream_t	byteStream;
	begin
		super.pack ( byteStream );

		`uvm_info ( "PACK",		$psprintf ( "[%7d:%7d] eth.ether_type[15:0]              0x%04x", 111, 96, this.eth_ether_type[15:0]				), UVM_FULL )
		`uvm_info ( "PACK",		$psprintf ( "[%7d:%7d] eth.source_mac_address[47:0       0x%12x",  95, 48, this.eth_source_mac_address[47:0]		), UVM_FULL )
		`uvm_info ( "PACK",		$psprintf ( "[%7d:%7d] eth.destination_mac_address[47:0] 0x%12x",  47,  0, this.eth_destination_mac_address[47:0]	), UVM_FULL )

		byteStream.push_front ( 8'( this.eth_ether_type[ 7: 0] ) );
		byteStream.push_front ( 8'( this.eth_ether_type[15: 8] ) );

		byteStream.push_front ( 8'( this.eth_source_mac_address[ 7: 0] ) );
		byteStream.push_front ( 8'( this.eth_source_mac_address[15: 8] ) );
		byteStream.push_front ( 8'( this.eth_source_mac_address[23:16] ) );
		byteStream.push_front ( 8'( this.eth_source_mac_address[31:24] ) );
		byteStream.push_front ( 8'( this.eth_source_mac_address[39:32] ) );
		byteStream.push_front ( 8'( this.eth_source_mac_address[47:40] ) );

		byteStream.push_front ( 8'( this.eth_destination_mac_address[ 7: 0] ) );
		byteStream.push_front ( 8'( this.eth_destination_mac_address[15: 8] ) );
		byteStream.push_front ( 8'( this.eth_destination_mac_address[23:16] ) );
		byteStream.push_front ( 8'( this.eth_destination_mac_address[31:24] ) );
		byteStream.push_front ( 8'( this.eth_destination_mac_address[39:32] ) );
		byteStream.push_front ( 8'( this.eth_destination_mac_address[47:40] ) );
	end
	endfunction : pack

	function bit do_compare ( uvm_object rhs, uvm_comparer comparer );
	// Local Variables													//-------------------------------------------------
	ip4_eth_packet	packet;												// Cast target for proper class attribute access
	bit				optVerbose = TRUE;									// Debug Verbosity
	begin																//-------------------------------------------------
		//--------------------------------------------------------------//-------------------------------------------------
		if ( $cast ( packet, rhs ) == FALSE	) begin						// Returns a TRUE if cast succeed
			`uvm_fatal	( "COMPARE", "$cast failed..." )				//
			return FAILURE;												//
		end else begin													//
			`uvm_info	( "COMPARE", "$cast passed.", UVM_HIGH )		//
		end																//
		//--------------------------------------------------------------//---------------------------------------------
		if ( super.do_compare ( packet, comparer ) == FAILURE ) begin	//
			`uvm_fatal	( "COMPARE", "super.do_compare ( ) failed." )	//
			return FAILURE;												//
		end else begin													//
			`uvm_info	( "COMPARE", "super.do_compare ( ) passed...", UVM_HIGH )
		end																//
		//---------------------------------------- eth_ether_type[15:0] //---------------------------------------------
		if ( !comparer.compare_field (									//
			.name		( "eth.ether_type[15:0]"					),	//
			.lhs		( this.eth_ether_type[15:0]					),	//
			.rhs		( packet.eth_ether_type[15:0]				),	//
			.size		( 16										) )	//
		) begin															//
			`uvm_fatal	( "COMPARE", "eth.ether_type[15:0] comparison failed." )
			return FAILURE;												//
		end else begin													//
			`uvm_info	( "COMPARE", "eth.ether_type[15:0] comparison passed.", UVM_HIGH )
		end																//
		//-------------------------------- eth_source_mac_address[47:0]	//-------------------------------------------------
		if ( !comparer.compare_field  (									//
			.name		( "eth.source_mac_address[47:0]"			),	//
			.lhs		( this.eth_source_mac_address[47:0]			),	//
			.rhs		( packet.eth_source_mac_address[47:0]		),	//
			.size		( 48										) )	//
		) begin															//
			`uvm_fatal	( "COMPARE", "eth.source_mac_address[47:0] comparison failed." )
			return FAILURE;												//
		end else begin													//
			`uvm_info	( "COMPARE", "eth.source_mac_address[47:0] comparison passed.", UVM_HIGH )
		end																//
		//--------------------------- eth_destination_mac_address[47:0] //---------------------------------------------
		if (!comparer.compare_field	(									//
			.name		( "eth.destination_mac_address[47:0]"		),	//
			.lhs		( this.eth_destination_mac_address[47:0]	),	//
			.rhs		( packet.eth_destination_mac_address[47:0]	),	//
			.size		( 48										) )	//
		) begin															//
			`uvm_fatal	( "COMPARE", "eth.destination_mac_address[47:0] comparison failed." )
			return FAILURE;												//
		end else begin													//
			`uvm_info	( "COMPARE", "eth.destination_mac_address[47:0] comparison passed.", UVM_HIGH )
		end																//
		//--------------------------------------------------------------//-------------------------------------------------
		return SUCCESS;													//
	end																	//
	endfunction : do_compare											//

	function automatic void do_copy ( uvm_object rhs );					//
	ip4_eth_packet packet;
	begin
		`uvm_info	( "do_copy", "do_copy - ENTER", UVM_DEBUG )

		if ( rhs == null ) begin									// Check if the object being passed in is even real.
			`uvm_error( get_name ( ), "rhs does not point to a valid memory location" )
			return;
		end else if ( !$cast( packet, rhs ) ) begin
			`uvm_error( get_name(), "rhs is not a ip4_eth_packet transaction" )
			return;
		end else begin
			super.do_copy ( packet );
			this.eth_ether_type					= packet.eth_ether_type;
			this.eth_source_mac_address			= packet.eth_source_mac_address;
			this.eth_destination_mac_address	= packet.eth_destination_mac_address;
		end
		`uvm_info	( "do_copy", "do_copy - EXIT", UVM_DEBUG )
	end
   endfunction : do_copy

	//-------------------------------------------------------------------------------------------------------------
	// Crappy random functions (our license doesn't support randomize ( ))
	//-------------------------------------------------------------------------------------------------------------
	function void do_randomize;										//
	begin
		// $display ( "[Entering] do_randomize ( ) at time %t", $realtime ( ) );

		super.do_randomize ( );

		do_pre_randomize ( );

		this.eth_destination_mac_address =
			( ( $random ( ) & 8'hFF ) << 0*8 ) |
			( ( $random ( ) & 8'hFF ) << 1*8 ) |
			( ( $random ( ) & 8'hFF ) << 2*8 ) |
			( ( $random ( ) & 8'hFF ) << 3*8 ) |
			( ( $random ( ) & 8'hFF ) << 4*8 ) |
			( ( $random ( ) & 8'hFF ) << 5*8 );

		this.eth_source_mac_address =
			( ( $random ( ) & 8'hFF ) << 0*8 ) |
			( ( $random ( ) & 8'hFF ) << 1*8 ) |
			( ( $random ( ) & 8'hFF ) << 2*8 ) |
			( ( $random ( ) & 8'hFF ) << 3*8 ) |
			( ( $random ( ) & 8'hFF ) << 4*8 ) |
			( ( $random ( ) & 8'hFF ) << 5*8 );

		do_post_randomize ( );

		// `DISPLAY_VARIABLE ( "eth_ether_type", "%02x", this.eth_ether_type )
		// `DISPLAY_VARIABLE ( "eth_source_mac_address", "0x%12x", this.eth_source_mac_address )
		// `DISPLAY_VARIABLE ( "eth_destination_mac_address", "0x%12x", this.eth_destination_mac_address )
	end
	endfunction : do_randomize

	function void do_pre_randomize;
	// Local Variable(s)		//---------------------------------
	bit	optVerbose = FALSE;		// Debug Verbosity
	begin
								//
	end
	endfunction : do_pre_randomize

	function void do_post_randomize;
	// Local Variable(s)		//---------------------------------
	bit	optVerbose = FALSE;		// Debug Verbosity
	begin
		this.eth_ether_type = ET_INTERNET_PROTOCOL_VERSION_4;
	end
	endfunction  : do_post_randomize

endclass : ip4_eth_packet
