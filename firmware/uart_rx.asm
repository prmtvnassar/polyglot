; UART receiver, 8N1, LSB first, 115200 baud
.div 37
.pin rx 0

start:  wait 0, rx              ; stall until the start bit pulls the line low
        ld x, 7         [19]    ; wait 1.5 bits so we sample in the middle of bit 0
bit:    in rx, lsb      [12]    ; shift the line into ISR (13 ticks)...
        jmp x--, bit            ; ...+ 1 = 14 ticks per bit
        push                    ; hand the byte to the host, clear ISR
        wait 1, rx              ; stop bit must be high before looking for a new start
        jmp start
