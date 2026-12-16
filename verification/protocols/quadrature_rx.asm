; Quadrature encoder input, x1 counting: on every rising edge of A, push the level of B: 0 = forward,
; 1 = backward. Tested with steps 2 ticks apart.
; check: {"kind":"quad_rx","pins":{"a":0,"b":1},"gap":2}
.div 60
.pin a 0
.pin b 1
loop:   wait 0, a
        wait 1, a
        wait 1, b, 1            ; b = B as A rose
        push b
        jmp loop
