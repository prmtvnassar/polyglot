; NRZI send, USB convention: a 0 changes the line, a 1 keeps it. Line level kept in the program
; counter (a_ low, b_ high). Frame: a 0 start bit, 8 data bits lowest first. 16 ticks a bit.
; check: {"kind":"line_tx","pin":0,"code":"nrzi","T":16,"idle":0,"start":[0]}
.div 6
.pin m 0
.pin scr 7
        set m, 0
next:   pull
        set m, 1        [9]     ; start bit 0: change. 10 + 1 + 5 = 16
        ld x, 7
b_bit:  out scr, lsb    [2]     ; line is high
        wait 1, scr, 1
        jmp b, b_one
        set m, 0        [9]     ; 0: change
        jmp x--, a_bit
        jmp end         [4]
b_one:  set m, 1        [9]     ; 1: keep
        jmp x--, b_bit
        jmp end         [4]
a_bit:  out scr, lsb    [2]     ; line is low
        wait 1, scr, 1
        jmp b, a_one
        set m, 1        [9]
        jmp x--, b_bit
        jmp end         [4]
a_one:  set m, 0        [9]
        jmp x--, a_bit
        jmp end         [4]
end:    set m, 0        [31]
        jmp next
