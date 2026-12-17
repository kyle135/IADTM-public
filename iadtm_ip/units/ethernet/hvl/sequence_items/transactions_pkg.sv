// Author: Kyle D. Gilsdorf
package transactions_pkg;
   import uvm_pkg::*;
   `include "uvm_macros.svh"
   `include "rtl_common.vh"
   `include "sim_common.vh"
   
   `include "src/udp_packet.sv"
   `include "src/ip4_tcp_packet.sv"
   `include "src/ip4_eth_packet.sv"
   `include "src/ip6_tcp_packet.sv"
   `include "src/ip6_eth_packet.sv"

	//
	function automatic string hexDumpIP6PacketToString;	//
	input	ip6_eth_packet	packet;						//
	// Local Variable(s)								//------------------------------
			string			s = "s";					//
			byteStream_t	byteStream;					//
	begin												//------------------------------
		void'( packet.pack ( byteStream ) );			//
		s = hexDumpBytesToString ( byteStream );		//
		return s;										//
	end													//
	endfunction : hexDumpIP6PacketToString				//

	//
	function automatic string hexDumpIP4PacketToString;	//
	input	ip4_eth_packet	packet;						//
	// Local Variable(s)								//------------------------------
			string			s = "s";					//
			byteStream_t	byteStream;					//
	begin												//------------------------------
		void'( packet.pack ( byteStream ) );			//
		s = hexDumpBytesToString ( byteStream );		//
		return s;										//
	end													//
	endfunction : hexDumpIP4PacketToString				//


	//
	function automatic string hexDumpBytesToString;		//
	ref byteStream_t	byteStream;						//
	// Local Variable(s)								//------------------------------
	string				s;								// Our string to 
	begin												//
		s = "";											// Set the string to NULL
		// Header information to explain the data that follows.
		s = { s, $psprintf ( "\n------ Wireshark HEX Dump Format (%05d Bytes) -------", byteStream.size ( ) ) };
		s = { s, $psprintf ( "\n      00 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15" ) };
				
		for ( int i = 0; i < byteStream.size ( ); i = i + 1 ) begin
			if ( ( i % OWORD_SIZE_B ) == 0 ) begin
				s = { s, $psprintf ( "\n%04x ", i ) };
			end
			s = { s, $psprintf ( "%02x ", byteStream[i] ) };				
		end
		return { s, $psprintf ( "\n" ) };
	end
	endfunction : hexDumpBytesToString
	//	
	function automatic void hexDumpBytes;			//
	ref		byteStream_t	byteStream;				//
	// Local Variable(s)							//------------------------------
	string					s = "";					// Our string to 		
	begin											//
		// Header information to explain the data that follows.
		`uvm_info ( "hexDumpBytes", $psprintf ( "------ Wireshark HEX Dump Format (%05d Bytes) -------", byteStream.size () ), UVM_MEDIUM )
		`uvm_info ( "hexDumpBytes", $psprintf ( "      00 01 02 03 04 05 06 07 08 09 10 11 12 13 14 15"                     ), UVM_MEDIUM )

		for ( int i = 0; i < byteStream.size ( ); i = i + OWORD_SIZE_B ) begin			
			for ( int j = 0; j < ( QWORD_SIZE_B * 2 ); j = j + 1 ) begin
				s = $psprintf ( "%s %02x", s, byteStream[i+j] );
			end

			if ( ( i % OWORD_SIZE_B ) == 0 ) begin
				`uvm_info ( "hexDumpBytes", $psprintf ( "%04x %s", i, s ), UVM_INFO )
				s = "";
			end
		end
	end
	endfunction : hexDumpBytes				//

endpackage : transactions_pkg
