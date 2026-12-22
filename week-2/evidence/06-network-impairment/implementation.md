# Stage 6: Network Impairment

## 1. Objective

The objective of this stage was to introduce realistic network impairments into the IPsec testbed using Linux `tc netem`.

We configured:
- 200 ms network delay
- 10% packet loss

We then tested connectivity through the IPsec tunnel, captured IKE and ESP traffic, and examined strongSwan logs to identify IKE retransmissions.

## 2. Steps / Implementation

### Step 1: Inspect the router interfaces

Before applying network impairment, we inspected the interfaces inside the router namespace (`ns3`).

```bash
sudo ip netns exec ns3 ip -br link
```

The router had two interfaces:
- `r1`: connected towards `ns1`
- `r2`: connected towards `ns2`

We checked the existing queueing disciplines:

```bash
sudo ip netns exec ns3 tc qdisc show
```

Initially, both interfaces used the default `noqueue` discipline.

### Step 2: Apply network impairment

We used `tc netem` to introduce delay and packet loss on both router interfaces.

```bash
sudo ip netns exec ns3 tc qdisc add dev r1 root netem delay 200ms loss 10%

sudo ip netns exec ns3 tc qdisc add dev r2 root netem delay 200ms loss 10%
```

We verified that the configuration was applied:

```bash
sudo ip netns exec ns3 tc qdisc show
```

The output confirmed `delay 200ms loss 10%` on both `r1` and `r2`.

### Step 3: Test connectivity before bringing up the tunnel

We first tested basic connectivity between the two endpoint namespaces.

```bash
sudo ip netns exec ns1 ping -c 10 -W 3 10.0.2.1
```

This provided a baseline observation of packet loss and round-trip time under the configured impairment.

### Step 4: Start packet capture

Before initiating the IPsec tunnel, we started capturing traffic on the router namespace using `tcpdump`. This allowed us to capture the initial IKE handshake as well as subsequent IKE and ESP traffic.

```bash
mkdir -p week-2/captures

sudo ip netns exec ns3 tcpdump \
  -i any -nn -s 0 -U \
  -w week-2/captures/stage-6-network-impairment.pcap \
  'udp port 500 or udp port 4500 or ip proto 50'
```

The capture included:
- UDP port 500: IKE traffic
- UDP port 4500: IKE and ESP encapsulated using NAT-T
- IP protocol 50: native ESP traffic

We kept the capture running while establishing the tunnel and testing connectivity. After collecting the required traffic, we stopped `tcpdump` using `Ctrl+C`.

### Step 5: Load the strongSwan configuration

We loaded the connection definitions and secrets into the strongSwan daemons using the configuration files inside the repository.

```bash
sudo swanctl --load-all \
  --file week-2/config/ns1/swanctl.conf \
  --uri unix:///tmp/charon-ns1.vici

sudo swanctl --load-all \
  --file week-2/config/ns2/swanctl.conf \
  --uri unix:///tmp/charon-ns2.vici
```

The output confirmed that the `net-net` connection and IKE secret were loaded successfully.

We then initiated the Child SA from `ns1`:

```bash
sudo swanctl --initiate \
  --child net \
  --uri unix:///tmp/charon-ns1.vici
```

We verified the tunnel state at both endpoints:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici

sudo swanctl --list-sas --uri unix:///tmp/charon-ns2.vici
```

Both endpoints showed an established IKE SA and an installed Child SA.

### Step 6: Test connectivity through the tunnel

After establishing the tunnel, we tested connectivity again:

```bash
sudo ip netns exec ns1 ping -c 10 -W 3 10.0.2.1
```

This verified that traffic could still pass through the IPsec tunnel under network impairment.

### Step 7: Analyse the capture using TShark

First, we examined the protocol hierarchy:

```bash
tshark -r week-2/captures/stage-6-network-impairment.pcap \
  -q -z io,phs
```

This helped identify the number of IKE, UDP-encapsulated and ESP packets.

Next, we extracted IKE exchange information:

```bash
tshark -r week-2/captures/stage-6-network-impairment.pcap \
  -Y isakmp \
  -T fields \
  -e frame.number \
  -e frame.time_relative \
  -e ip.src \
  -e ip.dst \
  -e isakmp.exchangetype \
  -e isakmp.messageid
```

The exchange type values were interpreted as follows:

| Value | IKE exchange |
|---|---|
| 34 | IKE_SA_INIT |
| 35 | IKE_AUTH |
| 36 | CREATE_CHILD_SA |
| 37 | INFORMATIONAL |

This allowed us to examine the IKE exchanges and their message IDs in chronological order.

### Step 8: Examine strongSwan retransmission logs

We searched both endpoint logs for retransmission-related messages:

```bash
grep -inE 'retransmit|retransmission|retransmitting' \
  week-2/logs/ns1-charon.log \
  week-2/logs/ns2-charon.log | tail -40
```

Since these log files contained entries from earlier experiments, we narrowed the search to the relevant timestamps.

For the `ns2` retransmission:

```bash
grep -n -B 5 -A 5 \
  '2026-12-22 19:45:44.*retransmit 1 of request with message ID 5' \
  week-2/logs/ns2-charon.log
