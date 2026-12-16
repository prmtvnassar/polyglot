; UART send, 8N2 (two stop bits). 115,385 baud.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"none","stop":2,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [31]    ; two stop bits: 32 + 8 = 40 ticks
        set tx, 1       [7]
        jmp next
