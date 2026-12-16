; UART send at the engine's top speed: one tick a bit. At .div 1 that is 60,000,000 baud.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":1}}
.div 1
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0
        out tx, lsb, rep
        set tx, 1
        jmp next
