#!/bin/sh
# wmediumd-demo.sh - model the radio medium between two hwsim radios with
# wmediumd, so signal and loss are realistic instead of ideal. Needs root and
# the wmediumd binary; prints a note and exits 0 if wmediumd is absent.
set -eu

if ! command -v wmediumd >/dev/null 2>&1; then
    echo "wmediumd not installed - skipping (install 'wmediumd' to run this)"
    exit 0
fi

echo "## reload hwsim with 2 radios"
rmmod mac80211_hwsim 2>/dev/null || true
modprobe mac80211_hwsim radios=2

mac0=$(cat /sys/class/ieee80211/phy0/macaddress)
mac1=$(cat /sys/class/ieee80211/phy1/macaddress)
echo "phy0 =$mac0  phy1 =$mac1"

cfg=$(mktemp /tmp/wmediumd.XXXXXX.cfg)
cat > "$cfg" <<EOF
ifaces : {
    ids = [ "$mac0", "$mac1" ];
};
model : {
    type = "path_loss";
    positions = ( (0.0, 0.0), (30.0, 0.0) );
    tx_powers = ( 15.0, 15.0 );
    model_name = "log_distance";
    path_loss_exp = 3.5;
    xg = 0.0;
};
EOF

echo
echo "## wmediumd config"
cat "$cfg"

echo
echo "## start wmediumd on the hwsim netlink family for 3 s"
wmediumd -c "$cfg" >/tmp/wmediumd.log 2>&1 &
wm=$!
sleep 3
kill "$wm" 2>/dev/null || true
echo "-- wmediumd log --"
cat /tmp/wmediumd.log
rm -f "$cfg"
