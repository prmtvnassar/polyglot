; NRZI with USB bit stuffing: after six 1s in a row a 0 is inserted, so the line always changes
; often enough for the receiver to stay in step. y counts the 1s left before a stuff (5 down to 0).
; Line level in the program counter (a_ low, b_ high). Frame: 0 start bit, 8 data bits lowest first.
; check: {"kind":"line_tx","pin":0,"code":"nrzi","T":16,"idle":0,"start":[0],"stuff":true}
.div 6
.pin m 0
.pin scr 7
        set m, 0
next:   pull
        ld y, 5
        set m, 1        [9]     ; start bit 0
        ld x, 7
b_bit:  out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, b_one
        set m, 0        [8]     ; 0: change, and the run of 1s starts again
        ld y, 5
        jmp x--, a_bit
        jmp end         [4]
b_one:  set m, 1        [8]     ; 1: keep
        jmp y--, b_ok
        jmp b_stf       [5]     ; sixth 1: stuff
b_ok:   jmp x--, b_bit
        jmp end         [4]
b_stf:  set m, 0        [8]     ; stuffed 0
        ld y, 5
        jmp x--, a_bit
        jmp end         [4]
a_bit:  out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, a_one
        set m, 1        [8]
        ld y, 5
        jmp x--, b_bit
        jmp end         [4]
a_one:  set m, 0        [8]
        jmp y--, a_ok
        jmp a_stf       [5]
a_ok:   jmp x--, a_bit
        jmp end         [4]
a_stf:  set m, 1        [8]
        ld y, 5
        jmp x--, b_bit
        jmp end         [4]
end:    set m, 0        [31]
        jmp next
