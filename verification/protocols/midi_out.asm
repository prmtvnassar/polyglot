; MIDI out: 31,250 baud, 8N1. 60 MHz / 96 / 20 ticks = 31,250 exactly.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":20},"bytes":[144,60,100,128,60,0,176,7,127,192,5,248]}
.div 96
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp next
