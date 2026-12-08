; SPI to UART translator: read bytes from an SPI device and send each one out as UART, with no host
; in the loop. After start the host does nothing. This chip is the SPI controller (mode 0, highest
; bit first, one byte per select) and the UART sender (8N1, lowest bit first).
; One SPI bit = 8 ticks, one UART bit = 20 ticks.
; .div 1: SPI 7.5 MHz, UART 3,000,000 baud.  .div 26: SPI 288 kHz, UART 115,385 baud.
.div 1
.pin sck 0
.pin mosi 1
.pin miso 2
.pin cs 3
.pin tx 4

        set sck, 0
        set mosi, 0
        set cs, 1
        set tx, 1               ; UART line idles high
next:   set cs, 0               ; select the SPI device
        ld x, 7
bit:    set mosi, 0     [1]     ; clock low; nothing to tell the device
        set sck, 1      [1]     ; rising edge
        in miso, msb    [1]     ; one bit from the device into isr
        set sck, 0              ; falling edge: the device shows its next bit
        jmp x--, bit
        set cs, 1               ; one byte received
        mov osr, isr            ; the translation: received byte -> send register
        set tx, 0       [19]    ; UART start bit
        out tx, lsb, rep [19]   ; 8 data bits
        set tx, 1       [19]    ; stop bit
        jmp next
