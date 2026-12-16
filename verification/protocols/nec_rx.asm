; NEC infrared remote receive, from an IR receiver module (output low while it sees the carrier).
; After the leader, each bit is decoded by sampling 843 us into its space: still high = a long space
; = 1. Four bytes per frame to the host. 56.25 us ticks.
; check: {"kind":"nec_rx","pin":0}
.div 3375
.pin ir 0
start:  ld y, 3
        wait 1, ir
        wait 0, ir              ; leader mark
        wait 1, ir              ; leader space
        wait 0, ir              ; first bit's mark
byte:   ld x, 7
bit:    wait 1, ir      [14]    ; space starts; seen 2 ticks late, sample 15 ticks in
        in ir, lsb              ; still high: 1
        wait 0, ir              ; next mark (a 0's space is already over)
        jmp x--, bit
        push
        jmp y--, byte
        jmp start
