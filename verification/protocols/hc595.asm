; 74HC595 shift register (8 more output pins): 8 bits on SER with SRCLK, then a pulse on RCLK copies
; them to the outputs. One host byte = one new output pattern.
; check: {"kind":"hc595","pins":{"ser":1,"srclk":0,"rclk":3}}
.div 2
.side srclk 0
.pin ser 1
.pin rclk 3
        set rclk, 0     side 0
next:   pull            side 0
        ld x, 7         side 0
bit:    out ser, msb    side 0
        jmp x--, bit    side 1
        set rclk, 1     side 0
        set rclk, 0     side 0
        jmp next        side 0
