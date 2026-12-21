# Stage 2: IKE Handshake and Packet Capture Analysis

## 1. Objective

Capture and analyze the IKEv2 tunnel establishment process between the endpoint namespaces `ns1` and `ns2` through the router namespace `ns3`.

The objectives were to:

- Capture packets on the router while the IPsec tunnel was being established.
- Identify the `IKE_SA_INIT` and `IKE_AUTH` exchanges.
- Identify ESP packets carrying protected traffic through the tunnel.
- Examine IKE SA and ESP Child SA Security Parameter Indexes (SPIs).
- Understand the relationship between the negotiated Security Associations and the captured packets.

The capture was performed on the router's `r1` interface, which connects the router to `ns1`.

## 2. Steps / Implementation

### Step 1: Restore the network and strongSwan environment

After restarting WSL, the Week 1 network namespaces were still present:

- `ns1`
- `ns2`
- `ns3`

However, the strongSwan daemon instances were no longer running, and their VICI sockets were unavailable.

The private runtime directories used by the two charon instances were also missing because they were stored under `/tmp`.

Recreated the directories:

```bash
sudo mkdir -p /tmp/tulip-run-ns1 /tmp/tulip-run-ns2

sudo chmod 755 /tmp/tulip-run-ns1 /tmp/tulip-run-ns2
```

Started the ns1 and ns2 charon instances in separate terminals using private mount namespaces.

**ns1:**

```bash
sudo env REPO="$PWD" ip netns exec ns1 unshare --mount --propagation private bash -c '
mount --bind /tmp/tulip-run-ns1 /run &&
export STRONGSWAN_CONF="$REPO/week-2/config/ns1/strongswan.conf" &&
exec /usr/lib/ipsec/charon
'
```

**ns2:**

```bash
sudo env REPO="$PWD" ip netns exec ns2 unshare --mount --propagation private bash -c '
mount --bind /tmp/tulip-run-ns2 /run &&
export STRONGSWAN_CONF="$REPO/week-2/config/ns2/strongswan.conf" &&
exec /usr/lib/ipsec/charon
'
```

Verified both instances using:

```bash
sudo swanctl --stats --uri unix:///tmp/charon-ns1.vici

sudo swanctl --stats --uri unix:///tmp/charon-ns2.vici
```

Both daemons responded successfully and reported:

```text
IKE_SAs: 0 total, 0 half-open
```

This confirmed that both daemons were running and no IKE SA was currently established.

### Step 2: Load the connection configurations

Loaded the ns1 configuration:

```bash
sudo swanctl --load-all \
  --file "$PWD/week-2/config/ns1/swanctl.conf" \
  --uri unix:///tmp/charon-ns1.vici
```

Loaded the ns2 configuration:

```bash
sudo swanctl --load-all \
  --file "$PWD/week-2/config/ns2/swanctl.conf" \
  --uri unix:///tmp/charon-ns2.vici
```

Both endpoints successfully loaded the IKE secret and connection:

```text
loaded ike secret 'ike-1'
loaded connection 'net-net'
successfully loaded 1 connections, 0 unloaded
```

Warnings about missing certificate directories were displayed. These directories were not required because the experiment used pre-shared-key authentication rather than certificate authentication.

### Step 3: Identify the router interface

Checked the router interfaces:

```bash
sudo ip netns exec ns3 ip -br addr
```

The relevant output was:

```text
r1@if4    UP    10.0.1.254/24
r2@if6    UP    10.0.2.254/24
```

The capture was performed on `r1`, the interface facing `ns1`.

### Step 4: Capture the IKE handshake

Started packet capture on the router:

```bash
sudo ip netns exec ns3 tcpdump -i r1 -nn -s 0 \
  -w week-2/captures/stage-2-handshake.pcap \
  'host 10.0.1.1 and host 10.0.2.1'
```

The capture filter selected traffic between the two endpoint IP addresses.

Options used:

- `-i r1`: Capture on router interface r1.
- `-nn`: Disable address and port-name resolution.
- `-s 0`: Capture complete packets.
- `-w`: Save packets to a PCAP file.

### Step 5: Initiate a fresh IKEv2 tunnel

With packet capture running, initiated the connection from ns1:

```bash
sudo swanctl --initiate --child net --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

The output confirmed the following sequence:

**IKE_SA_INIT exchange**

```text
[IKE] initiating IKE_SA net-net[1] to 10.0.2.1

[ENC] generating IKE_SA_INIT request 0

[NET] sending packet: from 10.0.1.1[500] to 10.0.2.1[500]

[NET] received packet: from 10.0.2.1[500] to 10.0.1.1[500]
```

The negotiated IKE proposal was:

```text
IKE:AES_CBC_128/HMAC_SHA2_256_128/
PRF_HMAC_SHA2_256/MODP_2048
```

**IKE_AUTH exchange**

```text
[ENC] generating IKE_AUTH request 1

[NET] sending packet: from 10.0.1.1[4500] to 10.0.2.1[4500]

[NET] received packet: from 10.0.2.1[4500] to 10.0.1.1[4500]

