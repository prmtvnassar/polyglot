; NEC infrared remote send (envelope for an IR LED driver; 1 = carrier on). 9 ms leader mark, 4.5 ms
; space, 32 bits lowest first (address, ~address, command, ~command from the host: the engine cannot
; invert), each a 562 us mark then a 562 us (0) or 1687 us (1) space, then a final mark. 56.25 us ticks.
; The bit decides the space length, so it is read back from a scratch pin. A new byte costs one tick
; of the last space (+10% on a 0, within NEC's tolerance).
; check: {"kind":"nec_tx","pin":0,"tol":0.15}
.div 3375
.pin ir 0
.pin scr 7
        set ir, 0
frame:  pull                    ; address byte, before the leader starts
        set ir, 1               ; leader mark: 2 + 5 x 32 = 162 ticks = 9.1 ms
        ld y, 4
lead:   jmp y--, lead   [31]
        set ir, 0       [31]    ; leader space: 32 + 32 + 16 = 80 ticks = 4.5 ms
        ld y, 3         [31]
        jmp first       [15]
byte:   set ir, 1               ; mark of a byte's first bit: 1 + 1 + 7 + 1 = 10
        pull
        ld x, 7         [6]
        jmp sp
first:  set ir, 1       [8]
        ld x, 7
        jmp sp
bit:    set ir, 1       [9]     ; mark: 10 ticks
sp:     set ir, 0               ; space
        out scr, lsb    [1]
        wait 1, scr, 1          ; b = the bit
        jmp b, one
        jmp x--, bit    [4]     ; 0: 10 ticks of space
        jmp y--, byte
        jmp tail
one:    jmp x--, bit    [24]    ; 1: 30 ticks of space
        jmp y--, byte
tail:   set ir, 1       [9]     ; final mark
        set ir, 0
        ld y, 22
gap:    jmp y--, gap    [31]    ; 41 ms of quiet (a frame every 108 ms)
        jmp frame
