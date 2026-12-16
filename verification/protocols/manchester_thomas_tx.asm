; Manchester (G. E. Thomas convention) send: 0 = low then high, 1 = high then low, a change in the middle of every
; bit. Frame: a 1 start bit, then 8 data bits lowest first; idle low. 16 ticks a bit.
; The first half is the opposite of the bit, and there is no "out inverted": each bit is sent to a
; scratch pin, read back into b, and the two halves are set by a branch.
; check: {"kind":"line_tx","pin":0,"code":"manchester_thomas","T":16,"idle":0,"start":[1]}
.div 6
.pin m 0
.pin scr 7
        set m, 0
next:   pull
        set m, 1        [7]     ; start bit 1
        set m, 0        [1]
        ld x, 7                 ; 2 + 1 + 5 = 8 ticks of second half
bit:    out scr, lsb    [2]
        wait 1, scr, 1          ; b = the bit
        jmp b, one
        set m, 0        [7]     ; 0: low, high
        set m, 1        [1]
        jmp x--, bit
        jmp end         [4]
one:    set m, 1        [7]     ; 1: high, low
        set m, 0        [1]
        jmp x--, bit
        jmp end         [4]
end:    set m, 0        [31]    ; idle
        jmp next
