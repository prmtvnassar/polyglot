; SPI write-only at the engine's top speed: 2 ticks a bit, so 30 MHz SCK at .div 1 (displays, DACs).
; check: {"kind":"spi_ctrl","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"mode":0,"order":"msb","per":1}
.div 1
.side sck 0
.pin mosi 1
.pin cs 3
        set cs, 1       side 0
next:   pull            side 0
        ld x, 7         side 0
        set cs, 0       side 0
bit:    out mosi, msb   side 0
        jmp x--, bit    side 1
        set cs, 1       side 0
        jmp next        side 0
