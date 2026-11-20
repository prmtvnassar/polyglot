; UART transmitter, 8N1, LSB first, 115200 baud
; 50 MHz / 31 = one tick every 0.62 us.  14 ticks = 434 clocks = 1 bit.
.div 31
.pin tx 0

        set tx, 1               ; idle line is high
start:  pull                    ; wait for a byte from the host -> OSR
        ld x, 7                 ; 8 data bits: loop runs while x-- != 0
        set tx, 0       [13]    ; start bit: 1 + 13 = 14 ticks
bit:    out tx, lsb     [12]    ; data bit: 13 ticks here...
        jmp x--, bit            ; ...+ 1 tick here = 14
        set tx, 1       [13]    ; stop bit (the line stays high until the next start)
        jmp start
