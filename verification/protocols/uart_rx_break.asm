; UART receive with break / framing-error detection: pushes the byte, then the level of the stop bit
; (1 = fine, 0 = framing error or a BREAK, as used by LIN and DMX).
; check: {"kind":"uart_rx_break","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":20}}
.div 26
.pin rx 0
start:  wait 0, rx      [29]
        in rx, lsb, rep [19]
        wait 1, rx, 1           ; b = stop bit, without disturbing ISR
        push
        push b
        wait 1, rx              ; a break holds the line low: wait it out
        jmp start
