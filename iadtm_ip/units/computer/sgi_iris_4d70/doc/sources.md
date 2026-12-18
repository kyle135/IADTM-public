# SGI IRIS 4D/70 Source Material

None of these files are stored in this repository. The user supplied them on 2026-12-16;
the tools take their paths as arguments.

## CPU PROM

The IP4 has four 64 KB EPROMs, one per byte lane of the 32-bit bus. The flat images are the
CPU's view at `0x1FC0_0000` (256 KB): byte 4n comes from `070-0093`, 4n+1 from `070-0094`,
4n+2 from `070-0095` and 4n+3 from `070-0096`. MAME loads the same chips the same way
(`ROM_SKIP(3)`), and its CRC-32s match the -009 chips and `070-0096-010` below.

| File | Bytes | CRC-32 | SHA-256 | What it is |
| --- | --- | --- | --- | --- |
| `ip4prom.070-009x-008.bin` | 262,144 | `c55f21c8` | `7b58a73092329bfb56877e974d8b3238dbd9b91357563b718de1bcea4492ebd0` | Rev -008 flat image: `Version 4D1-2.1 PROM IP4 OPT Tue Nov 10 04:06:24 PST 1987 SGI`. Supplied 2026-12-17, from the IP4 folder of the nekochan PROM archive. Its lane 1 equals `070-0094-008` below. |
| `ip4prom.070-009x-009.bin` | 262,144 | `f2558b1b` | `4f1e502e8ec8c9258859757a176e0050c02ffef3288b4409aa70f89ac0dd8819` | Rev -009 flat image: `Version 4D1-3.0 PROM IP4 Mon Jan  4 20:29:51 PST 1988 SGI`. Equal to the four -009 chips below, interleaved. |
| `ip4prom.070-009x-010.bin` | 262,144 | `1c06752a` | `1610ddb9400e30c56f77f2596ae0a1bfa44cd1be6888d52d4a5e33824f6feb3e` | Rev -010 flat image: `Version 4D1-3.1 PROM IP4 OPT Thu Dec  8 16:12:10 PST 1988 SGI`. |
| `070-0093-009.BIN` | 65,536 | `261b0a4c` | `e6defed911399546dab2ed30685edfdb1c2699b5045d81904b839abb406b9530` | Rev -009, bits 31-24. |
| `070-0094-009.BIN` | 65,536 | `8c05f591` | `b11c944b54eb2e6d3c9739db1e1f57825d5876cb10ea95f75269ea337588b52b` | Rev -009, bits 23-16. |
| `070-0095-009.BIN` | 65,536 | `2dacfcb7` | `ae00050eebfdc2e6aefeff72958f31f75ea3cff51b68cc346d8da614e94d6835` | Rev -009, bits 15-8. |
| `070-0096-009.BIN` | 65,536 | `72dd0246` | `c5fe2369e756128af888d08070a42e3d325edb938f8c6ec63467f0262c3fc9b0` | Rev -009, bits 7-0. |
| `070-0096-010.BIN` | 65,536 | `eaa2bdc3` | `5a94ec1a5ec77e89ea8973242111c9c9a1424121bdac22677c3f5eb20d71bbe1` | Rev -010, bits 7-0: lane 3 of the -010 flat image. The -010 chips for the other lanes are not in hand as separate files. |
| `070-0094-008.BIN` | 65,536 | `b3506086` | `3909429932f1f481e88cf6732216bd1a44e33cc098b0675df0e6cb3ccddf78a9` | Rev -008, bits 23-16: lane 1 of the -008 flat image. The other -008 chips are not in hand as separate files. |

The Downloads folder also held byte-identical copies `070-0093-009 (1).BIN` and
`070-0096-010 (1).BIN`.

## CMC Ethernet Board

| File | Bytes | CRC-32 | SHA-256 |
| --- | --- | --- | --- |
| `070-0131-002S.bin` | 8,192 | `d4439fb9` | `4d31294c769555705abf08a54609a0308794dd6b233ec0a90838d0fc5c75a3ad` |
| `070-0132-002S.bin` | 8,192 | `3ea05f63` | `e139053d106b7f99ec111aa8575e104520a3f8cb6ff8a5d156d60e9e44efac48` |

Both carry `Copyright (c) 1984 Communication Machinery Corporation`. They are the two byte
lanes of a 68000 program: with `0132` as the even (high) bytes, the reset vectors are
SSP `0x00F1_FFFC` and PC `0x00F8_1126`. This is probably the VME Ethernet board the IP4
PROM calls the "SGI ethernet controller"; that is not confirmed yet.
