; DHT22 / AM2302 temperature and humidity sensor (one open-drain wire): per host byte, pull the line
; low 1.3 ms, let go, follow the sensor's 80 us low / 80 us high answer, then read 40 bits: each is
; 50 us low then 26 us (0) or 70 us (1) high, sampled 40 us into the high. Five bytes to the host.
; 5 us ticks: at 10 us the 4 ticks spent between bytes plus the 2-tick input delay overrun the
; sensor's 50 us low, and the next bit is sampled late (found by the test).
; check: {"kind":"dht","pin":0}
.div 300
.pin d 0
        set d, z
next:   pull
        set d, 0
        ld x, 7
st:     jmp x--, st     [31]    ; 1.28 ms low
        set d, z        [2]     ; let go; wait out the 2-tick input delay, or the old low counts as the answer
        wait 0, d               ; sensor answers low...
        wait 1, d               ; ...then high
        wait 0, d               ; first bit's low
        ld y, 4
byte:   ld x, 7
bit:    wait 1, d       [7]
        in d, msb               ; 40 us into the high: still high = 1
        wait 0, d
        jmp x--, bit
        push
        jmp y--, byte
        wait 1, d               ; the sensor lets go, or the next start pulse runs into its last low
        jmp next
