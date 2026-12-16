; Hobby servo: one pulse every ~20 ms, 1000 us + 4 us x host byte (0 = 1000 us, 255 = 2020 us).
; `pull x` loads the counter straight from the host. 1 us ticks.
; check: {"kind":"servo","pin":0}
.div 60
.pin s 0
        set s, 0
next:   pull x                  ; position
        set s, 1        [31]    ; 32 + 1 + 30 x 32 + 3 = 996 us...
        ld y, 29
base:   jmp y--, base   [31]
        jmp var         [2]
var:    jmp x--, var    [3]     ; ...+ 4 (x + 1) us
        set s, 0
        mov y, 140
low:    ld x, 3
lw:     jmp x--, lw     [31]
        jmp y--, low            ; 141 x 130 = 18.3 ms low
        jmp next
