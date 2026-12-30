#!/bin/sh
# systemd-box.sh - a private systemd, to run one real unit inside the lab VM.
#
#   systemd-box.sh start             boot a second systemd in new PID and mount
#                                    namespaces; it shares the network
#   systemd-box.sh run COMMAND...    run COMMAND inside (systemctl, journalctl)
#   systemd-box.sh stop
#
# The init of the VM is not systemd, so without this the sandbox directives of a
# unit could only be read, not executed. On a real system, skip this script.
# SPDX-License-Identifier: BSD-3-Clause
B=/tmp/wifi/box
case ${1:-} in
start)
    mkdir -p "$B"
    # Shared mounts: systemd hands credentials to a unit through propagation
    cat > "$B/init" <<'EOF'
mount --make-rshared /
mount -t tmpfs -o mode=0755 tmpfs /run
mkdir -p /run/systemd/system /run/lock
printf '[Unit]\nDescription=Lab box\n' > /run/systemd/system/box.target
exec /usr/lib/systemd/systemd --system --unit=box.target
EOF
    env container=lxc unshare --fork --pid --mount --mount-proc sh "$B/init" > "$B/log" 2>&1 &
    i=0
    until pid=$(pgrep -f 'systemd --system --unit=box.target' | tail -1) && [ -n "$pid" ] &&
            nsenter -t "$pid" -m -p systemctl is-active -q box.target 2>/dev/null; do
        i=$((i + 1)); [ "$i" -lt 150 ] || { echo "systemd-box: no systemd" >&2; cat "$B/log" >&2; exit 1; }
        sleep 0.2
    done
    echo "$pid" > "$B/pid" ;;
run) shift; exec nsenter -t "$(cat "$B/pid")" -m -p "$@" ;;
stop) kill -s RTMIN+4 "$(cat "$B/pid")" ;;          # SIGRTMIN+4: power off
*) sed -n '2,11s/^# \{0,1\}//p' "$0"; exit 2 ;;
esac
