; Translator: UART in (8N1, 115,385 baud) -> SPI out (mode 0, one byte per select). No host.
; Needs 2 idle bit times between input bytes (measured: 1 fails).
; Side-set would cut the delay limit to 15, too short for a UART bit here, so SCK uses plain `set`.
; check: {"kind":"xlate","src":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20},"gap":2},"dst":{"kind":"spi_dev","pins":{"sck":0,"mosi":1,"miso":2,"cs":3}}}
.div 26
.pin sck 0
.pin mosi 1
.pin cs 3
.pin rx 4
        set sck, 0
        set cs, 1
next:   wait 0, rx      [29]
        in rx, lsb, rep [19]
        mov osr, isr            ; the translation
        set cs, 0
        ld x, 7
bit:    out mosi, msb
        set sck, 1
        set sck, 0
        jmp x--, bit
        set cs, 1
        wait 1, rx
        jmp next
