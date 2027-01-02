# Saturn CD block: the commands in CR1-CR4

For Gate 10 steps 5-7 ([`SS_GATE10.md`](SS_GATE10.md)). Author: Kyle D. Gilsdorf, 2026-12-27.

Sega's manuals (ST-38-R1, ST-162) describe the functions and what they mean, not how a command is packed. The packing below
was read, with the user's permission of 2026-12-27, from the CD routines of the user's US BIOS 1.01a. Only the formats are
written down here; no code of the BIOS is in the repository. Which function a command is follows from its parameters and the
manuals' lists. Nothing here has been compared with a console yet.

## Registers and bytes

The registers are 16 bits wide, at H'2589_0000 (uncached) plus: HIRQ H'08, HIRQ mask H'0C, CR1 H'18, CR2 H'1C, CR3 H'20,
CR4 H'24. The data port is read 16 bits at a time at H'2589_8000.

A command and its response are eight bytes: B0 B1 = CR1, B2 B3 = CR2, B4 B5 = CR3, B6 B7 = CR4, the high byte first. B0 is
the command, and in every response the status. Numbers over several bytes have the high byte first. "-" is 0 in a command.

## How the BIOS gives a command

1. CMOK must be set in HIRQ; else the BIOS doesn't start one.
2. It clears CMOK, and with it the cause that the command will set at its end (the last column below).
3. It writes CR1, CR2, CR3, CR4 in this order, waits for CMOK, and reads CR1-CR4.
4. Status H'FF is REJECT; status bit 7 is WAIT.
5. Between commands it reads CR1-CR4 as the periodic report: twice, until both are equal. Only one with status bit 5 set
   counts. The low four bits are the drive's state.

Before a transfer it waits for DRDY; if EHST comes with CMOK and without DRDY, a sector transfer could not start. After it
comes command 06, and DRDY is cleared.

## Positions (three bytes)

| Kind | Bytes |
| --- | --- |
| Default | 00 00 00 |
| FAD (for a range's end: the number of sectors) | the 24-bit number with bit 23 set |
| Track | 00, track, index |
| No change | FF FF FF |

## Commands

Report: B1 flags and repeat count, B2 control/ADR, B3 track, B4 index, B5-B7 FAD. Where "Response" is empty the BIOS uses
only the status.

| B0 | Function | Command | Response | Cause cleared before |
| --- | --- | --- | --- | --- |
| 00 | Status | | the report | |
| 01 | Hardware information | | B2 flags, B3 version, B5 MPEG version, B6 drive version, B7 revision | |
| 02 | TOC | | B1-B3 words to transfer; then the data | |
| 03 | Session information | B1 session, 0 for all | 0: B4 how many; n: B4 its first track, B5-B7 its start, counted from FAD 150 (the BIOS plays from the start + 150) | |
| 04 | Initialise | B1 flags, B2-B3 standby time, B6 ECC, B7 retries | | ESEL with a soft reset (B1 bits 7 and 0 = 0 and 1) |
| 05 | Open the tray | | | |
| 06 | End of a transfer | | B1-B3 words transferred | |
| 10 | Play | B1-B3 start, B4 mode, B5-B7 end | | |
| 11 | Seek | B1-B3 position | | |
| 12 | Scan | B1 direction | | |
| 30 | Connect the CD device | B4 filter | | ESEL |
| 31 | Its connection | | B4 filter | |
| 32 | Last buffer written | | B4 partition | |
| 40 | Filter's range | B1-B3 FAD, B4 filter, B5-B7 sectors | | ESEL |
| 41 | the same, read | B4 filter | B1-B3 FAD, B5-B7 sectors | |
| 42 | Filter's subheader conditions | B1 channel, B2 submode mask, B3 coding mask, B4 filter, B5 file, B6 submode value, B7 coding value | | ESEL |
| 43 | the same, read | B4 filter | as command 42, without B4 | |
| 44 | Filter's mode | B1 mode, B4 filter | | ESEL |
| 45 | the same, read | B4 filter | B1 mode | |
| 46 | Filter's connections | B1 which, B2 true, B3 false, B4 filter | | ESEL |
| 47 | the same, read | B4 filter | B2 true, B3 false | |
| 48 | Reset selectors | B1 flags, B4 selector | | ESEL |
| 50 | Buffer sizes | | B2-B3 free sectors, B4 selectors, B6-B7 sectors in all | |
| 51 | Sectors in a partition | B4 partition | B6-B7 sectors | |
| 52 | Calculate the data size | B2-B3 position, B4 partition, B6-B7 sectors | | ESEL |
| 53 | The size calculated (after ESEL) | | B1-B3 words | |
| 54 | Sector information | B2-B3 position, B4 partition | B1-B3 FAD, B4 file, B5 channel, B6 submode, B7 coding | |
| 55 | Search for a FAD | B2-B3 position, B4 partition, B5-B7 FAD | | ESEL |
| 56 | Its result (after ESEL) | | B2-B3 position, B4 partition, B5-B7 FAD | |
| 60 | Sector lengths | B1 get, B2 put | | ESEL |
| 61 | Get sectors | B2-B3 position, B4 partition, B6-B7 sectors | | EHST |
| 62 | Delete sectors | as 61 | | EHST |
| 63 | Get and delete | as 61 | | EHST |
| 64 | Put sectors | B4 filter, B6-B7 sectors | | EHST |
| 65 | Copy sectors | B1 to filter, B2-B3 position, B4 from partition, B6-B7 sectors | | ECPY |
| 66 | Move sectors | as 65 | | ECPY |
| 67 | Error of copy or move | | B1 | |
| 70 | Change directory | B4 filter, B5-B7 file | | EFLS |
| 71 | Read directory | as 70 | | EFLS |
| 72 | File scope | | B2-B3 files, B4 the directory's end is held, B5-B7 first file | |
| 73 | File information | B5-B7 file | B1-B3 words to transfer; then the data | |
| 74 | Read a file | B1-B3 offset, B4 filter, B5-B7 file | | EFLS |
| 75 | Stop a file command | | | EFLS |
| 90-99, E2 | MPEG card | not wanted | | |
| E0 | Check the disc | B3 0 for the disc, 1 for the MPEG card; B4 | | EFLS (MPEG card: bit 11) |
| E1 | Its result | B3 as in E0 | B2-B3 result: 4 for a disc that passes; B6-B7, for the MPEG card only | |

## Open

- Command 20, the subcode, is not in this library; the manuals describe the function. Its format is VERIFY: ours (step 5) is the
  TOC's, B1 0 for Q, which has 5 words, and 1 for R-W.
- Which status bit says that a transfer waits to be ended: ours is bit 6 (VERIFY).
- E0's B4, and what E1 answers for a disc that is not a Saturn's, other than "not 4".
- What the response has in the bytes the BIOS doesn't look at. Our firmware gives the report there where the manual says a
  function returns the status, else 0 (VERIFY).
