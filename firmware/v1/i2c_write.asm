; I2C controller write: START, the bytes, STOP. Host sends: byte count (1-255, the address byte
; counts), (address << 1), the data. Host gets: one status byte, 0 = every byte acknowledged.
; SCL low 6 + high 4 ticks: .div 6 = 1 MHz, .div 15 = 400 kHz, .div 60 = 100 kHz.
.div 6
.side scl 0 od
.pin sda 1

start:  pull y           side 1
        jmp y--, go      side 1         ; count - 1
go:     set sda, 0       side 1 [3]     ; START
byte:   pull             side 0
        ld x, 7          side 0
bit:    out sda, msb, od side 0 [4]
        wait 1, scl      side 1 [1]     ; the target may hold SCL low
        jmp x--, bit     side 0
        set sda, z       side 0 [4]     ; 9th clock: the target answers
        wait 1, scl      side 1
        in sda, msb      side 1         ; b = 1: refused
        jmp b, stop      side 0
        jmp y--, byte    side 0
stop:   set sda, 0       side 0 [4]
        wait 1, scl      side 1 [2]
        set sda, z       side 1 [5]     ; STOP
        push             side 1         ; status
        jmp start        side 1
