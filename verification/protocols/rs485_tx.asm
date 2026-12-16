; RS-485 send, 8N1, with a driver-enable pin. A and B are a differential pair: `out ..., pair` drives
; B opposite to A in the same tick. `set` has no pair form, so start and stop bits are sent with
; `mov osr, n` + `out pair` too (mov has no delay field, so the last data bit is 1 tick long).
; check: {"kind":"uart_tx","pin":0,"pair":1,"de":2,"tol":1,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}
.div 26
.pin a 0
.pin b 1
.pin de 2
        set a, 1
        set b, 0
        set de, 0
next:   pull
        mov isr, osr            ; keep the byte
        set de, 1               ; take the bus
        mov osr, 0
        out a, lsb, pair [18]   ; start bit (+1 tick for the next mov)
        mov osr, isr
        out a, lsb, pair, rep [19]
        mov osr, 255
        out a, lsb, pair [19]   ; stop bit
        set de, 0               ; let go of the bus
        jmp next
