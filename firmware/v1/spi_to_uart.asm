; SPI to UART: exchange a byte as SPI controller (mode 0, highest bit first), then send the
; byte that came back on UART (8N1, lowest bit first). No host: the byte sent on MOSI counts
; down 0, 255, 254 ... 1, 0, so with MOSI wired to MISO the UART shows that sequence.
; One tick = 37 clocks. UART bit = 14 ticks: 60 MHz / 37 / 14 = 115,830 baud (+0.55%).
; SPI bit = 5 ticks: SCK = 60 MHz / 37 / 5 = 324 kHz. With side-set, delays stop at 15.
.div 37
.side sck 4
.pin tx 0
.pin mosi 5
.pin miso 6
.pin cs 7

        set tx, 1               side 0          ; UART idle high
start:  set cs, 0               side 0          ; select
        mov osr, y              side 0          ; byte to send
        ld x, 7                 side 0
bit:    out mosi, msb           side 0 [2]      ; MOSI moves, 3 ticks to settle (SCK low)
        in miso, msb            side 1          ; read MISO with SCK high
        jmp x--, bit            side 1
        set cs, 1               side 0          ; deselect
        mov osr, isr            side 0          ; the SPI byte becomes the UART byte
        set tx, 0               side 0 [13]     ; start bit
        out tx, lsb, rep        side 0 [13]     ; 8 data bits
        set tx, 1               side 0 [13]     ; stop bit
        jmp y--, start          side 0          ; next byte: y - 1
        mov y, 255              side 0          ; after 0 comes 255
        jmp start               side 0
