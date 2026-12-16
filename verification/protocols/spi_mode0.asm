; SPI controller, mode 0 (clock idles low, sample on the rising edge), msb first, full duplex, one byte per select; the received byte goes to
; the host. The clock is a side-set pin, so it costs no instructions. 5 ticks a bit: .div 2 = 6 MHz.
; check: {"kind":"spi_ctrl","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"mode":0,"order":"msb","per":1,"push":true}
.div 2
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
        set cs, 1       side 0
next:   pull            side 0
        ld x, 7         side 0
        set cs, 0       side 0
bit:    out mosi, msb   side 0 [1]   ; clock to idle: show the bit (2 ticks)
        set cs, 0       side 1       ; leading edge: the device samples MOSI (set cs is a step that only moves the clock)
        in miso, msb    side 1       ; sample MISO: pins are seen 2 ticks late, so this reads the level from before the edge
        jmp x--, bit    side 1
        push            side 0
        set cs, 1       side 0
        jmp next        side 0
