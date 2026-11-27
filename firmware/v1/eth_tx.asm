; Ethernet 10BASE-T, sending only (like fpga4fun's and Pico-10BASE-T's 10BASE-T senders).
; The host computer only gives the frame; preamble, Manchester code, CRC-32, the end of frame
; and the link pulses are all done here.
;
; 10 Mbit/s on one twisted pair, TD+ and TD-, always driven in opposite directions while sending.
; Every bit has a change in its middle (Manchester code): a 1 is low then high, a 0 high then low,
; each half 50 ns. A frame is seven 0x55 bytes, 0xD5, then 64 to 1518 bytes ending in a CRC-32.
; After the frame the line goes high for about 3 bit times (the start of idle), then 0 V (both
; wires low). While idle, a 100 ns link pulse every 16 ms +- 8 ms tells the other end the cable is
; there. Wiring: two pins through resistors (Pico-10BASE-T uses 47 + 47 + 470 ohms) to the RJ45
; pins 1 and 2; a pulse transformer is advised.
;
; Host sends: the frame length, low byte then high byte (60-1514: destination to the end of the
; data, padded to 60), then the frame. The chip adds the preamble and the CRC-32.
;
; Speed: .div 1 -> one bit = 6 ticks = 100 ns, 10 Mbit/s exactly.
;
; New in v1 (all in docs/isa.md section 11):
;   code manchester, 6   line coder: each out sends a whole bit, first half the opposite, and
;                        waits for the bit clock, so loop overhead never changes the timing.
;   out ..., pair        drives TD+ and TD- (the next pin) in opposite directions, together.
;   out ..., crc, rep    feeds the CRC unit and sends the whole byte with one instruction.
;   crc eth, mov osr, crc   the CRC unit (CRC-32), sent lowest byte first.
;   pull x, nowait       look for a frame without stopping, so the link pulse timer keeps running.
.div 1
.pin tdp 0                      ; TD+  ("pair" drives TD- = pin 1 with the opposite level)
.pin tdm 1                      ; TD-

        set tdp, 0, both        ; idle: both wires low in the same tick, 0 V across the pair

; ---- idle: wait for the host, with a link pulse every 111 x 256 x 34 ticks = 16.1 ms ----
idle:   mov y, 110
outer:  mov x, 255
inner:  pull x, nowait          ; a frame? Its first byte (length, low byte) lands in x
        jmp b, frame
        jmp x--, inner   [31]
        jmp y--, outer
        set tdp, 1       [5]    ; link pulse: TD+ high for 6 ticks = 100 ns
        set tdp, 0
        jmp idle

; ---- send a frame ----
frame:  pull y                  ; length, high byte: taken now, so the host can queue the first
                                ;   frame byte during the preamble (the host link holds one byte)
        crc eth                 ; CRC-32 from the first byte after the preamble
        code manchester, 6      ; one bit every 6 ticks; the middle change comes 3 ticks in
        mov osr, 0x55           ; preamble: seven 0x55 (no crc flag: not part of the CRC).
        out tdp, lsb, pair, rep ;   Written out in full: x and y hold the length, so there is
        mov osr, 0x55           ;   no counter left for a loop
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0x55
        out tdp, lsb, pair, rep
        mov osr, 0xD5           ; start frame delimiter
        out tdp, lsb, pair, rep
        jmp x--, byte           ; one less in x: the loop runs x + 1 times, then 256 more per y
        jmp y--, more           ; low byte was 0: borrow 256 from the high byte
        jmp fcs                 ; length 0 (not a real frame): just end it
more:   mov x, 255
byte:   pull                    ; next byte of the frame
        out tdp, lsb, pair, crc, rep
        jmp x--, byte
        jmp y--, more
fcs:    ld y, 3                 ; the CRC-32: 4 bytes, lowest first (the unit inverts it)
crcb:   mov osr, crc
        out tdp, lsb, pair, rep
        jmp y--, crcb

        mov osr, 0xFF           ; start of idle: TD+ high...
        code none, 6            ; ...(plain bits now, still on the bit clock)...
        out tdp, lsb, pair [17] ; ...for 18 ticks = 300 ns, starting exactly when the last bit ends
        set tdp, 0, both        ; idle: 0 V
        jmp idle
