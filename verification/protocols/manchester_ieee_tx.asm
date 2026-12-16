; Manchester (IEEE 802.3) send: 0 = high then low, 1 = low then high. Frame: a 0 start bit, then 8
; data bits lowest first; idle low. 16 ticks a bit. `out b` puts each bit into b without a pin, so the
; branch needs no scratch pin and no wait for the input delay.
; check: {"kind":"line_tx","pin":0,"code":"manchester_ieee","T":16,"idle":0,"start":[0]}
.div 6
.pin m 0
        set m, 0
next:   pull
        set m, 1        [7]     ; start bit 0
        set m, 0        [4]
        ld x, 7                 ; 5 + 1 + 2 = 8 ticks of second half
bit:    out b, lsb
        jmp b, one
        set m, 1        [7]     ; 0: high, low
        set m, 0        [4]
        jmp x--, bit
        jmp end         [1]
one:    set m, 0        [7]     ; 1: low, high
        set m, 1        [4]
        jmp x--, bit
        jmp end         [1]
end:    set m, 0        [31]
        jmp next
