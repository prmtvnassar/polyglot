; 1-Wire transaction engine (DS18B20 and other 1-Wire devices): reset, push the presence bit, write n
; bytes, read m bytes. Host sends: n - 1, m (0 allowed), the n bytes. Bytes go lowest bit first.
; Write slot: low 6 us, then the bit (`out od`: a 0 keeps it low) until 60 us, then 4 us recovery.
; Read slot: low 2 us, let go, sample at 11 us, finish the 64 us slot. 1 us ticks.
; check: {"kind":"onewire_txn","pin":0}
.div 60
.pin ow 0
        set ow, z
txn:    pull y                  ; writes - 1
        pull                    ; reads
        mov isr, osr            ; park it
        set ow, 0
        mov x, 14
rst:    jmp x--, rst    [31]    ; 480 us reset pulse
        set ow, z       [31]
        jmp smp         [31]
smp:    wait 1, ow, 1           ; presence: b = 0
        mov x, 12
rec:    jmp x--, rec    [31]
        push b
wbyte:  pull
        ld x, 7
wbit:   set ow, 0       [5]     ; 6 us low
        out ow, lsb, od [31]    ; a 1 lets go here
        jmp wrest       [21]    ; 60 us
wrest:  set ow, z       [2]     ; recovery
        jmp x--, wbit
        jmp y--, wbyte
        mov y, isr              ; reads
        jmp rnext
rbyte:  ld x, 7
rbit:   set ow, 0       [1]     ; 2 us low
        set ow, z       [6]
        in ow, lsb      [31]    ; sample at 11 us (seen 2 ticks late)
        jmp x--, rbit   [20]    ; 64 us slot
        push
rnext:  jmp y--, rbyte
        jmp txn
