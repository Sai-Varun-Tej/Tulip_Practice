# Stage 4: Child SA Rekey and ESP Analysis

## 1. Objective

Configure a short Child SA rekey interval in both strongSwan endpoints and observe automatic rekeying while traffic flows through the IPsec tunnel.

The objectives were to:

- Configure `rekey_time = 2m` on both endpoints.
- Establish a fresh IKEv2 tunnel using the updated configuration.
- Generate continuous traffic during the experiment.
- Observe Child SA rekeying through strongSwan daemon logs.
- Capture and inspect IKE CREATE_CHILD_SA exchanges.
- Extract ESP SPIs and identify replacement Child SA generations.
- Print the SPI of every ESP packet using TShark.

## 2. Steps / Implementation

### 2.1 Configure Child SA rekey interval

Added the following parameter inside the `net` Child SA configuration in both:

- `week-2/config/ns1/swanctl.conf`
- `week-2/config/ns2/swanctl.conf`

```conf
esp_proposals = aes128-sha256
rekey_time = 2m
```

The traffic selectors remained:

- ns1: local `10.0.1.1/32`, remote `10.0.2.1/32`
- ns2: local `10.0.2.1/32`, remote `10.0.1.1/32`

### 2.2 Load updated configurations

Loaded the connection configuration into both charon instances.

**ns1:**

```bash
sudo swanctl --load-conns \
  --file "$PWD/week-2/config/ns1/swanctl.conf" \
  --uri unix:///tmp/charon-ns1.vici
```

**ns2:**

```bash
sudo swanctl --load-conns \
  --file "$PWD/week-2/config/ns2/swanctl.conf" \
  --uri unix:///tmp/charon-ns2.vici
```

Both commands reported that connection `net-net` was successfully loaded.

### 2.3 Terminate the existing tunnel

Inspected the existing SAs:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici

sudo swanctl --list-sas --uri unix:///tmp/charon-ns2.vici
```

The existing SA had already been active for a considerable duration. To start the experiment with a fresh tunnel using the updated configuration, terminated the existing IKE SA:

```bash
sudo swanctl --terminate --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

The termination completed successfully, and both endpoints showed no remaining SAs.

### 2.4 Establish a fresh tunnel

Initiated the connection from ns1:

```bash
sudo swanctl --initiate --child net --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

Verified the resulting SAs:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici

sudo swanctl --list-sas --uri unix:///tmp/charon-ns2.vici
```

The IKE SA was established and the Child SA was installed successfully on both endpoints.

### 2.5 Generate continuous traffic

Started continuous ping traffic from ns1 to ns2:

```bash
sudo ip netns exec ns1 ping -i 1 10.0.2.1
```

Monitored the SA states and packet/byte counters using `swanctl --list-sas` while traffic was flowing.

The ping ran continuously and was stopped manually using `Ctrl+C` after sufficient traffic had been generated.

### 2.6 Capture tunnel traffic

Started packet capture on the router interface `r1`:

```bash
sudo ip netns exec ns3 tcpdump -i r1 -nn -s 0 \
  -w week-2/captures/stage-4-child-sa-rekey.pcap \
  'host 10.0.1.1 and host 10.0.2.1'
```

Stopped the capture manually using `Ctrl+C`.

### 2.7 Inspect strongSwan daemon logs

Searched both endpoint logs for rekey-related events:

```bash
grep -i -E 'rekey|CREATE_CHILD_SA|CHILD_SA' \
  week-2/logs/ns1-charon.log week-2/logs/ns2-charon.log | tail -n 40
```

Inspected the sequence of Child SA state transitions, CREATE_CHILD_SA exchanges, installation of replacement SAs, and deletion of old SAs.

### 2.8 Install and verify TShark

Initially, the `tshark` command was unavailable.

Installed it using:

```bash
sudo apt install tshark
```

Verified the installation:

```bash
tshark --version
```

Installed version:

