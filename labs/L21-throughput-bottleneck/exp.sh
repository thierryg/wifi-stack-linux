#!/bin/sh
# exp.sh - TEMPORARY cgroup diagnosis + cap test. Not a deliverable.
: "${LAB:?}" "${OUT:?}"
. labs/common/env.sh
S=/tmp/wifi/l21; T=${SECONDS_PER_RUN:-3}; mkdir -p "$S"
R=/sys/fs/cgroup

echo "=== mount ==="; mount | grep cgroup
echo "=== R/cgroup.controllers ==="; cat "$R/cgroup.controllers"
echo "=== R/cgroup.subtree_control (before) ==="; cat "$R/cgroup.subtree_control"
echo "=== where am I ==="; cat /proc/self/cgroup
echo "=== try enable +cpu at R ==="; (echo +cpu > "$R/cgroup.subtree_control") 2>&1; echo "rc=$?"
echo "=== R/cgroup.subtree_control (after) ==="; cat "$R/cgroup.subtree_control"
mkdir -p "$R/l21" 2>&1
echo "=== l21/cgroup.controllers ==="; cat "$R/l21/cgroup.controllers" 2>&1
echo "=== try write l21/cpu.max ==="; (echo "25000 100000" > "$R/l21/cpu.max") 2>&1; echo "rc=$?"
echo "=== l21/cpu.max ==="; cat "$R/l21/cpu.max" 2>&1

# If cpu.max now works, do a quick cap test on A and D.
if [ -w "$R/l21/cpu.max" ]; then
  iperf_capped() {
    echo "$1 100000" > "$R/l21/cpu.max"
    [ -f "$S/iperf.pid" ] && tr -d '\0' < "$S/iperf.pid" > "$R/l21/cgroup.procs" 2>/dev/null
    CGP="$R/l21/cgroup.procs" T="$T" timeout $((T + 20)) sh -c 'echo $$ > "$CGP"; exec iperf3 -c 10.21.0.1 -t "$T" -O 1 -P 1 -J' > "$S/iperf.json" 2>/dev/null
    jq -r '(.end.sum_received.bits_per_second // 0)/1e6*100|round/100' "$S/iperf.json" 2>/dev/null
    [ -f "$S/iperf.pid" ] && tr -d '\0' < "$S/iperf.pid" > "$R/cgroup.procs" 2>/dev/null
  }
  iperf_plain() { timeout $((T + 20)) iperf3 -c 10.21.0.1 -t "$T" -O 1 -P 1 -J > "$S/iperf.json" 2>/dev/null; jq -r '(.end.sum_received.bits_per_second // 0)/1e6*100|round/100' "$S/iperf.json" 2>/dev/null; }
  echo "scenario,candidate,mbps"
  for s in A D; do
    sh "$LAB/scenario.sh" start "$s" >/dev/null 2>&1
    for r in 1 2 3; do echo "$s,base,$(iperf_plain)"; done
    for q in 40000 25000 15000 8000; do for r in 1 2; do echo "$s,cap${q},$(iperf_capped $q)"; done; done
    sh "$LAB/scenario.sh" stop >/dev/null 2>&1
  done
else
  echo "cpu.max NOT writable - cgroup cpu control unavailable"
fi
