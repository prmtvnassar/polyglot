; SPI controller, mode 3 (clock idles high, sample on the rising edge), msb first, full duplex, one byte per select; the received byte goes to
; the host. The clock is a side-set pin, so it costs no instructions. 5 ticks a bit: .div 2 = 6 MHz.
; check: {"kind":"spi_ctrl","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"mode":3,"order":"msb","per":1,"push":true}
.div 2
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
        set cs, 1       side 1
next:   pull            side 1
        ld x, 7         side 1
        set cs, 0       side 1
bit:    out mosi, msb   side 0 [1]   ; leading edge: both sides show their next bit
        set cs, 0       side 1       ; trailing edge: the device samples MOSI
        in miso, msb    side 1       ; MISO, shown at the leading edge
        jmp x--, bit    side 1
        push            side 1
        set cs, 1       side 1
        jmp next        side 1
