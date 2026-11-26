; I2C controller: read N bytes starting at a register, 100 kHz
;   START, address+write, register, START again, address+read, N bytes, STOP
; The host sends three bytes: (address << 1), register, (address << 1) | 1
; The host gets back: the N bytes, then one status byte (0 = everything acknowledged).
; If the target does not acknowledge, the host gets only a status byte that is not 0.
; To read a different number of bytes, change the "ld y" at the label "read".
; 60 MHz / 60 = 1 MHz ticks. SCL low 5 ticks + high 5 ticks = 100 kHz.
.div 60
.pin scl 0
.pin sda 1

        set scl, z
        set sda, z
start:  ld y, 3                 ; 3 = address, one register byte, address again
        pull                    ; address + write
        set sda, 0      [4]     ; START: SDA falls while SCL is high
        set scl, 0

; ---- send one byte, then read the acknowledge bit ----
wbyte:  ld x, 7
wbit:   out sda, msb, od [2]    ; SCL low: put the bit on SDA
        set scl, z
        wait 1, scl     [3]     ; wait until SCL really is high, then hold
        set scl, 0
        jmp x--, wbit
        set sda, z      [2]     ; 9th clock: let go so the target can answer
        set scl, z
        wait 1, scl     [2]
        in sda, msb             ; 0 = acknowledged, 1 = not; also sets b
        set scl, 0
        jmp b, stop             ; not acknowledged: give up
        jmp y--, next           ; more to send? (falls through after the 3rd byte)

; ---- read N bytes ----
read:   ld y, 1                 ; N - 1  (1 = read two bytes)
rbyte:  set sda, z      [1]     ; let go so the target can drive SDA
        ld x, 7
rbit:   set scl, z
        wait 1, scl     [2]
        in sda, msb             ; sample while SCL is high
        set scl, 0      [3]
        jmp x--, rbit
        push                    ; byte -> host
        jmp y--, ack            ; more bytes wanted: acknowledge
        set scl, z              ; last byte: leave SDA released (not acknowledged)
        wait 1, scl     [3]
        set scl, 0      [1]     ; keep SCL low for 5 ticks before the STOP

stop:   set sda, 0      [2]     ; SDA low while SCL is low...
        set scl, z
        wait 1, scl     [3]
        set sda, z      [4]     ; STOP: SDA rises while SCL is high
        push                    ; status byte -> host
        jmp start

ack:    set sda, 0      [2]     ; pull SDA low = "send me another byte"
        set scl, z
        wait 1, scl     [3]
        set scl, 0
        jmp rbyte

; ---- after an acknowledged byte in the send phase ----
next:   jmp y--, more           ; after the address: just send the next byte
        set sda, z      [2]     ; after the register: START again
        set scl, z
        wait 1, scl     [3]
        set sda, 0      [4]
        set scl, 0
more:   pull
        jmp wbyte
