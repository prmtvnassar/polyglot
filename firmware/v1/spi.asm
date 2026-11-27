; SPI controller, mode 0 (clock idles low; both sides sample on the rising edge), highest bit first,
; sending and receiving at the same time. Select stays low for the whole transfer, so multi-byte
; commands work (read ID, read flash: "9F 00 00 00").
;
; Speed: one bit = 4 ticks, SCK = 60 MHz / div / 4.  .div 1 -> 15 MHz (v0: 3.75 MHz).
;
; Host sends: the number of bytes in the transfer (1-255), then the bytes. Gets back one byte
; for every byte sent.
;
; New in v1:
;   .side sck 0      every instruction also sets SCK, in the same tick. The clock costs no instructions.
;   pull y           the host says how many bytes the transfer has, instead of one select pulse per byte.
;
; Why the receive looks one bit late: on the chip a pin change reaches the engine 3 clocks later
; (pin cleaning). At 4 ticks per bit, "in" therefore reads what MISO showed at the end of the previous
; bit's high half: the previous bit, safely settled. So each pass reads the bit before, the first pass
; reads a spare copy of bit 7 (it falls off the top of the 8-bit ISR), and one more "in" after the
; loop collects bit 0. If a board needs more settling time, this is the knob: add a tick before that
; last "in" and to the clock's high half.
.div 1
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3

        set cs, 1       side 0          ; idle: not selected, clock low
start:  pull y          side 0          ; host: bytes in this transfer
        jmp y--, go     side 0          ; one less, so the loop below runs exactly that many times
go:     set cs, 0       side 0          ; select the peripheral: it puts bit 7 of its answer on MISO
        ld x, 7         side 0
byte:   pull            side 0          ; the byte to send -> OSR (stalls with SCK low: SPI allows pauses)
bit:    out mosi, msb   side 0 [1]      ; SCK low for 2 ticks: put our next bit on MOSI
        in miso, msb    side 1          ; SCK rises: the peripheral samples MOSI. We read MISO (the bit before)
        jmp x--, bit    side 1          ; SCK high for 2 ticks. 1 + 1 + 1 + 1 = 4 ticks per bit
        ld x, 7         side 0 [1]      ; SCK falls; reload the bit count while MISO settles
        in miso, msb    side 0          ; read the last bit (bit 0)
        push            side 0          ; received byte -> host
        jmp y--, byte   side 0          ; more bytes in this transfer?
        set cs, 1       side 0          ; done: deselect
        jmp start       side 0
