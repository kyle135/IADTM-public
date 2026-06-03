# EP4CE6 SDRAM Boot Monitor Protocol

After reset, boot ROM stage-1 copies stage-2 monitor into SDRAM and jumps to 0x0000_0000.

The monitor prints:
- `IADTM BIOS\r\n`
- `P` on SDRAM self-test pass, `F` on fail (halts in fail loop)

UART framing: 8N1 at the configured APB UART default baud (9600).

All multibyte values are little-endian on the wire.

## Commands

- `R` (0x52): read word (peek)
  - Host sends: `R` + 4-byte address
  - Target replies: 4-byte word read from address

- `W` (0x57): write word (poke)
  - Host sends: `W` + 4-byte address + 4-byte value
  - Target replies: `K` (0x4B)

- `J` (0x4A): jump
  - Host sends: `J` + 4-byte address
  - Target executes `jr address`

- `L` (0x4C): block load
  - Host sends: `L` + 4-byte word_count + 4-byte destination_address
  - Then sends `word_count` words (4 bytes each)
  - Target stores words sequentially at destination and replies `K` (0x4B)

Unknown command replies with `?` (0x3F).
