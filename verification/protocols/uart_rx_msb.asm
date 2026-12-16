; UART receive, 8N1, highest bit first.
; check: {"kind":"uart_rx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"order":"msb","T":20}}
.div 26
.pin rx 0
start:  wait 0, rx      [29]
        in rx, msb, rep [19]
        push
        wait 1, rx
        jmp start
