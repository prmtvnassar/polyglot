; Wiegand 26-bit receive: waits on two lines at once by polling each with a 1-tick timed wait (there is
; no "wait for either pin"). Pushes the first 2 bits as a number, then 3 bytes. 5 us ticks.
; check: {"kind":"wiegand_rx","pins":{"d0":0,"d1":1}}
.div 300
.pin d0 0
.pin d1 1
.pin lo 6
.pin hi 7
        set lo, 0
        set hi, 1
frame:  ld y, 3
        ld x, 1
        jmp poll
byte:   ld x, 7
poll:   wait 0, d0, 1           ; b = 1 if D0 is low
        jmp b, zero
        wait 0, d1, 1
        jmp b, one
        jmp poll
zero:   in lo, msb
        wait 1, d0              ; end of the pulse
        jmp next
one:    in hi, msb
        wait 1, d1
next:   jmp x--, poll
        push
        jmp y--, byte
        jmp frame
