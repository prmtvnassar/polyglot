; UART send, 8S1: space parity (the parity bit is always 0).
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"space","stop":1,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 0       [19]    ; parity: space
        set tx, 1       [19]    ; stop
        jmp next