```text
TShark (Wireshark) 3.6.2
```

### 2.9 Analyse IKE exchanges in Wireshark

Opened `week-2/captures/stage-4-child-sa-rekey.pcap` in Wireshark.

Used the display filter:

```text
isakmp
```

Inspected the IKE exchanges, particularly CREATE_CHILD_SA request/response pairs and INFORMATIONAL exchanges.

### 2.10 Analyse ESP packets in Wireshark

Used the display filter:

```text
esp
```

Inspected ESP packets in both directions and observed the SPI values associated with each Child SA generation.

### 2.11 Extract ESP packet details using TShark

Extracted packet number, relative timestamp, source, destination, and ESP SPI:

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp \
  -T fields \
  -e frame.number \
  -e frame.time_relative \
  -e ip.src \
  -e ip.dst \
  -e esp.spi | head -n 30
```

### 2.12 Print the SPI of every ESP packet

Used the following command to print the SPI field of every ESP packet in the capture:

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp -T fields -e esp.spi
```

The `-Y esp` filter selects ESP packets, while `-T fields -e esp.spi` prints the SPI field.

Each output line corresponds to an ESP packet. Repeated SPI values are retained, allowing the SPI associated with every packet to be inspected.

### 2.13 Extract distinct SPIs

Extracted all distinct SPIs:

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp \
  -T fields \
  -e esp.spi | sort -u
```

### 2.14 Identify the first occurrence of each SPI

Extracted the first occurrence of each SPI, along with its packet number, relative timestamp, and direction:

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp \
  -T fields \
  -e frame.number \
  -e frame.time_relative \
  -e ip.src \
  -e ip.dst \
  -e esp.spi |
awk '!seen[$5]++'
```

This helped identify when each new SPI first appeared in ESP traffic.

## 3. Observations / Outputs

### 3.1 Fresh tunnel establishment

The IKE SA was successfully established and the Child SA was installed on both endpoints.

The resulting SA state was verified using `swanctl --list-sas` on ns1 and ns2.

The ESP SPI generations observed in the packet capture are documented separately in Section 3.4.

### 3.2 Rekey activity in daemon logs

The logs showed:

- Creation of scheduled Child SA rekey jobs.
- `CHILD_REKEY` task execution.
- CREATE_CHILD_SA request and response exchanges.
- Installation of replacement Child SAs.
- Old Child SAs transitioning through `REKEYING` and `REKEYED`.
- DELETE exchanges and removal of old Child SAs.

The logs also showed:

```text
policy still used by another CHILD_SA, not removed
```

This occurred during the overlap between the old and replacement Child SAs. The policy was retained because another Child SA was still using it.

### 3.3 Packet capture summary

Capture file:

`week-2/captures/stage-4-child-sa-rekey.pcap`

Capture summary:

```text
424 packets captured
424 packets received by filter
0 packets dropped by kernel
```

Wireshark's `isakmp` filter showed 12 IKE packets, including CREATE_CHILD_SA and INFORMATIONAL exchanges.

Three CREATE_CHILD_SA request/response pairs were identified during inspection:

- Frames 1–2
- Frames 183–184
- Frames 409–410

### 3.4 ESP SPI extraction and generation mapping

The distinct SPI command returned six values:

```text
0xc0f40b88
0xc5034e66
0xc57193a8
0xcc0d87b3
0xcc8c6945
0xcd3891d8
```

The first-occurrence extraction produced:

| Frame | Relative time (s) | Source | Destination | ESP SPI |
|---:|---:|---|---|---|
| 5 | 19.530426 | 10.0.1.1 | 10.0.2.1 | `0xcd3891d8` |
| 6 | 19.530740 | 10.0.2.1 | 10.0.1.1 | `0xcc8c6945` |
| 187 | 108.845473 | 10.0.1.1 | 10.0.2.1 | `0xcc0d87b3` |
| 188 | 108.845542 | 10.0.2.1 | 10.0.1.1 | `0xc5034e66` |
| 413 | 219.638540 | 10.0.1.1 | 10.0.2.1 | `0xc0f40b88` |
| 414 | 219.638655 | 10.0.2.1 | 10.0.1.1 | `0xc57193a8` |

