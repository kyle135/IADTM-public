// Author: Kyle D. Gilsdorf


interface avalon_stream_interface ( clk, rst );
	import uvm_pkg::*;
	`include "uvm_macros.svh"
	import transactions_pkg::*;

	`include "rtl_common.vh"
	`include "sim_common.vh"
	//------------------------------------------------------//---------------------------------------------------------
	//														// Description(s)
	//------------------------------------------------------//---------------------------------------------------------
	parameter	int				dataWidth		= 64;		// Width of data bus
	parameter	int				channelWidth	= 5;		// Width of the channel bus
	parameter	bit				sideBandSignals	= FALSE;	// Enable glue logic hack.
	input		wire			clk;						// Core Logic Clock
	input		wire			rst;						// Core Logic Reset (Active-High)
	//------------------------------------------------------//---------------------------------------------------------
	// Debug Hooks											// Description(s)
	//------------------------------------------------------//---------------------------------------------------------
	localparam	bit				bigEndianessFlag= FALSE;	// Do we reverse the bytes?
	localparam	int				DEBUG_TIMEOUT	= 100000;	// How long before we get bored of the logic sucking?
	//------------------------------------------------------//---------------------------------------------------------
	// Signals to wiggle									// Description(s)
	//------------------------------------------------------//---------------------------------------------------------
	// Avalon Stream Interface signals						//---------------------------------------------------------
	logic						ready;						// The target actually wants to hear what you
	//														// have to say! Basically means if the valid flag is set 
	//														// data it moving.
	logic						valid;						// The data bus contains valid information.
	logic	[dataWidth   -1:0]	data;						// The message man. The message. Dig it.
	logic						startofpacket;				// Start of the packet marker.
	logic						endofpacket;				// End of the packet marker.
	logic	[             2:0]	empty;						// Number of bytes missing from data bus.
	logic	[channelWidth-1:0]	channel;					// The channel associated with the packet.
	// Side-Band Signals									//---------------------------------------------------------
	logic						startofframe;				// Packet wide framing signal to indicate startofframe
	//														// signal has been seen.
	logic						startofstripe;				// Packet wide framing signal to indicate this is the 
	//														// beginning of a stripe within the current frame.
	logic						packet_raw;					// This frame has bpyassed the TICO Encoder.

	modport  source (
		input  ready,
		output valid,
		output data,
		output startofpacket,
		output endofpacket,
		output empty,
		output channel
	);

	modport  sink (
		output ready,
		input  valid,
		input  data,
		input  startofpacket,
		input  endofpacket,
		input  empty,
		input  channel
	);

	// synthesis translate_off
	//--------------------------------------------------//-------------------------------------------------------------
	// Tasks											//
	//--------------------------------------------------//-------------------------------------------------------------
	initial begin										//
		uvm_default_packer.use_metadata = 1;			//
	end													//

	task automatic transmitIP4Packet;					//-------------------------------------------------------------
	ref		ip4_eth_packet	packet;						// Incoming packet to transmit
	input	bit [4:0]		currentChannel;				// Channel number to pass to the Avalon Stream Interface
	// Local Variable(s)								//-------------------------------------------------------------
			byteStream_t	byteStream;					// Our temporary bytestream holder for our packet to be sent.
	begin												// Main Function
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Enter " ), UVM_DEBUG )
		void'( packet.pack ( byteStream ) );			// Get the packet into a bucket of bytes.
		transmitBytes ( byteStream, currentChannel );	// Transmit the byte stream physically (here we mean simulationally)
		byteStream.delete ( );							// Memory management
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Exit  " ), UVM_DEBUG )	  
	end													//
	endtask : transmitIP4Packet							//-------------------------------------------------------------

   task automatic transmitIP6Packet;					//-------------------------------------------------------------
	ref		ip6_eth_packet	packet;						// Incoming packet to transmit
	input	bit [4:0]		currentChannel;				// Channel number to pass to the Avalon Stream Interface
	// Local Variable(s)								//-------------------------------------------------------------
			byteStream_t	byteStream;					// Our temporary bytestream holder for our packet to be sent.
	begin												// Main Function
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Enter " ), UVM_DEBUG )		  
		void'( packet.pack ( byteStream ) );			// Get the packet into a bucket of bytes.
		transmitBytes ( byteStream, currentChannel );	// Transmit the byte stream physically (here we mean simulationally)
		byteStream.delete ( );							// Memory management
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Exit  " ), UVM_DEBUG )
	end													//
	endtask : transmitIP6Packet							// transmitIP6Packet

	task automatic captureIP4Packet;					//-------------------------------------------------------------
	output 	ip4_eth_packet	packet;						//
	output	bit				seen_startofframe;
	output	bit				seen_startofstripe;
	output	bit				seen_packet_raw;
	// Local Variable(s)								//-------------------------------------------------------------
			byteStream_t	byteStream;					//
	begin												// Main Function
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Enter " ), UVM_DEBUG )
		seen_startofframe 	= FALSE;					//
		seen_startofstripe	= FALSE;					//
		seen_packet_raw		= FALSE;					//
		passiveCaptureBytes ( byteStream, seen_startofframe, seen_startofstripe, seen_packet_raw );	// Capture the packet physically and turn into a bucket of bytes.
		packet = new ( );								// We must allocate memory for the packet before populating it.
		void'( packet.unpack ( byteStream ) );			// Pull data from the byte stream and store it in the object.
		byteStream.delete ( );							// Memory management.
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Exit  " ), UVM_DEBUG )
	end													//-------------------------------------------------------------
	endtask : captureIP4Packet							// captureIP4Packet
   
	task automatic captureIP6Packet;					//
	output	ip6_eth_packet	packet;						//
	output	bit				seen_startofframe;
	output	bit				seen_startofstripe;
	output	bit				seen_packet_raw;
	// Local Variable(s)								//-------------------------------------------------------------
			byteStream_t	byteStream;					//	
	begin												//
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Enter " ), UVM_DEBUG )
		seen_startofframe 	= FALSE;					//
		seen_startofstripe	= FALSE;					//
		seen_packet_raw		= FALSE;					//
		passiveCaptureBytes ( byteStream, seen_startofframe, seen_startofstripe, seen_packet_raw );			// Capture the packet physically and turn into a bucket of bytes.
		packet = new ( );								// We must allocate memory for the packet before populating it.
		void'( packet.unpack ( byteStream ) );			// Pull data from the byte stream and store it in the object.
		byteStream.delete ( );							// Memory management.
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Exit" ), UVM_DEBUG )
	end													//-------------------------------------------------------------
	endtask : captureIP6Packet							// captureIP6Packet
   
	task automatic transmitBytes;						// Transmit bytestream over Avalon Interface
	ref 	byteStream_t 	_byteStream;				// 
	input	bit [4:0]		_channel;					//
	// Local Variable(s)								//-------------------------------------------------------------
	byteStream_t 	byteStream;							// Local bytestream
	int				i			= 0;					// Iterator
	string			s			= "";					//
	begin												// Main Function
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Enter" ), UVM_DEBUG )
		valid			= INVALID;						//
		startofpacket	= FALSE;						//
		endofpacket		= FALSE;						//
		channel			= _channel;						// Copy the input chanell
		// We have to make a copy of the stream as this is a destructive transmit.	   
		foreach ( _byteStream[i] ) byteStream.push_front ( _byteStream[i] );	
		
		@ ( posedge clk );
		//         ____________ID____________  ___________________MESSAGE_______________________________   __VERBOSITY_LEVEL__
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "[byteStream.size] %0d", byteStream.size ( ) ), UVM_HIGH           )
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "[channel] %0d", 		channel 			), UVM_HIGH           )
		while ( byteStream.size ( ) > 0 ) begin 		// STILL_HAVE_bytes
			#100ps if ( ready === 1'b1 ) begin 			// BEGIN DOWNSTREAM_READY	
				if      ( ( byteStream.size ( ) <= QWORD_SIZE_B ) && i == 0 ) begin : START_OF_PACKET_END_OF_PACKET
					valid			= VALID;
					startofpacket	= TRUE;
					endofpacket		= TRUE;
					empty			= QWORD_SIZE_B - byteStream.size ( );
				end : START_OF_PACKET_END_OF_PACKET
				else if ( ( byteStream.size ( ) > QWORD_SIZE_B ) && i == 0 ) begin : START_OF_PACKET
					valid			= VALID;
					startofpacket 	= TRUE;
					endofpacket		= FALSE;
					empty			= 3'd0;
					channel			= _channel;					
				end : START_OF_PACKET
				else if ( byteStream.size ( ) > QWORD_SIZE_B ) begin : MIDDLE_OF_PACKET
					valid			= VALID;
					startofpacket	= FALSE;
					endofpacket		= FALSE;
					empty			= 3'd0;
				end : MIDDLE_OF_PACKET
				else begin : END_OF_PACKET
					valid			= VALID;
					startofpacket	= FALSE;
					endofpacket		= TRUE;
					empty			= QWORD_SIZE_B - byteStream.size ( );
				end : END_OF_PACKET

				if ( bigEndianessFlag ) begin
					data =
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 0*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 1*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 2*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 3*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 4*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 5*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 6*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 7*8 ) );
				end else begin
					data =
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 7*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 6*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 5*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 4*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 3*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 2*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 1*8 ) ) |
						( ( byteStream.size ( ) > 0 ? byteStream.pop_back ( ) : 8'd0 ) << ( 0*8 ) );
				end // else: !if( bigEndianessFlag )
				s = "";
				s = { s, $psprintf ( "%m"																	)};
				s = { s, $psprintf ( "[%05d:",			( ( ( i / QWORD_SIZE_B ) + 1 ) * QWORD_SIZE ) - 1	)};	// Bit End
				s = { s, $psprintf ( "%05d]",			( ( ( i / QWORD_SIZE_B ) + 0 ) * QWORD_SIZE ) - 0	)};	// Bit Start
				s = { s, $psprintf ( "[DAT 0x%016x]",	data												)};	// Data-Line
				s = { s, $psprintf ( "[SOP %1b]",		startofpacket										)};	// SOP Marker
				s = { s, $psprintf ( "[EOP %1b]",		endofpacket											)};	// EOP Marker
				s = { s, $psprintf ( "[EMPTY %1d]",		empty												)};	// Empty Count
				s = { s, $psprintf ( "[CHANNEL %02d]",	channel												)};	// Channel Number
				//         ____________ID____________  _MESSAGE__	__VERBOSITY_LEVEL__
				`uvm_info ( "AVALON_STREAM_INTERFACE", s,			UVM_FULL			)
				i = i + QWORD_SIZE_B;
			end											// END DOWNSTREAM_READY	
			else begin : DOWNSTREAM_NOT_READY			//
				valid			= INVALID;				//
				data			= 64'd0;				//
				startofpacket	= FALSE;				//
				endofpacket		= FALSE;				//
				empty			=  3'd0;				//
			end : DOWNSTREAM_NOT_READY					//
			@ ( posedge clk );							//
		end												// STILL_HAVE_bytes
		valid			= INVALID;						//
		data			= { QWORD_SIZE { 1'b0 } };		//
		startofpacket	= 1'b0;							//
		endofpacket		= 1'b0;							//
		empty			= 3'd0;							//
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Exit" ), UVM_DEBUG )
	end													//
	endtask : transmitBytes								//

	task automatic passiveCaptureBytes;					// Capture bytes from an Avalon Streaming interface
	output	byteStream_t	byteStream_data;			// The handle to a bytestream where data should be placed.
	output	bit				seen_startofframe;
	output	bit				seen_startofstripe;
	output	bit				seen_packet_raw;
	// Local Variable(s)								//-----------------------------------------------------------
			bit				processing_packet;			// Loop iterator check
			int				qword_counter;				// Loop iterator
			byte			in_byte;					// Temporary variable for capturing input.
			int				timeout_counter;			//
			string			s;							//
	begin												//-------------------------------------------------------------
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Enter" ), UVM_DEBUG )
		///////////////////////////////////////////////////////////////////////////////////////////////////////////////
		timeout_counter		= 32'd0;					// This is done to handle errant agents, i.e. bad RTL.
		processing_packet	= FALSE;					// Indicates if we need to do anything (capture) as the packet
		//												// is still incoming.
		qword_counter		= 32'd0;					// Essentially a counter for each valid data bus transction.

		seen_startofframe 	= FALSE;					//
		seen_startofstripe	= FALSE;					//
		seen_packet_raw		= FALSE;					//

		while (	ready !== 1'b1 || valid !== 1'b1 || startofpacket !== 1'b1 ) @ ( posedge clk );
	   
		processing_packet = TRUE;

		while ( ( processing_packet	==	TRUE			) && 
				( timeout_counter	!=	DEBUG_TIMEOUT	) ) begin
			if (( ready				=== TRUE			) && 
				( valid				=== VALID			) ) begin
				if	( startofpacket		===	TRUE ) begin
					seen_startofframe	= startofframe;	// Packet wide framing signal to indicate startofframe signal has been seen.
					seen_startofstripe  = startofstripe;// Packet wide framing signal to indicate this is the beginning of a stripe within the current frame.
					seen_packet_raw		= packet_raw;	// This frame has bpyassed the TICO Encoder.
					processing_packet	= TRUE;
				end
				else if	( endofpacket		===	TRUE ) processing_packet = FALSE;
				else if	( processing_packet	==	TRUE ) processing_packet = TRUE;

				if (( processing_packet == TRUE ) || ( endofpacket		=== TRUE )) begin
					s = "";
				   	s = { s, $psprintf ( "%m"																	) };
					s = { s, $psprintf ( "[%05d:",			( ( qword_counter + 32'd1 ) * QWORD_SIZE ) - 32'd1	) };
					s = { s, $psprintf ( "%05d]",			( ( qword_counter + 32'd0 ) * QWORD_SIZE ) - 32'd0	) };
					s = { s, $psprintf ( "[RDY %1b]",		ready												) };			
					s = { s, $psprintf ( "[VAL %1b]",		valid												) };			
					s = { s, $psprintf ( "[SOP %1b]",		startofpacket										) };
					s = { s, $psprintf ( "[EOP %1b]",		endofpacket											) };
					s = { s, $psprintf ( "[DAT 0x%016x]",	data[63:0]											) };			
					s = { s, $psprintf ( "[EMPTY %1d]",		empty[2:0]											) };
					s = { s, $psprintf ( "[CHANNEL %02d]",	channel[4:0]										) };
					`uvm_info  ( "AVALON_STREAM_INTERFACE", s, UVM_FULL )

					for ( int x = 0; x < QWORD_SIZE_B - empty; x = x + 1 ) begin
						in_byte = ( data >> ( ( QWORD_SIZE_B - x -1 ) * BYTE_SIZE ) ) & 8'hFF;
						byteStream_data.push_back ( in_byte );
					end

					qword_counter = qword_counter + 1;
				end // if ( processing_packet | endofpacket )
			end // if ( ready & valid )

			timeout_counter = timeout_counter + 1;
			@( posedge clk );
		end
		if ( timeout_counter == DEBUG_TIMEOUT )
			`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Error: Avalon Streaming Interface timed out." ), UVM_DEBUG )
		///////////////////////////////////////////////////////////////////////////////////////////////////////////////
		`uvm_info ( "AVALON_STREAM_INTERFACE", $psprintf ( "%m.Exit  " ), UVM_DEBUG )
	end
	endtask : passiveCaptureBytes

	// synthesis translate_on

endinterface : avalon_str_if

