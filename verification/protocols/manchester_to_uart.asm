; Translator: Manchester (IEEE 802.3) in -> UART out (8N1, 312,500 baud). No host. Decodes like
; manchester_rx (locks on to every mid-bit change), then sends the byte.
; check: {"kind":"xlate","src":{"kind":"line","pin":0,"code":"manchester_ieee","T":16,"idle":0,"start":[0],"gap":400},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":32}}}
.div 6
.pin rx 0
.pin tx 4
        set tx, 1
start:  ld x, 7
        wait 0, rx
        wait 1, rx
        wait 0, rx      [11]
bit:    wait 1, rx, 1
        jmp b, f1
        wait 1, rx
        in rx, lsb      [9]
        jmp x--, bit
        jmp done
f1:     wait 0, rx
        in rx, lsb      [9]
        jmp x--, bit
done:   mov osr, isr
        set tx, 0       [31]
        out tx, lsb, rep [31]
        set tx, 1       [31]
        jmp start
