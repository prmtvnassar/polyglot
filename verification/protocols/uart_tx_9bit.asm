; UART send, 9-bit multidrop (RS-485 networks): the 9th bit is 1 on the address byte, 0 on data.
; Host sends: count - 1, address, data bytes. OSR is 8 bits, so the 9th bit is a separate `set`.
; check: {"kind":"uart_tx","pin":0,"fmt":{"bits":8,"parity":"any","stop":1,"T":20},"host":[2,66,1,2,3,0,90,165],"expect":[66,1,2,3,90,165],"ninth":[1,0,0,0,1,0]}
.div 26
.pin tx 0
        set tx, 1
next:   pull x
        pull                    ; address
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [19]    ; 9th bit 1: address
        set tx, 1       [19]    ; stop
data:   pull
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 0       [19]    ; 9th bit 0: data
        set tx, 1       [19]
        jmp x--, data
        jmp next
