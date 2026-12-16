; UART send, 7N1: only the low 7 bits of each host byte. `bits 7` stops `out rep` early. 115,385 baud.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":7,"parity":"none","stop":1,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        bits 7
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp next
