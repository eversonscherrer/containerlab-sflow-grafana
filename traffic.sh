#!/bin/zsh
# Generates traffic so the Grafana dashboard has something to show.
# Usage: ./traffic.sh mixed | ecmp | failover | stop
#   mixed     tc1->tc2 (TCP), client->tc1 (TCP 15M) and tc2->client (UDP 10M), for 120 s
#   ecmp      tc1->tc2 with 8 parallel flows for 120 s (see which spine they take)
#   failover  tc1->tc2 for 120 s; at 40 s it takes down the link of the spine carrying the traffic, at 80 s it restores it
#   stop      stops any running iperf3 clients
X() { docker exec clab-sflow-$1 "${@:2}"; }
start() { echo ">> $*"; X "$@" >/dev/null 2>&1 & }
# extra iperf3 server on client (tc1 and tc2 already run one)
X client sh -c 'pgrep iperf3 >/dev/null || iperf3 -s -D'
spine_bps() { curl -s --get http://localhost:9090/api/v1/query --data-urlencode "query=sum(sflow_ifoutoctets{device=\"$1\"})*8" |
  python3 -c 'import json,sys;r=json.load(sys.stdin)["data"]["result"];print(int(float(r[0]["value"][1])) if r else 0)'; }

case $1 in
  mixed)
    start tc1 iperf3 -c 192.168.21.10 -t 120
    start client iperf3 -c 192.168.11.10 -t 120 -b 15M
    start tc2 iperf3 -c 192.168.22.10 -u -t 120 -b 10M ;;
  ecmp)
    start tc1 iperf3 -c 192.168.21.10 -t 120 -P 8 ;;
  failover)
    start tc1 iperf3 -c 192.168.21.10 -t 120
    echo "waiting 40 s (watch the dashboard panel: ECMP: traffic leaving each spine)"; sleep 40
    if (( $(spine_bps spine1) > $(spine_bps spine2) )); then
      echo ">> traffic is on spine1: disabling spine1 ethernet-1/3 (link to leaf2)"
      printf '%s\n' "enter candidate" "set / interface ethernet-1/3 admin-state disable" "commit now" | docker exec -i clab-sflow-spine1 sr_cli -ed >/dev/null
      sleep 40; echo ">> restoring spine1 ethernet-1/3"
      printf '%s\n' "enter candidate" "set / interface ethernet-1/3 admin-state enable" "commit now" | docker exec -i clab-sflow-spine1 sr_cli -ed >/dev/null
    else
      echo ">> traffic is on spine2: taking down spine2 eth3 (link to leaf2)"
      X spine2 ip link set eth3 down; sleep 40
      echo ">> restoring spine2 eth3"; X spine2 ip link set eth3 up
    fi ;;
  stop)
    for n in tc1 tc2 client; do X $n pkill -f 'iperf3 -c' 2>/dev/null; done; echo "iperf3 clients stopped" ;;
  *) echo "Usage: $0 mixed | ecmp | failover | stop"; exit 1 ;;
esac
