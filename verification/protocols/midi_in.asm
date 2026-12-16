; MIDI in: 31,250 baud 8N1, every byte to the host.
; check: {"kind":"uart_rx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"T":20},"bytes":[144,60,100,128,60,0,176,7,127,192,5,248]}
.div 96
.pin rx 0
start:  wait 0, rx      [29]
        in rx, lsb, rep [19]
        push
        wait 1, rx
        jmp start
