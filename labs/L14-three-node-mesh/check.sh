#!/bin/sh
# Check the results of L14. Reads only what the learner's run wrote to $OUT.
# shellcheck disable=SC2016
. labs/common/check-lib.sh
n2=$(sed -n 's/^n2=//p' "$OUT/nodes.txt") n3=$(sed -n 's/^n3=//p' "$OUT/nodes.txt")
t=$(cat "$OUT/removed-at.txt" 2>/dev/null)
export n2 n3 t
criterion "n1 has two established peers" sh -c '
    [ "$(grep -c "plink:.*ESTAB" "$OUT/peers-n1.txt")" -eq 2 ]'
criterion "with n2 present, the path from n1 to n3 goes through n2 (10 samples or more)" \
    awk -F '\t' -v t="$t" -v h="$n2" 't && $1 < t && $2 == h { n++ } END { exit n < 10 }' "$OUT/next-hop.tsv"
criterion "n2 forwarded unicast frames" sh -c '[ "$(cat "$OUT/n2-forwarded.txt")" -ge 50 ]'
criterion "from 6 s after its removal, n2 is never the next hop and the path is direct" \
    awk -F '\t' -v t="$t" -v g="$n2" -v d="$n3" '
        t && $1 > t + 6 { if ($2 == d) n++; if ($2 == g) bad = 1 } END { exit bad || n < 10 }' "$OUT/next-hop.tsv"
criterion "n1 reaches n3 again after the change" \
    awk -F '[][]' -v t="$t" 't && /time=/ && $2 > t + 6 { n++ } END { exit n < 20 }' "$OUT/ping.txt"
verdict
