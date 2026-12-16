; Translator: UART in (1,000,000 baud) -> one WS2812 LED. Three bytes (green, red, blue) are held at
; once in the only places there are: OSR, x and ISR; y counts bits. Then the 24 bits go out and the
; line is held low 290 us to latch. No host. The sender must pause between colours (send + latch).
; check: {"kind":"xlate","src":{"kind":"uart_groups","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":10},"groups":[[255,0,0],[0,255,0],[16,32,48],[1,128,254]],"groupGap":4000},"dst":{"kind":"ws2812","pin":0}}
.div 6
.pin d 0
.pin rx 4
        set d, 0
next:   wait 0, rx      [14]
        in rx, lsb, rep [9]
        mov osr, isr            ; green
        wait 1, rx
        wait 0, rx      [14]
        in rx, lsb, rep [9]
        mov x, isr              ; red
        wait 1, rx
        wait 0, rx      [14]
        in rx, lsb, rep [9]     ; blue stays in ISR
        ld y, 7
b1:     set d, 1        [3]     ; 0.1 us ticks: 0.4 us high, the bit for 0.4, 0.3 low
        out d, msb      [3]
        set d, 0        [2]
        jmp y--, b1
        mov osr, x
        ld y, 7
b2:     set d, 1        [3]
        out d, msb      [3]
        set d, 0        [2]
        jmp y--, b2
        mov osr, isr
        ld y, 7
b3:     set d, 1        [3]
        out d, msb      [3]
        set d, 0        [2]
        jmp y--, b3
        mov y, 90
lat:    jmp y--, lat    [31]    ; 291 us low: latch
        jmp next
