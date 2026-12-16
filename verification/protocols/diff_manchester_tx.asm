; Differential Manchester send (token ring, AES-style): a change in the middle of every bit; a 0 also
; changes at the start, a 1 does not. The current line level lives in the program counter: a_ code
; runs while the line is low, b_ while it is high. Frame: a 0 start bit, 8 data bits lowest first.
; check: {"kind":"line_tx","pin":0,"code":"diff_manchester","T":16,"idle":0,"start":[0]}
.div 6
.pin m 0
.pin scr 7
        set m, 0
next:   pull
        set m, 1        [7]     ; start bit 0 from low: change, change
        set m, 0        [1]
        ld x, 7
a_bit:  out scr, lsb    [2]     ; line is low
        wait 1, scr, 1
        jmp b, a_one
        set m, 1        [7]     ; 0: change at start, change in the middle: ends low
        set m, 0        [1]
        jmp x--, a_bit
        jmp end         [4]
a_one:  set m, 0        [7]     ; 1: no change at start: ends high
        set m, 1        [1]
        jmp x--, b_bit
        jmp end         [4]
b_bit:  out scr, lsb    [2]     ; line is high
        wait 1, scr, 1
        jmp b, b_one
        set m, 0        [7]
        set m, 1        [1]
        jmp x--, b_bit
        jmp end         [4]
b_one:  set m, 1        [7]
        set m, 0        [1]
        jmp x--, a_bit
        jmp end         [4]
end:    set m, 0        [31]
        jmp next