Three generations of directional ESP SPI pairs were observed:

| Generation | ns1 → ns2 | ns2 → ns1 |
|---|---|---|
| Initial | `0xcd3891d8` | `0xcc8c6945` |
| Replacement 1 | `0xcc0d87b3` | `0xc5034e66` |
| Replacement 2 | `0xc0f40b88` | `0xc57193a8` |

The appearance of new ESP SPIs, together with the CREATE_CHILD_SA exchanges and daemon logs, provides evidence of Child SA replacement and subsequent ESP traffic using the new SAs.

The first-occurrence timestamps identify when each SPI first appeared in ESP traffic, not the exact time of the corresponding IKE rekey exchange.

### 3.5 Printing every ESP packet's SPI

The TShark command:

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp -T fields -e esp.spi
```

prints one SPI value per ESP packet. Unlike the distinct-SPI extraction using `sort -u`, this command retains repeated values and preserves packet order.

This provides a packet-by-packet view of the SPI values used throughout the capture.

### 3.6 Screenshots

The following screenshots are included as evidence for Stage 4.

| Screenshot | Content | Evidence |
|---|---|---|
| `01-rekey-timer-config.png` | ns1 and ns2 Child SA configuration showing `rekey_time = 2m` | Confirms the short rekey interval was configured on both endpoints. |
| `02-child-sa-rekey-logs.png` | strongSwan logs showing CREATE_CHILD_SA, Child SA installation, rekeying, and deletion events | Demonstrates the daemon-side rekey process. |
| `03-wireshark-rekey-exchanges.png` | Wireshark with the `isakmp` display filter | Shows the IKE exchanges, including CREATE_CHILD_SA request/response pairs. |
| `04-esp-spi-transition.png` | Wireshark with the `esp` display filter | Shows ESP traffic and SPI values in both directions. |
| `05-final-sa-state.png` | Final `swanctl --list-sas` output | Shows the installed Child SA state and current SPI information on the endpoints. |
| `06-esp-spi-generation-mapping.png` | TShark first-occurrence output | Shows the three observed directional SPI pairs with packet numbers and timestamps. |
| `07-all-esp-packet-spis.png` | TShark command `-Y esp -T fields -e esp.spi` and its output | Demonstrates printing the SPI of every ESP packet, including repeated values. |

### 3.7 Key conclusion

The experiment demonstrated automatic Child SA rekeying while traffic was flowing through the tunnel.

The daemon logs showed the rekey process, the IKE capture showed CREATE_CHILD_SA exchanges, and the ESP analysis showed new SPI pairs being used for subsequent data traffic.

TShark was also used to print the SPI of every ESP packet, extract distinct SPIs, and identify the first occurrence of each SPI. Together, these observations demonstrate how ESP SPI values can be used to track directional Child SA generations across rekey operations.

## 4. Issues Faced & Fixes

| Issue | Resolution |
|---|---|
| Existing Child SA had already been active for a considerable duration after the configuration change. | Terminated the existing IKE SA and established a fresh tunnel using the updated configuration. |
| Continuous ping did not stop automatically. | Used `Ctrl+C` after generating sufficient traffic. |
| `tshark` command was initially unavailable. | Installed TShark using `sudo apt install tshark` and verified with `tshark --version`. |
| `sort -u` did not preserve packet order or direction. | Used TShark fields with `awk '!seen[$5]++'` to extract the first occurrence of each SPI with its packet number, time, and direction. |
| Rekey logs showed that a policy was still used by another Child SA. | Identified this as policy retention during the old/new Child SA overlap, rather than treating the message alone as a rekey failure. |