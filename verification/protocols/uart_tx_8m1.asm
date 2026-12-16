; UART send, 8M1: mark parity (the parity bit is always 1).
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"mark","stop":1,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]    ; parity: mark
        set tx, 1       [19]    ; stop
        jmp next
