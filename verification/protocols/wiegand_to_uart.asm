; Translator: Wiegand 26-bit card reader -> UART out (8N1, 115,385 baud): four bytes per card (the
; first 2 bits as a number, then 3 bytes), each sent as soon as it is complete, inside the 2 ms
; between Wiegand pulses. No host. `mov isr, x` (x is 0 there) clears ISR, which has no clear.
; check: {"kind":"xlate","src":{"kind":"wiegand","pins":{"d0":0,"d1":1}},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}}
.div 26
.pin d0 0
.pin d1 1
.pin tx 4
.pin lo 6
.pin hi 7
        set lo, 0
        set hi, 1
        set tx, 1
frame:  ld y, 3
        ld x, 1
        jmp poll
byte:   ld x, 7
poll:   wait 0, d0, 1
        jmp b, zero
        wait 0, d1, 1
        jmp b, one
        jmp poll
zero:   in lo, msb
        wait 1, d0
        jmp next
one:    in hi, msb
        wait 1, d1
next:   jmp x--, poll
        mov osr, isr
        mov isr, x
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp y--, byte
        jmp frame
