; SBUS (radio-control receivers): 100,000 baud, 8E2, inverted levels. Needs both tricks the engine
; lacks instructions for: parity (kept in the program counter, e_ / o_ copies) and inversion (each
; bit read back from a scratch pin into b, then the opposite level set on tx).
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"even","stop":2,"inv":true,"T":20}}
.div 30
.pin tx 0
.pin scr 7
        set tx, 0
next:   pull
        ld x, 7
        set tx, 1       [14]    ; start bit (inverted): 15 + 5 = 20
e_bit:  out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, e_one
        set tx, 1       [12]    ; data 0, parity stays even
        jmp x--, e_bit  [1]
        jmp e_par       [4]
e_one:  set tx, 0       [12]    ; data 1, parity becomes odd
        jmp x--, o_bit  [1]
        jmp o_par       [4]
o_bit:  out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, o_one
        set tx, 1       [12]
        jmp x--, o_bit  [1]
        jmp o_par       [4]
o_one:  set tx, 0       [12]
        jmp x--, e_bit  [1]
        jmp e_par       [4]
e_par:  set tx, 1       [18]    ; parity 0, inverted
        jmp stop
o_par:  set tx, 0       [18]    ; parity 1, inverted
        jmp stop
stop:   set tx, 0       [31]    ; 2 stop bits, inverted
        set tx, 0       [7]
        jmp next
