; Translator: UART in (8N1, 115,385 baud) -> 74HC595 outputs: every byte received becomes the new
; pattern on 8 output pins. No host.
; check: {"kind":"xlate","src":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20},"gap":2},"dst":{"kind":"hc595","pins":{"ser":1,"srclk":0,"rclk":3}}}
.div 26
.pin srclk 0
.pin ser 1
.pin rclk 3
.pin rx 4
        set srclk, 0
        set rclk, 0
next:   wait 0, rx      [29]
        in rx, lsb, rep [19]
        mov osr, isr
        ld x, 7
bit:    out ser, msb
        set srclk, 1
        set srclk, 0
        jmp x--, bit
        set rclk, 1
        set rclk, 0
        wait 1, rx
        jmp next
