#!/bin/sh
# L18: run the test bed with the configuration files of solution/.
# SPDX-License-Identifier: BSD-3-Clause
set -eu
CONF=$LAB/solution
# shellcheck source=labs/L18-sae-eap-tls/testbed.sh
. "$LAB/testbed.sh"
