; Translator: 1-Wire device in -> UART out (31,250 baud): reset, Read ROM (33), then the 8 ROM bytes,
; each sent as UART as it arrives; repeats. No host. 1 us ticks.
; check: {"kind":"xlate","src":{"kind":"onewire","pin":0},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":32}}}
.div 60
.pin ow 0
.pin tx 4
        set ow, z
        set tx, 1
next:   set ow, 0
        ld x, 14
rst:    jmp x--, rst    [31]    ; 480 us reset
        set ow, z
        ld x, 14
rec:    jmp x--, rec    [31]    ; presence and recovery
        mov osr, 51             ; Read ROM
        ld x, 7
wbit:   set ow, 0       [5]
        out ow, lsb, od [31]
        jmp wr          [21]
wr:     set ow, z       [2]
        jmp x--, wbit
        ld y, 7
rbyte:  ld x, 7
rbit:   set ow, 0       [1]
        set ow, z       [6]
        in ow, lsb      [31]
        jmp x--, rbit   [20]
        mov osr, isr
        set tx, 0       [31]
        out tx, lsb, rep [31]
        set tx, 1       [31]
        jmp y--, rbyte
        jmp next
