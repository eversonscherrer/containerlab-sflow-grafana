#!/bin/sh
# Startup for the FRR nodes: start the sFlow agent (hsflowd), then FRR with OUR frr.conf.
# Replaces the sflow/clab-frr image's /start.sh, which would rewrite frr.conf.
#   COLLECTOR   sFlow-RT IP address
#   SFLOW_DEVS  data interfaces to sample (e.g. "eth1 eth2")
#   SAMPLING    sample 1 in N packets (default 100, high for a low-traffic lab)
#   POLLING     interface counter interval in seconds (default 10)

CONF=/etc/hsflowd.conf
{
  echo "sflow {"
  echo "  agent.cidr = 172.20.30.0/24"
  echo "  sampling = ${SAMPLING:-100}"
  echo "  sampling.bps_ratio = 0"
  echo "  polling = ${POLLING:-10}"
  echo "  collector { ip = ${COLLECTOR} }"
  for dev in $SFLOW_DEVS; do echo "  pcap { dev = $dev }"; done
  echo "}"
} > $CONF

# Data interfaces only exist after containerlab creates the links;
# the topology's "touch /tmp/initialized" exec runs after that.
(
  while [ ! -f /tmp/initialized ]; do sleep 1; done
  /usr/sbin/hsflowd
) &

exec /usr/lib/frr/docker-start
