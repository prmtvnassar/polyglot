; UART receive, 8N1, lowest bit first.
;
; Wait for the start bit's falling edge, then sample every bit in its middle, timed by our clock.
; The far side's clock is never exactly ours, so the error adds up over the frame: the last
; sample is 8.5 bits after the edge, which allows about +-5% mismatch.
;
; Speed: one bit = 20 ticks, baud = 60 MHz / div / 20 (div 1: 3,000,000 baud; div 26: 115,385).
; The pin reaches the engine a few clocks late, but the wait and the samples are late by the same
; amount, so it cancels out.
;
; New in v1: "rep" repeats the in until a byte is complete. 5 instructions, v0 had 7.
.div 1
.pin rx 0

start:  wait 0, rx      [29]    ; the start bit pulls the line low; then hold 29 ticks, so the
                                ;   first sample lands 30 ticks = 1.5 bits after the edge: mid bit 0
        in rx, lsb, rep [19]    ; 8 samples, 20 ticks apart, each into the top of ISR (ISR shifts right)
        push                    ; hand the byte to the host (ISR is cleared)
        wait 1, rx              ; wait for the stop bit, so a 0 in bit 7 is not taken for a new start
        jmp start
