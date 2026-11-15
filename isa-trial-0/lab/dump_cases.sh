# Step 1 of 2 (needs node): run the JS model on five cases and write their inputs and traces into run/<case>/.
cd "$(dirname "$0")"
mkdir -p run
for c in uart_tx uart_rx spi i2c i2c_nack; do
  mkdir -p run/$c
  echo "$c $(node dump_case.js $c run/$c)"
done > run/cases.txt
cat run/cases.txt
