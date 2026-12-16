; DMX512 controller (stage lighting): BREAK of 103 us, MARK AFTER BREAK of 8.8 us, start code 0,
; then the slots, each 8N2 at 250,000 baud. Host sends: slot count - 1, then the slot values.
; There is no call/return, so the frame code is written twice (start code and slots).
; check: {"kind":"break_frames","pin":0,"fmt":{"bits":8,"parity":"none","stop":2,"T":20},"packets":[[1,2,3,255,0,128],[17,34]],"first":0,"breakUs":88,"markUs":8}
.div 12
.pin tx 0
        set tx, 1
packet: pull x                  ; slots - 1
        set tx, 0               ; BREAK
        ld y, 15
brk:    jmp y--, brk    [31]    ; 16 x 32 ticks: 2 + 512 ticks = 102.8 us
        set tx, 1       [31]    ; MARK AFTER BREAK: 32 + 11 + 1 (the mov) = 44 ticks = 8.8 us
        set tx, 1       [10]
        mov osr, 0              ; start code
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [31]    ; 2 stop bits
        set tx, 1       [7]
slot:   pull
        set tx, 0       [19]
        out tx, lsb, rep [19]
        set tx, 1       [31]
        set tx, 1       [7]
        jmp x--, slot
        jmp packet
