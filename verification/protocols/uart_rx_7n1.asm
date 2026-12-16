; UART receive, 7N1. ISR fills from the top, so after 7 bits the byte is one place too high: one more
; shift from a pin held low puts it in place (there is no "shift by n" or "in 7 bits").
; The wait between bits sits before the sample, so after the last bit the program is ready for the
; next start bit at once: frames back to back from a sender 3% fast still arrive.
; check: {"kind":"uart_rx","pin":0,"fmt":{"bits":7,"parity":"none","stop":1,"T":20}}
.div 26
.pin rx 0
.pin zero 7
        set zero, 0
start:  ld x, 6
        wait 0, rx      [29]    ; seen 2 ticks late; first sample 1.5 bits after the edge
bit:    in rx, lsb
        jmp x--, gap
        in zero, lsb            ; 8th shift: a 0 on top
        push
        wait 1, rx
        jmp start
gap:    jmp bit         [17]    ; 1 + 1 + 18 = 20 ticks a bit
