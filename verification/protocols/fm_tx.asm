; FM (single-density floppy, biphase-space family) as a pulse line: a clock pulse in the first half
; of every bit, a data pulse in the second half for a 1. 8 data bits lowest first, then idle.
; check: {"kind":"line_tx","pin":0,"code":"fm","T":16,"idle":0,"start":[]}
.div 6
.pin m 0
        set m, 0
next:   pull
        ld x, 7
bit:    set m, 1        [7]     ; clock pulse
        out m, lsb      [6]     ; data pulse or none
        jmp x--, bit
        set m, 0        [31]
        jmp next
