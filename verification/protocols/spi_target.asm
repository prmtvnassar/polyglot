; SPI target (the chip is the peripheral), mode 0: another controller drives SCK, MOSI and CS. Each
; byte received goes to the host; the reply comes from the host. The SCK half period must be at least
; 4 ticks (measured: 3 fails): the chip sees the falling edge 2 ticks late, then shows the next bit.
; check: {"kind":"spi_target","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"mode":0,"half":4}
.div 1
.pin sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
        set miso, z
start:  wait 1, cs
        wait 0, cs
        pull                    ; reply
        ld x, 7
        out miso, msb           ; first bit, before the first rising edge
bit:    wait 1, sck
        in mosi, msb
        wait 0, sck
        out miso, msb
        jmp x--, bit
        push
        set miso, z
        jmp start
