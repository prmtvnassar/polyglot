set -e
export PATH=$HOME/oss-cad-suite/bin:$PATH
V=$(pwd)
iverilog -g2012 -o $V/viz.vvp $V/tb_viz.v $V/../lab/te16_core.v
for d in $V/run/*/; do
  cd $d; read t n l lp < params.txt
  vvp -n $V/viz.vvp +div=3 +ticks=$t +ntx=$n +late=$l +loop=$lp > vvp.log
  echo "$(basename $d) clocks=$(wc -l < rtl.txt)"
done
