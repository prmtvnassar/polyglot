; UART receive, inverted levels (idle low). The line is read into b with a 1-tick timed wait and the
; opposite bit is shifted in from one of two pins held at 0 and 1 (there is no "in inverted").
; check: {"kind":"uart_rx","pin":0,"fmt":{"bits":8,"parity":"none","stop":1,"inv":true,"T":20}}
.div 26
.pin rx 0
.pin zero 6
.pin one 7
        set zero, 0
        set one, 1
start:  ld x, 7
        wait 1, rx      [29]
bit:    wait 1, rx, 1           ; b = line level
        jmp b, low
        in one, lsb             ; line low = data 1
        jmp x--, gap
        jmp done
low:    in zero, lsb
        jmp x--, gap
done:   push
        wait 0, rx
        jmp start
gap:    jmp bit         [15]    ; 1 + 1 + 1 + 1 + 16 = 20
