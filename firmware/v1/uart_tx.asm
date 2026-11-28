; UART send, 8N1, lowest bit first. Host sends: bytes.
; One bit = 20 ticks: baud = 60 MHz / div / 20 (.div 1: 3,000,000; .div 26: 115,385).
.div 1
.pin tx 0

        set tx, 1               ; idle high
start:  pull
        set tx, 0       [19]    ; start bit
        out tx, lsb, rep [19]   ; 8 data bits
        set tx, 1       [17]    ; stop bit: 18 + jmp + pull = 20 ticks
        jmp start
