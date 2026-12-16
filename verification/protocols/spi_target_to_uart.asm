; Translator: SPI in (the chip is the target, mode 0) -> UART out (8N1, 115,385 baud). No host.
; The controller must leave 250 ticks (108 us) between bytes: one engine cannot listen while
; it sends (measured: 200 fails).
; check: {"kind":"xlate","src":{"kind":"spi_ctl","pins":{"sck":0,"mosi":1,"miso":2,"cs":3},"half":6,"gap":300},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}}
.div 26
.pin sck 0
.pin mosi 1
.pin cs 3
.pin tx 4
        set tx, 1
start:  wait 1, cs
        wait 0, cs
        ld x, 7
bit:    wait 1, sck
        in mosi, msb
        wait 0, sck
        jmp x--, bit
        mov osr, isr
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp start
