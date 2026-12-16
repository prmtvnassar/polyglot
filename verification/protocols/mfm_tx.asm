; MFM (double-density floppy and hard disks) as a pulse line: a 1 has a pulse in the second half; a 0
; has a clock pulse in the first half only if the bit before it was also 0. The previous bit lives in
; the program counter (p0_ / p1_). Frame: a 0 start bit (after a 0), 8 data bits lowest first.
; check: {"kind":"line_tx","pin":0,"code":"mfm","T":16,"idle":0,"start":[0]}
.div 6
.pin m 0
.pin scr 7
        set m, 0
next:   pull
        set m, 1        [7]     ; start bit 0 after 0: clock pulse
        set m, 0        [1]
        ld x, 7
p0:     out scr, lsb    [2]     ; previous bit 0
        wait 1, scr, 1
        jmp b, p0_1
        set m, 1        [7]     ; 0 after 0: clock pulse
        set m, 0        [1]
        jmp x--, p0
        jmp end         [4]
p0_1:   set m, 0        [7]     ; 1: data pulse
        set m, 1        [1]
        jmp x--, p1
        jmp end         [4]
p1:     out scr, lsb    [2]     ; previous bit 1
        wait 1, scr, 1
        jmp b, p1_1
        set m, 0        [7]     ; 0 after 1: nothing
        set m, 0        [1]
        jmp x--, p0
        jmp end         [4]
p1_1:   set m, 0        [7]
        set m, 1        [1]
        jmp x--, p1
        jmp end         [4]
end:    set m, 0        [31]
        jmp next