```

For the corresponding handling at `ns1`:

```bash
grep -n -B 5 -A 5 \
  '2026-12-22 19:45:45.*received retransmit of request with ID 5' \
  week-2/logs/ns1-charon.log
```

We also used a timestamp-based search to inspect the surrounding events:

```bash
grep -in -B 5 -A 5 '2026-12-22 19:45:4' \
  week-2/logs/ns1-charon.log \
  week-2/logs/ns2-charon.log
```

These commands helped correlate the retransmission at the initiating endpoint with the response handling at the other endpoint.

## 3. Observations / Outputs

### Network impairment

The `tc qdisc show` output confirmed that both router interfaces had:
- Delay: 200 ms
- Packet loss: 10%

In the preliminary 10-packet ping test, 8 packets were received, resulting in 20% observed packet loss.

### Tunnel connectivity

After establishing the IPsec tunnel, the 10-packet ping test received all 10 replies.

The measured RTT was:

```text
rtt min/avg/max/mdev = 416.816/426.225/432.658/5.012 ms
```

The average RTT of approximately 426 ms is consistent with the configured delay on both router egress interfaces. A request and its reply each encounter the delay on their respective router egress paths.

The 0% loss in this small ping sample does not contradict the configured 10% random loss. A short sample is not guaranteed to exhibit exactly the configured loss percentage.

### Packet capture analysis

The capture completed with:

```text
75 packets captured
75 packets received by filter
0 packets dropped by kernel
```

The protocol hierarchy showed:
- 4 IKE packets over UDP port 500
- 31 UDP-encapsulated packets over UDP port 4500
- 40 ESP packets

The capture contained IKE_SA_INIT, IKE_AUTH, CREATE_CHILD_SA and INFORMATIONAL exchanges.

### IKE retransmission

The `ns2` log showed that it sent an INFORMATIONAL request with message ID 5 and retransmitted it approximately four seconds later.

The sequence was:

1. `ns2` sent an INFORMATIONAL request with message ID 5 containing a Delete payload.
2. `ns2` retransmitted the request after not receiving the expected response.
3. `ns1` recognized the retransmitted request and sent its response again.
4. `ns2` received the INFORMATIONAL response and processed the deletion.

This confirmed that an IKE retransmission occurred during the experiment.

The retransmission happened during the exchange used to delete the old Child SA after a successful rekey. The configured packet loss is a plausible reason for the retransmission, but the logs alone do not establish exactly which packet was lost. Network delay can also contribute to retransmission timeouts.

## 4. Issues Faced & Fixes

### Issue 1: VICI socket connection failure

Initially, `swanctl` could not communicate with the `ns1` charon daemon through its VICI socket, even though the socket appeared to be listening.

**Fix:** We stopped the affected charon process, removed the stale socket, and restarted charon with the correct namespace-specific runtime setup. We then verified communication using:

```bash
sudo swanctl --stats --uri unix:///tmp/charon-ns1.vici
```

The statistics output confirmed that `swanctl` could communicate with charon.

### Issue 2: Configuration files were not loaded from the repository

Running `swanctl --load-all` without specifying a file caused it to use the default configuration directory instead of our repository configuration.

**Fix:** We used the `--file` option to explicitly specify each endpoint's configuration file.

During troubleshooting, we also tested loading only the connection definitions:

```bash
sudo swanctl --load-conns \
  --file week-2/config/ns1/swanctl.conf \
  --uri unix:///tmp/charon-ns1.vici

sudo swanctl --load-conns \
  --file week-2/config/ns2/swanctl.conf \
  --uri unix:///tmp/charon-ns2.vici
```

This was an intermediate diagnostic step. The final `--load-all --file` commands load both connection definitions and secrets, so separate `--load-conns` commands are not required in the normal procedure.

### Issue 3: Distinguishing retransmissions from duplicate capture observations

The capture was taken using `tcpdump -i any`, which can observe packets at multiple points on the router. Some packets appeared in pairs with similar packet details and approximately 200 ms spacing.

We did not classify every such pair as a retransmission. Instead, we correlated the packet capture with the strongSwan logs and identified the retransmission using the explicit retransmission messages and matching IKE message ID.

## 5. Screenshots

The following screenshots were saved in `week-2/evidence/06-network-impairment/`:

1. `01-netem-configuration.png` — Network impairment configuration on both router interfaces.
2. `02-network-loss-test.png` — Preliminary ping test showing packet loss.
3. `03-tunnel-connectivity.png` — Successful ping through the IPsec tunnel under impairment.
4. `04-ike-retransmission-ns2.png` — Retransmission observed in the `ns2` charon log.
5. `05-ike-retransmission-ns1.png` — Corresponding retransmission handling in the `ns1` charon log.

## Conclusion

In this stage, we introduced network delay and packet loss using `tc netem` and verified that the IPsec tunnel continued to pass traffic under the impaired conditions.

We captured and analysed IKE and ESP traffic using `tcpdump` and TShark. By correlating packet-capture information with strongSwan logs from both endpoints, we identified an actual IKE retransmission during the Child SA deletion exchange.

This stage demonstrated how network impairments can affect IKE communication and why packet captures and endpoint logs should be analysed together when diagnosing IPsec behaviour.