; Return-to-zero send: a 1 is high for the first half of the bit, a 0 stays low. No branch needed:
; `out` puts the bit straight on the line for the first half. Frame: a 1 start bit, 8 data bits.
; check: {"kind":"line_tx","pin":0,"code":"rz","T":16,"idle":0,"start":[1]}
.div 6
.pin m 0
        set m, 0
next:   pull
        set m, 1        [7]     ; start bit 1
        set m, 0        [6]
        ld x, 7
bit:    out m, lsb      [7]     ; first half: the bit
        set m, 0        [6]     ; second half: low
        jmp x--, bit
        set m, 0        [31]
        jmp next
