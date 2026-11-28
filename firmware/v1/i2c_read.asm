; I2C controller read from a register: START, address + write, register, repeated START,
; address + read, N bytes, STOP. Host sends: (address << 1), register, (address << 1) | 1, N (1-255).
; Host gets: the N bytes, then a status byte (0 = all acknowledged). If the target refuses, only the
; status (not 0), and the host drops the rest of that transfer. Speeds as i2c_write.asm.
.div 6
.side scl 0 od
.pin sda 1

start:  pull             side 1         ; address + write
        ld y, 3          side 1         ; 3 bytes to send; y counts down twice per byte (next)
        set sda, 0       side 1 [3]     ; START
        jmp wbits        side 0

wbyte:  pull             side 0
wbits:  ld x, 7          side 0
wbit:   out sda, msb, od side 0 [4]
        wait 1, scl      side 1 [1]
        jmp x--, wbit    side 0
        set sda, z       side 0 [4]     ; 9th clock
        wait 1, scl      side 1
        in sda, msb      side 1         ; b = 1: refused
        jmp b, stop      side 0
        jmp y--, next    side 0         ; after byte 3, y is 0: read

read:   pull y           side 0         ; N
        jmp y--, rbyte   side 0         ; N - 1
rbyte:  set sda, z       side 0
        ld x, 7          side 0 [3]
rbit:   wait 1, scl      side 1
        in sda, msb      side 1
        jmp x--, rbit    side 0 [5]
        push             side 0
        jmp y--, ack     side 0
        wait 1, scl      side 1 [3]     ; last byte: SDA let go = no more
        ld x, 0          side 0         ; SCL falls before SDA moves

stop:   set sda, 0       side 0 [4]
        wait 1, scl      side 1 [2]
        set sda, z       side 1 [5]     ; STOP
        push             side 1         ; status
        jmp start        side 1

ack:    set sda, 0       side 0 [3]
        wait 1, scl      side 1 [1]
        jmp rbyte        side 0

next:   jmp y--, wbyte   side 0         ; after the address: send the register
        set sda, z       side 0 [4]     ; after the register: repeated START
        wait 1, scl      side 1 [3]
        set sda, 0       side 1 [3]
        jmp wbyte        side 0
