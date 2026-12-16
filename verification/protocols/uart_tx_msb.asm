; UART send, 8N1 but highest bit first (some line printers and old terminals).
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"order":"msb","T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0       [19]
        out tx, msb, rep [19]
        set tx, 1       [19]
        jmp next
