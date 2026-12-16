; Manchester (IEEE 802.3) receive: frame = 0 start bit + 8 data bits, lowest first; one byte per
; frame to the host. It locks on to the change in the middle of every bit, so a sender a few percent
; off still decodes: read the first half into b; the bit is its opposite; wait for the middle change
; to that level; shift it in. Zero and one come from the line itself, read just after the change.
; check: {"kind":"line_rx","pin":0,"code":"manchester_ieee","T":16,"idle":0,"start":[0]}
.div 6
.pin rx 0
start:  ld x, 7
        wait 0, rx              ; idle first (at reset every pin reads 1)
        wait 1, rx              ; start bit: rises at its start...
        wait 0, rx      [11]    ; ...falls in its middle; then to 1/4 into the next bit
bit:    wait 1, rx, 1           ; b = first half
        jmp b, f1
        wait 1, rx              ; first half 0: bit 1, line rises in the middle
        in rx, lsb      [9]
        jmp x--, bit
        jmp done
f1:     wait 0, rx              ; first half 1: bit 0, line falls in the middle
        in rx, lsb      [9]
        jmp x--, bit
done:   push
        wait 0, rx              ; back to idle
        jmp start
