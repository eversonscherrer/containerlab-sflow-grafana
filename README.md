# Leaf-spine lab with sFlow telemetry and Grafana

The multivendor lab from [containerlab-leaf-spine](https://github.com/eversonscherrer/containerlab-leaf-spine), now with **sFlow** enabled on every device and a live **Grafana** dashboard.
It is a first step toward network telemetry that a scheduler or an agent could act on.

```mermaid
flowchart LR
    subgraph fabric["Fabric (containerlab)"]
        SRL["SR Linux<br/>spine1, leaf1, leaf2<br/>native sFlow"]
        FRR["FRR<br/>spine2, border-leaf<br/>hsflowd"]
        HOST["Hosts<br/>tc1, tc2, client<br/>hsflowd (sidecar)"]
    end
    RT["sFlow-RT<br/>collector<br/>:8008"]
    PROM["Prometheus<br/>:9090"]
    GRAF["Grafana<br/>:3000"]
    SRL -- "sFlow UDP 6343" --> RT
    FRR -- "sFlow UDP 6343" --> RT
    HOST -- "sFlow UDP 6343" --> RT
    RT -- "metrics" --> PROM
    PROM --> GRAF
```

Grafana does not receive sFlow directly. **sFlow-RT** receives the datagrams and computes rates and flows, **Prometheus** stores the time series, and **Grafana** draws the dashboard.

## What each device sends

| Device | sFlow agent | Interface counters | Packet samples (flows) |
|---|---|---|---|
| spine1, leaf1, leaf2 (SR Linux 25.3.3) | native | yes | **no** (see below) |
| spine2, border-leaf (FRR 10.6) | `hsflowd` from the `sflow/clab-frr` image | yes | yes |
| tc1, tc2, client | `hsflowd` sidecar (`sflow/host-sflow`) | yes | yes |

**About SR Linux:** in this setup (a container on Docker Desktop, with a software data plane), SR Linux exports interface counters over sFlow but sent no packet samples, even with sFlow enabled on its interfaces. That is why the hosts also run an agent: flows stay visible whichever spine ECMP picks. On SR Linux hardware, the switch itself would provide the samples.

## Running it

Requires Docker Desktop. The lab runs 17 containers and uses about 5.5 GB of memory.

```bash
./clab.sh deploy             # start the fabric and the monitoring stack (~1 min until BGP is up)
./test.sh                    # connectivity checks: BGP, ECMP, ping, traceroute, iperf3
./traffic.sh mixed           # generate traffic for the dashboard
./clab.sh destroy --cleanup  # stop and remove everything
```

| Web UI | Address |
|---|---|
| Grafana dashboard "Leaf-spine lab: sFlow telemetry" | http://localhost:3000/d/lab-sflow (no login) |
| Prometheus | http://localhost:9090 |
| sFlow-RT (agents, flows, metrics) | http://localhost:8008 |

## Traffic scenarios (`traffic.sh`)

| Scenario | What to watch on the dashboard |
|---|---|
| `mixed` | Three flows at once: tc1→tc2 (TCP), client→tc1 (TCP 15 Mb/s), tc2→client (UDP 10 Mb/s). They appear under **Top flows**. |
| `ecmp` | tc1→tc2 with 8 parallel flows. **ECMP** shows which spine they take. |
| `failover` | tc1→tc2. At 40 s the script takes down the link of the spine carrying the traffic, and restores it at 80 s. **ECMP** shows the traffic moving to the other spine. |
| `stop` | Stops the iperf3 clients. |

Graphs lag by about 20 s: agents send counters every 10 s, and Prometheus scrapes every 10 s.

## The dashboard

| Panel | Source |
|---|---|
| Devices sending sFlow, total spine traffic, errors + discards, active flows | summary |
| ECMP: traffic leaving each spine | interface counters |
| Top flows (source → destination) | packet samples |
| Inbound traffic per interface | counters, labeled `device interface ← peer` |
| Interfaces now | table with in, out, errors and discards for every port |

The **Device** selector at the top filters the interface panels.

## Readable labels

sFlow-RT exports each interface with the agent IP and a numeric `ifindex`. SR Linux does not send interface names (for example, `ethernet-1/49` arrives as `1589246`).
[monitoring/prometheus.yml](monitoring/prometheus.yml) is generated from the topology and adds three labels to every metric:

| Label | Example | Source |
|---|---|---|
| `device` | `leaf1` | each node's fixed management IP (`mgmt-ipv4` in the topology) |
| `interface` | `ethernet-1/49` | `ifname` when the agent sends it; otherwise the mapped SR Linux `ifindex` |
| `peer` | `spine1` | the topology links |

For flows, IP addresses become host names (`src_host`, `dst_host`) and protocol numbers become `tcp`, `udp` or `icmp`.

## Files

| File | Purpose |
|---|---|
| `sflow-lab.clab.yml` | Topology: fabric, sFlow sidecars and monitoring stack |
| `configs/*.cli` | SR Linux configs, with the `system sflow` block at the end |
| `configs/frr-sflow-start.sh` | FRR node startup: starts hsflowd without rewriting `frr.conf` |
| `monitoring/prometheus.yml` | sFlow-RT scraping and label mapping |
| `monitoring/grafana/` | Data source and dashboard, provisioned automatically |
| `traffic.sh` | Traffic scenarios |
| `test.sh`, `clab.sh` | Same as in the leaf-spine lab |

## Notes

- SR Linux is pinned to 25.3.3: releases 25.10 and 26.x do not boot on Docker Desktop for Mac.
- The `sflow/clab-frr` image ships FRR 10.6 (the original lab uses 10.2.1). Its `/start.sh` rewrites `frr.conf`, so it is replaced by `configs/frr-sflow-start.sh`.
- The sampling rate is high (1 in 100 packets) because the lab carries little traffic. Production networks typically use 1 in 1,000 to 1 in 10,000.
- sFlow-RT is free to use but not open source.
