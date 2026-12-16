; Wiegand 26-bit send (door card readers): two lines idle high; a 0 is a 50 us low pulse on D0, a 1 on
; D1, 2 ms apart, highest bit first. Host sends 4 bytes: the top 2 bits of the first, then 3 whole
; bytes (parity bits worked out by the host). 50 us ticks.
; check: {"kind":"wiegand_tx","pins":{"d0":0,"d1":1}}
.div 3000
.pin d0 0
.pin d1 1
.pin scr 7
        set d0, 1
        set d1, 1
frame:  pull
        ld x, 1                 ; 2 bits from the first byte
        ld y, 3                 ; then 3 bytes (jmp y-- jumps y times)
bit:    out scr, msb    [2]
        wait 1, scr, 1
        jmp b, one
        set d0, 0               ; 0: pulse D0
        set d0, 1       [31]
        jmp x--, bit    [3]
        jmp nb
one:    set d1, 0               ; 1: pulse D1
        set d1, 1       [31]
        jmp x--, bit    [3]
nb:     jmp y--, more
        ld y, 31
gap:    jmp y--, gap    [31]    ; 51 ms quiet ends the frame
        jmp frame
more:   pull
        ld x, 7
        jmp bit
