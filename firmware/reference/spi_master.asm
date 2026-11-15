; SPI controller, mode 0 (CPOL=0, CPHA=0), MSB first, full duplex
; 50 MHz / 2 = 25 MHz ticks; SCK period 8 ticks = 3.125 MHz
.div 2
.pin sck 0
.pin mosi 1
.pin miso 2
.pin cs 3

        set sck, 0
        set cs, 1
start:  pull                    ; byte to send -> OSR
        set cs, 0               ; select the peripheral
        ld x, 7
bit:    out mosi, msb   [1]     ; SCK low: change MOSI       (2 ticks)
        set sck, 1      [1]     ; rising edge: both sides sample (2 ticks)
        in miso, msb    [1]     ; we sample MISO while SCK is high (2 ticks)
        set sck, 0              ; falling edge: peripheral changes MISO
        jmp x--, bit            ; low time = 1 + 1 + 2 = 4 ticks
        push                    ; received byte -> host
        set cs, 1
        jmp start
