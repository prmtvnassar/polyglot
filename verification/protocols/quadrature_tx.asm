; Quadrature encoder output (emulates a rotary encoder): host sends the direction (bit 0) and
; cycles - 1; each cycle is 4 steps of the A/B Gray code, A leading B going forward. 10 ticks a step.
; check: {"kind":"quad_tx","pins":{"a":0,"b":1}}
.div 60
.pin a 0
.pin b 1
.pin scr 7
        set a, 0
        set b, 0
next:   pull
        out scr, lsb    [2]
        wait 1, scr, 1          ; b = direction
        pull x
        jmp b, rev
fwd:    set a, 1        [9]
        set b, 1        [9]
        set a, 0        [9]
        set b, 0        [8]
        jmp x--, fwd
        jmp next
rev:    set b, 1        [9]
        set a, 1        [9]
        set b, 0        [9]
        set a, 0        [8]
        jmp x--, rev
        jmp next
