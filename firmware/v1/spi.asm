; SPI controller, mode 0, highest bit first. Host sends: byte count (1-255), then the bytes.
; Host gets: one byte per byte sent. One bit = 4 ticks: SCK = 60 MHz / div / 4.
; MISO reaches the engine 3 clocks late, so each in reads the bit before and the in after the
; loop reads bit 0. More settling time: add a tick there and to the clock's high half.
.div 1
.side sck 0
.pin mosi 1
.pin miso 2
.pin cs 3

start:  set cs, 1       side 0          ; deselect
        pull y          side 0
        jmp y--, go     side 0          ; count - 1
go:     set cs, 0       side 0
        ld x, 7         side 0
byte:   pull            side 0
bit:    out mosi, msb   side 0 [1]
        in miso, msb    side 1
        jmp x--, bit    side 1
        ld x, 7         side 0 [1]
        in miso, msb    side 0          ; bit 0
        push            side 0
        jmp y--, byte   side 0
        jmp start       side 0
