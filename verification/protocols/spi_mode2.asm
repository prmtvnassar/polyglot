; SPI controller, mode 2 (clock idles high, sample on the falling edge), msb first, full duplex, one byte per select; the received byte goes to
; the host. The clock is a side-set pin, so it costs no instructions. 5 ticks a bit: .div 2 = 6 MHz.
; check: {"kind":"spi_ctrl","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"mode":2,"order":"msb","per":1,"push":true}
.div 2
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
        set cs, 1       side 1
next:   pull            side 1
        ld x, 7         side 1
        set cs, 0       side 1
bit:    out mosi, msb   side 1 [1]   ; clock to idle: show the bit (2 ticks)
        set cs, 0       side 0       ; leading edge: the device samples MOSI (set cs is a step that only moves the clock)
        in miso, msb    side 0       ; sample MISO: pins are seen 2 ticks late, so this reads the level from before the edge
        jmp x--, bit    side 0
        push            side 1
        set cs, 1       side 1
        jmp next        side 1
