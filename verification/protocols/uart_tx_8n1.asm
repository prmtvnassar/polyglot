; UART send, 8N1, lowest bit first. Host bytes out on tx. 20 ticks a bit: .div 26 = 115,385 baud.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}
.div 26
.pin tx 0
        set tx, 1
next:   pull
        set tx, 0       [19]    ; start bit
        out tx, lsb, rep [19]   ; 8 data bits
        set tx, 1       [19]    ; stop bit
        jmp next
