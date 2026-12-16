; Translator: SPI flash in -> UART out: one Read command (03, address 000000), then the flash streams
; byte after byte under one select while each goes out as UART (8N1, 115,385 baud). No host.
; A flash chip needs this shape: a command first, then many bytes in one select.
; check: {"kind":"xlate","src":{"kind":"flash","pins":{"sck":0,"mosi":1,"miso":2,"cs":3}},"dst":{"kind":"uart","pin":4,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}}
.div 26
.pin sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
.pin tx 4
        set sck, 0
        set cs, 1
        set tx, 1
        set cs, 0
        mov osr, 3              ; Read
        ld y, 3                 ; command + 3 address bytes
cmd:    ld x, 7
cbit:   out mosi, msb
        set sck, 1
        set sck, 0
        jmp x--, cbit
        mov osr, 0              ; address bytes: 0
        jmp y--, cmd
        set mosi, 0
data:   ld x, 7
dbit:   set sck, 1
        in miso, msb            ; the flash changed MISO at the last fall; seen 2 ticks late
        set sck, 0      [1]
        jmp x--, dbit
        mov osr, isr
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]
        jmp data
