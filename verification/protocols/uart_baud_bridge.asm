; Translator: UART 9,615 baud in -> UART 115,385 baud out (a speed bridge). No host. 240 ticks per
; input bit need a delay loop (the delay field stops at 31). The wait sits before each sample, so the
; fast resend fits inside the stop bit and back-to-back input bytes are all caught.
; check: {"kind":"xlate","src":{"kind":"uart","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":240},"gap":0},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}},"extra":4000}
.div 26
.pin rx 0
.pin tx 4
        set tx, 1
next:   ld x, 7
        wait 0, rx      [6]
        ld y, 10
d0:     jmp y--, d0     [31]    ; to the middle of bit 0
bit:    in rx, lsb
        jmp x--, gap
        mov osr, isr
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        wait 1, rx
        jmp next
gap:    ld y, 6
d1:     jmp y--, d1     [31]
        jmp bit         [12]    ; 1 + 1 + 1 + 224 + 13 = 240
