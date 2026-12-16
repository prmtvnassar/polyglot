; Sony SIRC infrared remote send, 12-bit: 2.4 ms start mark, then 7 command bits and 5 address bits,
; lowest first; 1 = 1.2 ms mark, 0 = 0.6 ms mark, 0.6 ms spaces. Host sends: command, address.
; 60 us ticks. The 7th bit's 0-mark is one tick long (+10%) because of the jump to the address part.
; check: {"kind":"sirc_tx","pin":0,"tol":0.15}
.div 3600
.pin ir 0
.pin scr 7
        set ir, 0
frame:  pull                    ; command
        set ir, 1       [31]    ; start mark 40 ticks
        ld x, 6         [6]
c_sp:   set ir, 0       [4]     ; space: 5 + 5 = 10 ticks
        out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, c_one
        set ir, 1       [8]     ; 0: mark 10
        jmp x--, c_sp
        jmp a_go
c_one:  set ir, 1       [18]    ; 1: mark 20
        jmp x--, c_sp
a_go:   set ir, 0               ; space before the address: 1 + 1 + 1 + 2 + 5 = 10
        pull
        ld x, 4
        jmp a_so        [1]
a_sp:   set ir, 0       [4]
a_so:   out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, a_one
        set ir, 1       [8]
        jmp x--, a_sp
        jmp end
a_one:  set ir, 1       [18]
        jmp x--, a_sp
end:    set ir, 0
        ld y, 10
gap:    jmp y--, gap    [31]    ; 21 ms quiet
        jmp frame
