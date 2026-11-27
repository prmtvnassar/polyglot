; UART send, 8N1 (8 data bits, no parity, 1 stop bit), lowest bit first.
;
; The line idles high. Each byte is a start bit (low), 8 data bits, and a stop bit (high).
; There is no clock wire: the receiver times every bit from the start bit's falling edge,
; so every bit must last exactly the same time.
;
; Speed: one bit = 20 ticks, so baud = 60 MHz / div / 20.
;   .div 1  -> 3,000,000 baud, exact
;   .div 26 -> 115,385 baud, +0.16% off 115,200 (the v0 program was +0.55%)
; Back to back, a byte takes exactly 10 bits: 200 ticks.
;
; New in v1: "rep" repeats the out until OSR is empty, so one instruction sends all 8 bits
; (v0 needed an out and a jmp per bit, and a counter). 6 instructions, v0 had 8.
.div 1
.pin tx 0

        set tx, 1               ; idle: line high
start:  pull                    ; wait for the next byte from the host -> OSR (stalls while there is none)
        set tx, 0       [19]    ; start bit: low for 1 + 19 = 20 ticks
        out tx, lsb, rep [19]   ; 8 data bits, lowest first, 20 ticks each
        set tx, 1       [17]    ; stop bit: 18 ticks here, + jmp + pull = 20 when the next byte is waiting
        jmp start               ; (if the host is late, the line just stays high: a longer stop bit is legal)
