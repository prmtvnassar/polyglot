; Biphase mark code send (the line code of S/PDIF, AES3 and many RFID tags): a change at the start of
; every bit; a 1 also changes in the middle. Line level kept in the program counter (a_ low, b_ high).
; Frame: a 0 start bit, 8 data bits lowest first.
; check: {"kind":"line_tx","pin":0,"code":"biphase_mark","T":16,"idle":0,"start":[0]}
.div 6
.pin m 0
.pin scr 7
        set m, 0
next:   pull
        set m, 1        [7]     ; start bit 0 from low: high, high
        set m, 1        [1]
        ld x, 7
b_bit:  out scr, lsb    [2]     ; line is high
        wait 1, scr, 1
        jmp b, b_one
        set m, 0        [7]     ; 0: low, low
        set m, 0        [1]
        jmp x--, a_bit
        jmp end         [4]
b_one:  set m, 0        [7]     ; 1: low, high
        set m, 1        [1]
        jmp x--, b_bit
        jmp end         [4]
a_bit:  out scr, lsb    [2]     ; line is low
        wait 1, scr, 1
        jmp b, a_one
        set m, 1        [7]
        set m, 1        [1]
        jmp x--, b_bit
        jmp end         [4]
a_one:  set m, 1        [7]
        set m, 0        [1]
        jmp x--, a_bit
        jmp end         [4]
end:    set m, 0        [31]
        jmp next
