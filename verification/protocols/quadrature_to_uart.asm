; Translator: quadrature encoder in -> UART out: on every rising edge of A, sends "+" (forward) or
; "-" (backward). No host. Steps must be a UART frame (87 us) apart.
; check: {"kind":"xlate","src":{"kind":"quad","pins":{"a":0,"b":1},"gap":300},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}}
.div 26
.pin a 0
.pin b 1
.pin tx 4
        set tx, 1
loop:   wait 0, a
        wait 1, a
        wait 1, b, 1            ; B high as A rises: backward
        jmp b, minus
        mov osr, 43             ; "+"
        jmp send
minus:  mov osr, 45             ; "-"
send:   set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp loop
