; LIN commander frame (cars): BREAK of at least 13 bits, 1-bit delimiter, sync byte 0x55, then the
; protected ID, data and checksum, 19,200 baud 8N1. The host supplies the ID parity bits and the
; checksum: the engine cannot XOR or add.
; check: {"kind":"break_frames","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":25},"packets":[[80,1,2,172],[193]],"first":85,"breakUs":677,"markUs":52}
.div 125
.pin tx 0
        set tx, 1
frame:  pull x                  ; bytes after the sync - 1
        set tx, 0               ; BREAK: 2 + 11 x 32 = 354 ticks = 14.2 bits
        ld y, 10
brk:    jmp y--, brk    [31]
        set tx, 1       [24]    ; delimiter, 1 bit (+1 tick for the mov)
        mov osr, 85             ; sync 0x55
        set tx, 0       [24]
        out tx, lsb, rep [24]
        set tx, 1       [24]
byte:   pull
        set tx, 0       [24]
        out tx, lsb, rep [24]
        set tx, 1       [24]
        jmp x--, byte
        jmp frame
