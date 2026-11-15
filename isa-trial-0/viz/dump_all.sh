# Step 1 of 2 (needs node): write the per-tick inputs and JS traces into run/<case>-check and run/<case>-viz.
# "check" runs replay the JS inputs exactly, so compare.js can diff them tick by tick.
# The uart_tx "viz" run makes the host byte arrive 40 clocks late, to show a pull stall.
cd "$(dirname "$0")"
for s in uart_tx uart_rx spi i2c; do
  for m in check viz; do
    d=run/$s-$m; mkdir -p $d
    late=0; [ $m = viz ] && [ $s = uart_tx ] && late=40
    read t n l lp < <(node viz_dump.js $s $d $late)
    [ $m = check ] && lp=0
    [ $l -gt 0 ] && t=$((t + l/3 + 2))
    echo "$t $n $l $lp" > $d/params.txt
  done
done
echo "dumped: $(ls run | tr '\n' ' ')"
