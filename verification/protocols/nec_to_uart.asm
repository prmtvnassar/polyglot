; Translator: NEC infrared remote (from an IR receiver module) -> UART out (9,615 baud): sends the
; command byte of every frame. No host. The first 16 bits (address) are skipped edge by edge; the
; command is sampled 840 us into each space (three jumps of delay: there is no third counter).
; check: {"kind":"xlate","src":{"kind":"nec","pin":0},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":16}}}
.div 390
.pin ir 0
.pin tx 4
        set tx, 1
start:  wait 1, ir
        wait 0, ir              ; leader mark
        wait 1, ir              ; leader space
        wait 0, ir              ; first bit's mark
        ld x, 15
skip:   wait 1, ir              ; address and ~address: skip 16 bits
        wait 0, ir
        jmp x--, skip
        ld x, 7
cmd:    wait 1, ir      [31]
        jmp c2          [31]
c2:     jmp c3          [31]
c3:     jmp c4          [31]
c4:     in ir, lsb              ; 840 us into the space: still high = 1
        wait 0, ir
        jmp x--, cmd
        mov osr, isr            ; the command
        ld x, 7
skip2:  wait 1, ir              ; ~command: skip
        wait 0, ir              ; (the last one is the final mark)
        jmp x--, skip2
        set tx, 0       [15]
        out tx, lsb, rep [15]
        set tx, 1       [15]
        jmp start
