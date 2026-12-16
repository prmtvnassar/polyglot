; SPI controller, mode 0, 16-bit frames: two bytes per select (DACs, MAX7219 display drivers, motor
; drivers). Both received bytes go to the host.
; check: {"kind":"spi_ctrl","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"mode":0,"order":"msb","per":2,"push":true}
.div 2
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
        set cs, 1       side 0
next:   pull            side 0
        ld y, 1         side 0
        set cs, 0       side 0
byte:   ld x, 7         side 0
bit:    out mosi, msb   side 0 [1]
        set cs, 0       side 1
        in miso, msb    side 1
        jmp x--, bit    side 1
        push            side 0
        jmp y--, more   side 0
        set cs, 1       side 0
        jmp next        side 0
more:   pull            side 0
        jmp byte        side 0
