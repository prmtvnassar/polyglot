; UART transmitter, 8N1, LSB first, 115200 baud
; 60 MHz / 37 = one tick every 0.62 us.  14 ticks = 518 clocks = 1 bit (115,830 baud, +0.55%).
.div 37
.pin tx 0

        set tx, 1               ; idle line is high
start:  pull                    ; wait for a byte from the host -> OSR
        ld x, 7                 ; 8 data bits: loop runs while x-- != 0
        set tx, 0       [13]    ; start bit: 1 + 13 = 14 ticks
bit:    out tx, lsb     [12]    ; data bit: 13 ticks here...
        jmp x--, bit            ; ...+ 1 tick here = 14
        set tx, 1       [13]    ; stop bit (the line stays high until the next start)
        jmp start
