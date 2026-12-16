; Translator: UART in (8N1, 312,500 baud) -> Manchester (IEEE 802.3) out: 0 start bit + 8 data bits,
; 16 ticks a bit. No host. The sender must leave 6 idle bit times between bytes (measured: 4 fails).
; check: {"kind":"xlate","src":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":32},"gap":8},"dst":{"kind":"line","pin":0,"code":"manchester_ieee","T":16,"idle":0,"start":[0]}}
.div 6
.pin m 0
.pin rx 4
.pin scr 7
        set m, 0
next:   wait 0, rx      [31]
        jmp s1          [16]
s1:     in rx, lsb, rep [31]
        mov osr, isr
        set m, 1        [7]     ; start bit 0
        set m, 0        [1]
        ld x, 7
bit:    out scr, lsb    [2]
        wait 1, scr, 1
        jmp b, one
        set m, 1        [7]
        set m, 0        [1]
        jmp x--, bit
        jmp end         [4]
one:    set m, 0        [7]
        set m, 1        [1]
        jmp x--, bit
        jmp end         [4]
end:    set m, 0
        wait 1, rx
        jmp next
