; UART receive, 8N1, lowest bit first, 115,385 baud. Each byte to the host.
; check: {"kind":"uart_rx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}
.div 26
.pin rx 0
start:  wait 0, rx      [29]    ; seen 2 ticks late; first sample 1.5 bits after the edge
        in rx, lsb, rep [19]    ; 8 bits, one instruction
        push
        wait 1, rx              ; stop bit
        jmp start