[IKE] authentication of 'ns2' with pre-shared key successful
```

The IKE SA was successfully established:

```text
[IKE] IKE_SA net-net[1] established between
10.0.1.1[ns1]...10.0.2.1[ns2]
```

The Child SA was also established:

```text
[IKE] CHILD_SA net{1} established with
SPIs c2c57980_i c6e5b0f7_o
```

The negotiated ESP proposal was:

```text
ESP:AES_CBC_128/HMAC_SHA2_256_128/NO_EXT_SEQ
```

### Step 6: Generate protected traffic

After establishing the tunnel, generated ICMP traffic:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

The ping succeeded with:

```text
4 packets transmitted, 4 received, 0% packet loss
```

The average round-trip time was approximately 1.185 ms.

This traffic matched the Child SA traffic selectors and was carried through the IPsec tunnel.

### Step 7: Stop and verify packet capture

Stopped tcpdump using `Ctrl+C`.

The final capture summary was:

```text
12 packets captured
12 packets received by filter
0 packets dropped by kernel
```

Verified the PCAP file:

```bash
ls -lh week-2/captures/stage-2-handshake.pcap
```

The file was successfully saved with a size of approximately 3.2 KB.

### Step 8: Analyze packets in Wireshark

Opened `stage-2-handshake.pcap` in Wireshark and applied the display filter:

```text
isakmp || esp
```

Identified the following packet sequence:

- Packets 1–2: IKE_SA_INIT request and response.
- Packets 3–4: IKE_AUTH request and response.
- Packets 5–12: ESP traffic in both directions.

Inspected the IKE and ESP packet details to identify their respective SPIs.

## 3. Observations / Outputs

### A. IKE handshake

The capture contained the complete IKEv2 establishment sequence.

| Packet numbers | Exchange | Direction |
|---|---|---|
| 1–2 | IKE_SA_INIT | ns1 ↔ ns2 |
| 3–4 | IKE_AUTH | ns1 ↔ ns2 |
| 5–12 | ESP | Both directions |

IKE_SA_INIT used UDP port 500, while the subsequent IKE_AUTH exchange appeared on UDP port 4500.

The IKE_AUTH payloads were encrypted, so their internal authentication contents were not directly readable in the packet list.

### B. IKE SA SPIs

For Packet 1, the IKE_SA_INIT request, Wireshark displayed:

| Field | Value |
|---|---|
| Initiator SPI | `3cd0f48111570c3e` |
| Responder SPI | `0000000000000000` |

The responder SPI was zero because this was the initial request, sent before the responder had selected its own SPI.

The responder's actual non-zero SPI should be inspected in Packet 2.

### C. ESP SPIs

The Child SA establishment output reported:

```text
SPIs c2c57980_i c6e5b0f7_o
```

Wireshark confirmed these values in the ESP packets.

| Direction | Source | Destination | ESP SPI |
|---|---|---|---|
| ns1 → ns2 | 10.0.1.1 | 10.0.2.1 | `0xc6e5b0f7` |
| ns2 → ns1 | 10.0.2.1 | 10.0.1.1 | `0xc2c57980` |

The SPIs are direction-dependent because each endpoint selects the SPI that the peer uses when sending traffic to it.

### D. Packet capture summary

| Observation | Result |
|---|---:|
| Total packets captured | 12 |
| IKE_SA_INIT packets | 2 |
| IKE_AUTH packets | 2 |
| ESP packets | 8 |
| ESP packets ns1 → ns2 | 4 |
| ESP packets ns2 → ns1 | 4 |
| Packets dropped by kernel | 0 |
| PCAP file size | Approximately 3.2 KB |

All eight ESP packets were 170 bytes in the displayed packet list.

### E. Evidence files

The PCAP capture is stored at:

```text
week-2/captures/stage-2-handshake.pcap
```

Screenshots are stored in:

```text
week-2/evidence/02-ike-handshake/
```

| Screenshot | Contents |
|---|---|
| `01-wireshark-handshake.png` | IKE_SA_INIT, IKE_AUTH and ESP packet list |
| `02-ike-spi-details.png` | IKE initiator and responder SPI fields |
| `03-esp-spi-details.png` | ESP packet SPI details |
| `04-capture-summary.png` | tcpdump packet capture summary |

## 4. Issues Faced & Fixes

### Issue 1: VICI sockets unavailable after WSL restart

**Observation:**

```text
connecting to 'unix:///tmp/charon-ns1.vici' failed:
No such file or directory
```

**Cause:**

The charon daemon instances were no longer running after the WSL restart. Consequently, their VICI sockets were unavailable.

**Fix:**

Restarted both charon instances using the previously configured startup commands.

### Issue 2: Private runtime directories missing

**Observation:**

```text
mount: /run: special device /tmp/tulip-run-ns1 does not exist.
```

**Cause:**

The private runtime directories were stored under `/tmp`, which does not persist across WSL restarts.

**Fix:**

Recreated both directories and restored their permissions:

```bash
sudo mkdir -p /tmp/tulip-run-ns1 /tmp/tulip-run-ns2

sudo chmod 755 /tmp/tulip-run-ns1 /tmp/tulip-run-ns2
```

Then restarted the daemons successfully.

### Issue 3: Missing certificate-directory warnings

**Observation:**

`swanctl --load-all` displayed warnings about missing directories such as `x509`, `private`, `x509ca` and others.

**Cause:**

The configuration directory did not contain certificate and private-key directories.

**Resolution:**

No additional directories were required for this experiment because the endpoints used PSK authentication. Both configurations loaded successfully despite these warnings.

### Lessons learned

- IKE_SA_INIT and IKE_AUTH are separate exchanges with different roles in establishing an IKE SA.
- IKE SA SPIs and ESP Child SA SPIs identify different Security Associations.
- ESP SPIs are selected by the receiving endpoint and therefore differ by traffic direction.
- Capturing packets before tunnel initiation is necessary to observe the initial IKE handshake.
- Generating ping traffic after tunnel establishment makes ESP data packets visible in the capture.
- A PCAP file preserves packet-level evidence that can be re-examined using Wireshark and command-line analysis tools.