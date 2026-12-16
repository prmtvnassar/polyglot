; UART send, 8E1, parity worked out on the chip with the parity bit: every bit `out` sends flips it,
; `pull` clears it, `mov b, par` reads it. The last data bit is sent on its own so the parity
; decision fits inside its 20 ticks. 115,385 baud.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"even","stop":1,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        bits 7
        set tx, 0       [19]    ; start bit
        out tx, lsb, rep [19]   ; data bits 0-6
        out tx, lsb     [17]    ; data bit 7: 18 + 1 + 1 = 20
        mov b, par
        jmp b, odd
        set tx, 0       [18]    ; even number of ones: parity 0
        jmp stop
odd:    set tx, 1       [19]
stop:   set tx, 1       [19]
        jmp next
