; UART receive, 8N1, lowest bit first. Host gets: bytes.
; One bit = 20 ticks: baud = 60 MHz / div / 20. Sender clock may be about 5% off.
.div 1
.pin rx 0

start:  wait 0, rx      [29]    ; start bit, then 1.5 bits to the middle of bit 0
        in rx, lsb, rep [19]    ; 8 samples, one bit apart
        push
        wait 1, rx              ; line high again (stop bit), so a low line is not taken for a start
        jmp start
