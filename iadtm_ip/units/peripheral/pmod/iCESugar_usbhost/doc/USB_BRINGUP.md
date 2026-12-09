# Bringing Up an Interface: How We Got a USB Controller Talking

On 2026-12-08 a USB game controller plugged into the ZedBoard made one LED flicker and
did nothing else. The next afternoon it was answering 125 times a second with no errors.
The fix was four lines in the pin file. Finding out *which* four lines is the interesting
part, and the way we found it works for any interface: SPI, I2C, a UART, an SD card,
Ethernet.

This is the whole story, wrong turns included, with the recordings we made on the board.

**Contents:**
[1. The short version](#1-the-short-version) ·
[2. The ladder](#2-the-ladder) ·
[3. Just enough USB](#3-just-enough-usb) ·
[4. The hunt](#4-the-hunt) ·
[5. The recorder](#5-the-recorder) ·
[6. Read a packet by hand](#6-read-a-packet-by-hand) ·
[7. The fix](#7-the-fix) ·
[8. The last rung: what the bytes mean](#8-the-last-rung-what-the-bytes-mean) ·
[9. Your own bring-up](#9-your-own-bring-up) ·
[10. Try it yourself](#10-try-it-yourself)

## 1. The short version

- **What we saw:** the "device connected" LED flickered, and the controller never worked.
- **What was wrong:** D+ and D−, the two USB data wires, were exchanged in
  [`usbhost_zedboard.xdc`](../syn/usbhost_zedboard.xdc).
- **Why it was hard to see:** exchanging the wires doesn't make USB look broken. It makes
  a slow device look like a fast one. The host then spoke perfect USB, eight times too
  fast, to a controller that couldn't follow it.
- **What cracked it:** a recorder inside the FPGA that showed the actual wires. Three
  theories built on LED readings were wrong. The first full recording narrowed it to one
  likely cause, and two experiments confirmed it.

If you remember one thing: **stop guessing from symptoms and look at the wires.**

## 2. The ladder

Every interface is a stack of layers, and each one works only if everything under it
works. When something fails, find the **lowest** broken rung. Anything you see above that
rung is a side effect.

![The layers of an interface, and where this bring-up was stuck](media/01_ladder.svg)

Our symptom was on rung 4: no answer. The fault was on rung 1. Between them, rung 3 was
perfect, which is why reading the packet code again would never have found it.

## 3. Just enough USB

Four facts are enough to follow the rest.

**Two wires, three states.** D+ and D− normally sit at opposite levels. One way round is
called **J**, which is also the resting state. The other way round is **K**. Both low is
**SE0**, which means "end of packet", or "reset" if it lasts. With nothing plugged in,
both wires are also low.

**One resistor announces the speed.** A device pulls one wire up to 3.3 V as soon as it
has power. D+ means full speed (12 Mbit/s). D− means low speed (1.5 Mbit/s), which is
common for mice and simple game pads. The host reads that level before anyone sends
anything.

![How the pull-up resistor signals speed and how exchanged wires change it](media/03_pullup.svg)

The right-hand case is our bug. Follow the orange wire: the controller pulls up D−, but
the host finds that level on the pin it calls D+. J for low speed is "D− high", and after
the exchange that looks exactly like J for full speed. So the polarity even works out.
Only the speed is wrong.

**The host always speaks first.** A device never sends anything unless it's asked. So a
silent device tells you one of two things: it didn't hear the question, or it didn't
understand it.

**The first conversation is fixed.** It's called *enumeration*. The host resets the
device, asks "what are you?", gives it an address, asks for its full description, and
switches it on. After that the host polls it: "any news?", every few milliseconds, for as
long as it's plugged in.

## 4. The hunt

### Step 1: the LED flickers

LD0 means "a device is attached". It flickered quickly. That already told us a lot: the
module had power, the controller had power, and its pull-up was reaching the FPGA. It also
told us the host was giving up and starting again. The error counter agreed, stuck at its
maximum of 255.

Here is that flicker as we recorded it later. The host waits, resets the device, asks
eight times, gives up and starts over:

![State of the host during five failed attempts](media/04_retry_loop.svg)

> **Lesson:** a flickering light is data. Work out which loop in the design has that
> period before you change anything.

### Step 2: three theories, all wrong

Working only from LEDs, Claude made three claims that the recordings later overturned:

| The claim | Why it seemed right | What was actually true |
|---|---|---|
| "The pin table is nonsense: pins 11 and 12 are ground and power." | True for a standard Pmod's numbering. | This module numbers its second row backwards. Pins 11 and 12 really are data. |
| "The data wires must be on other pins." | One LED stayed on wherever the controller was plugged in. | The four pins were the right ones. Two pairs were exchanged. |
| "A snapshot shows it's a low-speed device." | A `1` in a row of unlabelled numbers. | That `1` was the "host is driving" column. The speed column said `0`. |

The third one is the most useful to learn from. It happened to be the right conclusion,
reached from a misread number. It then made the next recording look like a contradiction:
had the controller changed speed? It hadn't. The tool at fault was our own printout, so
the decoder now finds every column **by name**.

> **Lesson:** a theory you haven't tested is a question. Write down what you would expect
> to see if it's true, then go and look.

### Step 3: split the problem

One plain test did hold up. In the top socket LD0 flickered. In the bottom socket the same
LED stayed off. So the top socket really was wired to the port we were watching, and the
fault was inside that pair of wires or above it.

We also checked the host's checksum arithmetic against packets with known answers from
outside this project. The simulation had passed, but the simulated controller was written
from the same understanding of USB as the host. If both had shared a mistake, they would
have agreed with each other happily.

> **Lesson:** a simulation proves the design matches your model. It can't tell you the
> model matches the world, and it knows nothing about your pins.

### Step 4: look at the wires

This is the moment that changed everything. The host asks its question and lets go of the
wires:

![Captured SETUP transaction with no reply](media/05_silence.svg)

Decoded, it reads:

```
host  SETUP  2d 00 10                              "Device 0, a request is coming"
host  DATA0  c3 80 06 00 01 00 00 08 00 eb 94      "Send the first 8 bytes of who you are"
             (nothing)
```

Every byte is right, and so are the checksums. The controller was asked 168 times in three
seconds and never replied. No garbled answer and no refusal, just silence.

Now the clues fit together:

- It has power, because its pull-up is there.
- It hears *something*, because we're driving its wires.
- It understands *nothing*, because it doesn't even complain.
- The host thinks it's full speed, but simple controllers are usually low speed.

A wrong speed explains all four. And the speed comes from one thing only: which of the two
wires is pulled up.

> **Lesson:** "no answer" and "wrong answer" are different faults. A wrong answer means
> you were understood, so look higher on the ladder. Silence means look lower.

### Step 5: the experiment that settles it

We could have edited the pin file and hoped. Instead we made the design exchange D+ and D−
after every failed attempt, and recorded again. If the theory was right, the first attempt
would fail and the second would succeed.

It did exactly that. Eight failures, one exchange, then this:

![Captured IN transaction with the controller replying](media/08_answer.svg)

The orange part is the controller's own voice. 190 replies in that recording, and every
one passed its checksum.

> **Lesson:** design the experiment so both outcomes teach you something. If the exchange
> had failed too, the wires would have been cleared and we'd have moved up a rung.

### Step 6: check whether you fooled yourself

That experiment had a hole in it, and we only saw it later. We corrected the pin file, then
recorded the controller being unplugged and plugged back in:

![The controller being plugged in and enumerated](media/09_hello.svg)

Look at 140 ms. The wires are right, the speed is right, the question is perfect, and the
controller **still** ignores it eight times. It had only had power for a seventh of a second
and was still waking up. The host gave up, started over, and got its answer at 288 ms.

So "fail once, exchange the wires, succeed" could have happened with the exchange doing
nothing at all. The second try might have worked simply because it was the second try. What
really proves the fix is the comparison across all the recordings:

| Wiring | What we recorded |
|---|---|
| Original | 168 questions over 3 seconds, about 20 fresh starts, no reply |
| Corrected, controller already powered | No failed transfers |
| Corrected, controller just plugged in | One failed start, then every poll answered |

A waking controller explains one failed start. It can't explain twenty in a row.

> **Lesson:** when a fix works, ask what else changed at the same moment. "It worked the
> second time" and "it worked because of the change" look identical until you test them
> apart. And always let a device fail once: a host without the retry loop would have
> declared this controller dead.

## 5. The recorder

An oscilloscope shows wires. An **ILA** (Integrated Logic Analyzer) does the same from
inside the FPGA: it copies signals into the chip's spare memory, and you read them out over
the programming cable. It costs nothing and needs no probes, and it can also see
signals that never leave the chip.

The catch is memory. Recording every clock tick, ours covered 0.68 ms. The flicker repeats
every 148 ms, so that window could never show a whole attempt. The fix is to store a sample
only when something **changes**, along with the time:

![Fixed-rate versus change-only recording](media/06_recorder.svg)

In the HDL that takes very little:

```systemverilog
r_dbg_line <= r_dbg_line_s;                 // The signals you care about
r_dbg_chg  <= (w_dbg_new != w_dbg_old);     // 1 on the ticks where something changed
r_dbg_t    <= r_dbg_t + 32'd1;              // When it happened
```

`r_dbg_chg` is then the recorder's *storage qualifier*: "keep this sample only if this bit
is 1". See `DEBUG_TAPS` in [`usbhost_zedboard.sv`](../hdl/usbhost_zedboard.sv) and
[`usbhost_zedboard_debug.tcl`](../syn/usbhost_zedboard_debug.tcl).

Two habits make a recording worth much more:

- **Record your own state next to the wires.** We stored what the host *thought* was
  happening beside what the wires were *doing*. Most bugs live in the gap between those.
- **Record who is driving.** On a shared wire, a level means nothing until you know which
  end put it there. That's the blue and orange in these pictures.

## 6. Read a packet by hand

Do this once and a waveform stops being noise. This is the smallest packet there is, the
host saying "got it":

![Decoding a captured ACK packet by hand](media/07_by_hand.svg)

A few things worth noticing:

- **"Same means 1, changed means 0"** is called NRZI. The sync pattern is seven changes in a
  row and then a hold. Those regular edges are how the receiver finds the timing, because
  USB has no clock wire.
- **A long run of 1s would have no edges at all**, and the receiver would drift. So after
  six 1s the sender slips in an extra 0, which the receiver throws away. That's *bit
  stuffing*.
- **The lowest bit goes first**, so you read each byte backwards.
- **The packet's name is sent twice**, the second time inverted. One damaged bit and they no
  longer match.

[`usb_ila_decode.py`](../sw/usb_ila_decode.py) does these same steps in about 30 lines.

## 7. The fix

Four pins in [`usbhost_zedboard.xdc`](../syn/usbhost_zedboard.xdc):

| Pin | Before | After |
|---|---|---|
| JC1 | USB-2 D− | USB-2 D+ |
| JC2 | USB-1 D− | USB-1 D+ |
| JC7 | USB-2 D+ | USB-2 D− |
| JC8 | USB-1 D+ | USB-1 D− |

| Top socket | Before | After |
|---|---|---|
| Speed the host sees | full (wrong) | low |
| Failed transfers | 255, the counter's limit | 0, or 8 while a freshly plugged-in controller wakes up |
| Replies | 0 of 168 | every poll answered |

The bottom socket, with the same correction, sets the controller up and reports its buttons.

### Why the pin file was wrong

The pin file followed the maker's schematic correctly. But on that schematic each socket's
D+ sits directly **across the header** from its own D−:

![Expected and measured positions of the USB signals on the Pmod header](media/02_row_flip.svg)

If the module's two rows land the opposite way round from what we assumed, every pair is
exchanged at once. Ground and 3.3 V sit across from themselves, so power doesn't notice.

**What we know and what we don't:** both sockets are measured. We corrected the bottom one on
the strength of this theory alone, before testing it, and it worked the first time we tried.
That's good evidence for a mirrored header, because a theory that predicts something new is
worth more than one that only explains what you've already seen. We still haven't traced the
copper with a meter, so it remains the likely explanation, not a proven one.

**Other modules to check:** this maker numbers its other Pmods the same way.
[`iCESugar_vga`](../../iCESugar_vga/README.md) hasn't been checked on the board yet, and a
mirrored header there would exchange red with blue.
[`iCESugar_ethernet`](../../iCESugar_ethernet/README.md) already needed its receive pair
exchanged. That was put down to the PC at the time, and it may be this same effect.

### The warning we already had

The README for this unit said, before any of this: *if a device shows up as the wrong
speed or never enumerates while the other socket works, its D+/D− pair is probably
swapped.* That was nearly our exact fault. We passed over it because it described one bad
socket next to a good one, and both of ours were exchanged.

## 8. The last rung: what the bytes mean

With the conversation working, one rung is left. The controller sends eight bytes every
8 ms, and somewhere in them are twelve buttons. USB has a formal way to find out: the
device carries a *report descriptor*, 98 bytes long on this one, that spells out every bit.
Our host doesn't read it. For a single controller there's an easier way: **press one button
at a time and see what changes.**

![Which report bits carry which controller buttons](media/10_button_map.svg)

| Press | Byte | Value | | Press | Byte | Value |
|---|---|---|---|---|---|---|
| Up | 1 | `00` | | Y | 5 | `80` |
| Down | 1 | `FF` | | X | 5 | `10` |
| Left | 0 | `00` | | L | 6 | `01` |
| Right | 0 | `FF` | | R | 6 | `02` |
| B | 5 | `40` | | Select | 6 | `10` |
| A | 5 | `20` | | Start | 6 | `20` |

Four things this shows:

- **The direction pad pretends to be a joystick.** The chip inside was made for analog
  sticks, so a digital pad reports only the two ends and the middle. To turn it back into
  buttons, test the top two bits: `00` is one way, `11` is the other, and `01` is resting.
- **Resting isn't zero.** A console that treated `7F` as "pressed" would walk forever.
  Always record the idle value before pressing anything.
- **Two directions at once is normal.** One press in our log reads `00 FF`: the thumb was
  on left and down together.
- **The order matters.** The log has no button names in it, only changes. The names come
  from having agreed on an order first: Up, Down, Left, Right, B, A, Y, X, L, R, Select,
  Start.

**One press went missing.** The first log held eleven presses, not twelve. The logger looks
about three times a second, so a quick tap can fall between two looks. The missing one was a
face button, and `10` was the only bit left over, so X was the obvious guess. But if the
missing press had been a different face button, B, A and Y would all have shifted with it.
One slow press of X settled it: `10`.

> **Lesson:** count what you sent and count what arrived. If the two numbers differ, test the
> gap. Don't quietly fill it with the answer you expected.

## 9. Your own bring-up

### The method

1. **Say what should happen**, in order, on the wires. If you can't write it down, read the
   protocol first.
2. **Check idle before anything moves.** Power, ground, clock, reset, and the resting level
   of every wire. This is where our answer was.
3. **Send the smallest thing that earns a reply.** An ID register, a "what are you?".
4. **Look at the wires, both directions.** Is your half correct? Is there another half?
5. **Find the lowest broken rung**, and ignore everything above it.
6. **One theory, one experiment.** Choose one where either result teaches you something.
7. **Prove the fix, then write it down.** Count errors before and after. "It seems to work"
   isn't a measurement.

### First things to look at

| Interface | Idle should be | Smallest useful test | The classic mistakes |
|---|---|---|---|
| UART | TX and RX high | Connect TX to RX and echo a byte | TX wired to TX; wrong baud rate |
| SPI | CS high, clock at its resting level | Read a chip's ID register | Wrong clock mode; MISO and MOSI exchanged; CS released too early |
| I2C | both wires high | Send an address, look for the acknowledge | No pull-up resistors; address off by one bit |
| SD card (SPI mode) | CS high, data high | CMD0, expect `01` back | Missing the 74 warm-up clocks; too fast at first |
| USB | one wire pulled up | "What are you?" (GET_DESCRIPTOR) | D+ and D− exchanged; no pull-downs |
| Ethernet (10BASE-T) | quiet, with link pulses | Look for the preamble | One pair reversed; transmit and receive exchanged |

### What the symptom is telling you

| You see | Look at |
|---|---|
| Nothing moves at all | Power, reset, clock, the wrong pin |
| You send, and get silence | Speed, polarity, address, pin order, or the device isn't awake yet |
| An answer, but garbage | Sampling point, clock mode, bit order, speed slightly off |
| It works, then fails now and then | Timing margin, a signal crossing clocks, weak power, long wires |
| It works in simulation only | Pins, voltages, pull-ups, or a model that shares your mistake |
| It's right, but means the wrong thing | Byte order, bit numbering, the table in the datasheet |

## 10. Try it yourself

**Record your own.** From `iadtm_ip/units/peripheral/pmod/iCESugar_usbhost`, with Vivado
on your `PATH`:

```bash
make xilinx_bit ILA=1        # build with the recorder inside (a few minutes)
make xilinx_program          # load it

# Wait for port 1 to start a bus reset, then record. Run it, then plug the device in.
vivado -mode batch -source ../../../../tools/run_xilinx_ila.tcl -tclargs \
    .xilinx_impl/usbhost_zedboard/usbhost_zedboard.ltx xc7z020clg484-1 \
    $PWD/plugin.csv 5 10 r_dbg_chg "r_dbg_state1=eq6'b01XXXX"

python3 sw/usb_ila_decode.py plugin.csv 60
```

**Then try these.** The answers are folded underneath.

1. The host polls with `IN 69 81 58`. After the packet name come 7 bits of address, 4 bits of
   endpoint and 5 bits of checksum, lowest bit first. Which device and endpoint is it asking?

   <details><summary>Answer</summary>

   Device 1, endpoint 1. The low seven bits of `0x81` are 1. Its top bit is the lowest bit of
   the endpoint, and the next three come from the bottom of `0x58`, which are all 0.
   </details>

2. The LED's period was 148 ms. Show where each millisecond goes.

   <details><summary>Answer</summary>

   100 ms waiting for a steady pull-up, 20 ms of reset, 20 ms settling, and 8 tries at one per
   millisecond.
   </details>

3. Suppose the controller had answered with `STALL` each time. Which rungs would that clear?

   <details><summary>Answer</summary>

   Rungs 0 to 3. It heard you, understood the packet and replied correctly. You'd be looking at
   rung 4: you asked for something it doesn't support, or asked at the wrong time.
   </details>

4. Plug in a **full-speed** device while the wires are exchanged. What does the host see?

   <details><summary>Answer</summary>

   A low-speed device. The host now talks eight times too slowly, and gets the same silence.
   </details>

**A good next project:** exchange the two wires on purpose, rebuild, and find the fault again
using only the recorder. It's much easier to learn what a broken interface looks like when
you already know what you broke.
