; IrDA SIR infrared send, 9,600 baud: a 0 bit is a light pulse 3/16 of a bit long, a 1 bit is dark.
; 16 ticks a bit, pulse 3 ticks. Each bit is read back from a scratch pin to choose pulse or none.
; check: {"kind":"irda","pin":0,"T":16}
.div 391
.pin tx 0
.pin scr 7
        set tx, 0
next:   pull
        ld x, 7
        set tx, 1       [2]     ; start bit (a 0): pulse
        set tx, 0       [7]     ; 3 + 8 + 5 = 16
bit:    out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, one
        set tx, 1       [2]     ; 0: pulse 3 ticks
        set tx, 0       [6]
        jmp x--, bit            ; 5 + 3 + 7 + 1 = 16
        jmp stop
one:    jmp x--, bit    [10]    ; 1: dark, 5 + 11 = 16
stop:   jmp next        [15]    ; stop bit: dark
