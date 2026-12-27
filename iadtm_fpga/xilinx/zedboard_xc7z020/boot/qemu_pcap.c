/* Author: Kyle D. Gilsdorf
 * For make qemu_check only, never in the board's loader: stands in for the FSBL's
 * PcapLoadPartition() (linker option --wrap). QEMU's PCAP has no PL behind it, so it never
 * reports the PL powered or configured. This prints what the PCAP would have been given.
 */
#include "xil_printf.h"
#include "xstatus.h"

u32 __wrap_PcapLoadPartition(u32 *source, u32 *destination, u32 source_words,
		u32 destination_words, u32 secure)
{
	(void)destination;
	(void)destination_words;
	xil_printf("QEMU PCAP: source 0x%08x, words 0x%08x, secure %d\r\n",
			(unsigned)source, (unsigned)source_words, (int)secure);
	return XST_SUCCESS;
}
