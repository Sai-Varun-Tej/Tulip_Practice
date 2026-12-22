# TULIP Week 2 – IPsec Tunnel Observability, Diagnostics and Validation

## Project Folder Structure

```text
week-2/
│
├── config/
│   ├── ns1/
│   │   ├── strongswan.conf
│   │   └── swanctl.conf
│   └── ns2/
│       ├── strongswan.conf
│       └── swanctl.conf
│
├── captures/
│   ├── stage-2-handshake.pcap
│   ├── stage-3-proposal-mismatch.pcap
│   ├── stage-4-child-sa-rekey.pcap
│   └── stage-6-network-impairment.pcap
│
├── scripts/
│   ├── esp_spi_counter.py
│   ├── setup.sh
│   └── teardown.sh
│
├── tests/
│   ├── fixtures/
│   │   └── esp_spi_test.pcap
│   └── test_esp_spi_counter.py
│
├── evidence/
│   ├── 01-tunnel-establishment/
│   ├── 02-ike-handshake/
│   ├── 03-proposal-mismatch/
│   ├── 04-child-sa-rekey-and-esp-analysis/
│   ├── 05-scapy-pytest/
│   ├── 06-network-impairment/
│   └── 07-automation/
│
└── logs/
```

Each stage's evidence directory contains an `implementation.md` documenting its objective, implementation steps, observations, issues faced, fixes, and relevant screenshots.

---

## Objective

The objective of Week 2 was to establish an IPsec VPN tunnel between two Linux network namespaces using strongSwan and understand its operation through packet-level analysis.

Building on the network namespace topology created in Week 1, the aim was to:

- Establish an IKEv2 tunnel using pre-shared key (PSK) authentication.
- Capture and analyze IKE negotiation and ESP traffic.
- Understand how incompatible cryptographic proposals cause tunnel establishment failures.
- Observe Child SA rekeying and changes in ESP Security Parameter Index (SPI) values.
- Automate ESP packet analysis using Scapy and validate it using pytest.
- Introduce network delay and packet loss to study VPN behavior under impaired conditions.
- Observe IKE retransmissions through packet captures and strongSwan logs.
- Automate the complete testbed setup, tunnel establishment, and teardown process.

The overall goal was to move beyond simply establishing a working VPN tunnel and develop an understanding of its behavior, failure conditions, traffic patterns, and repeatability.

---

## Steps / Implementation

### 1. Establishing the IKEv2 IPsec Tunnel

- Installed the strongSwan packages `strongswan-charon`, `strongswan-swanctl`, and `libcharon-extra-plugins` in the WSL Ubuntu environment.
- Used `swanctl` for configuring and managing the IPsec connections.
- Configured separate strongSwan instances for the endpoint namespaces `ns1` and `ns2`.
- Configured IKEv2 with pre-shared key authentication.
- Configured the IKE connection `net-net` and Child SA `net`.
- Established the tunnel between `10.0.1.1` and `10.0.2.1`.
- Verified the established Security Associations using:

```bash
sudo swanctl --list-sas
```

For the automated setup, the VICI socket was specified explicitly:

```bash
sudo swanctl --list-sas \
  --uri unix:///tmp/charon-ns1.vici
```

- Tested connectivity between the endpoints:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

### 2. Capturing and Analyzing the IKE Handshake

- Started packet capture on the router namespace while initiating the IPsec tunnel.
- Saved the capture as `week-2/captures/stage-2-handshake.pcap`.
- Opened the capture in Wireshark.
- Inspected the IKE_SA_INIT and IKE_AUTH exchanges.
- Identified ESP packets after successful tunnel establishment.

Useful Wireshark display filters:

```text
isakmp
esp
```

This helped distinguish IKE negotiation traffic from protected ESP traffic.

### 3. Deliberately Introducing an IKE Proposal Mismatch

- Modified the IKE proposal on `ns1` to:

```text
aes256-sha256-modp2048
```

- Kept the proposal on `ns2` as:

```text
aes128-sha256-modp2048
```

- Initiated the connection with incompatible IKE proposals.
- Inspected the resulting packet capture and strongSwan logs.
- Identified the proposal mismatch as the reason for failed negotiation.
- Restored compatible configurations and verified successful tunnel establishment.

Capture:

`week-2/captures/stage-3-proposal-mismatch.pcap`

### 4. Observing Child SA Rekeying

- Configured a short Child SA rekey interval in both endpoint configurations:

```text
rekey_time = 2m
```

- Established the IPsec tunnel and allowed the rekey interval to elapse.
- Observed CREATE_CHILD_SA exchanges in Wireshark.
- Inspected the newly installed Child SAs and the deletion of old SAs.
- Recorded the ESP SPI values before and after rekeying.

This demonstrated that rekeying installs new Security Associations with new SPI values rather than continuing indefinitely with the old SAs.

### 5. Extracting ESP SPI Values Using TShark

Used TShark to extract the SPI field from ESP packets:

```bash
tshark -r week-2/captures/stage-4-child-sa-rekey.pcap \
  -Y esp -T fields -e esp.spi
```

- Identified six unique ESP SPIs.
- Observed three generations of directional Child SAs.
- Compared the extracted SPI values with the rekeying exchanges observed in Wireshark.

Capture:

`week-2/captures/stage-4-child-sa-rekey.pcap`

### 6. Automating ESP Analysis Using Scapy and pytest

Created the following files:

```text
week-2/
├── scripts/
│   └── esp_spi_counter.py
└── tests/
    ├── fixtures/
    │   └── esp_spi_test.pcap
    └── test_esp_spi_counter.py
```

**Scapy implementation:**

- Used Scapy's `rdpcap` to read packets from PCAP files.
- Identified ESP packets.
- Extracted SPI values.
- Used a counter to calculate the number of ESP packets belonging to each SPI.

Executed the script on the real Child SA rekey capture:

```bash
python3 week-2/scripts/esp_spi_counter.py \
  week-2/captures/stage-4-child-sa-rekey.pcap
```

**Test fixture:**

Created a synthetic PCAP containing five ESP packet structures:

| SPI | Expected packet count |
|---|---:|
| `0x11111111` | 2 |
| `0x22222222` | 3 |
| Total | 5 |

**pytest validation:**

```bash
python3 -m pytest -v week-2/tests/test_esp_spi_counter.py
```

The test checked:

- Expected packet count for each SPI.
- Total ESP packet count.
- Number of unique SPIs.

Since the directory name `week-2` contains a hyphen, `importlib` was used in the test file to load the analysis script rather than importing it using a conventional dotted module name.

### 7. Introducing Network Impairment

Used `tc netem` on both router interfaces inside `ns3` to introduce network delay and packet loss.

Commands:

```bash
sudo ip netns exec ns3 tc qdisc add dev r1 root netem delay 200ms loss 10%

sudo ip netns exec ns3 tc qdisc add dev r2 root netem delay 200ms loss 10%
```

- Verified the configured qdiscs using `tc qdisc show`.
- Performed ping tests to observe packet loss and round-trip time.
- Tested the IPsec tunnel under the impaired network conditions.
- Captured IKE and ESP traffic using tcpdump.
- Inspected strongSwan logs for IKE retransmissions.

The capture used the following traffic filter:

```text
udp port 500 or udp port 4500 or ip proto 50
```

Capture:

`week-2/captures/stage-6-network-impairment.pcap`

### 8. Automating Setup and Teardown

Created two scripts:

```text
week-2/scripts/
├── setup.sh
└── teardown.sh
```

**setup.sh**

The script performs the following operations:

1. Cleans up any previous testbed processes and namespaces.
2. Creates `ns1`, `ns2`, and `ns3`.
3. Creates the virtual Ethernet pairs and configures IP addresses.
4. Configures routes and enables IP forwarding.
5. Starts separate strongSwan `charon` instances inside `ns1` and `ns2`.
6. Uses separate mount namespaces and runtime directories for daemon isolation.
7. Waits for both VICI sockets to become available.
8. Loads both endpoint configurations using `swanctl --load-all`.
9. Verifies the loaded connections.
10. Automatically initiates the IPsec tunnel using:

```bash
swanctl --initiate --child net \
  --uri unix:///tmp/charon-ns1.vici
```

The script uses `set -e` to stop execution if a command fails.

**teardown.sh**

The teardown script:

1. Stops processes running inside the three namespaces.
2. Removes the network namespaces.
3. Cleans up stale VICI sockets.

Executed the scripts using:

```bash
sudo bash week-2/scripts/setup.sh
```

```bash
sudo bash week-2/scripts/teardown.sh
```

Finally, executed the setup script again after teardown to verify that the environment could be recreated successfully.

---

## Observations / Outputs

### 1. Successful IPsec Tunnel Establishment

- IKE_SA_INIT and IKE_AUTH exchanges completed successfully.
- PSK authentication succeeded.
- The IKE_SA and Child SA were established.
- The selected IKE proposal was:

```text
AES_CBC_128/HMAC_SHA2_256_128/
PRF_HMAC_SHA2_256/MODP_2048
```

- The selected ESP proposal was:

```text
AES_CBC_128/HMAC_SHA2_256_128/NO_EXT_SEQ
```

### 2. Proposal Mismatch

- The incompatible IKE proposals prevented successful negotiation.
- The failure was identified using strongSwan logs and the packet capture.
- Restoring compatible proposals allowed the tunnel to establish successfully.

### 3. Child SA Rekeying and ESP Analysis

Three generations of directional Child SAs were observed.

Six unique SPI values were extracted:

| Direction | SPI values |
|---|---|
| ns1 → ns2 | `0xcd3891d8`, `0xcc0d87b3`, `0xc0f40b88` |
| ns2 → ns1 | `0xcc8c6945`, `0xc5034e66`, `0xc57193a8` |

CREATE_CHILD_SA exchanges accompanied the rekeying process, and new SPIs were observed after the new Child SAs were installed. Old Child SAs were subsequently deleted.

### 4. Scapy Analysis Results

The Scapy script processed the real Stage 4 capture and produced:

```text
SPI: 0xc0f40b88 | Packets: 6
SPI: 0xc5034e66 | Packets: 111
SPI: 0xc57193a8 | Packets: 6
SPI: 0xcc0d87b3 | Packets: 111
SPI: 0xcc8c6945 | Packets: 89
SPI: 0xcd3891d8 | Packets: 89

Unique SPIs: 6
Total ESP packets: 412
```

The total of 412 ESP packets was cross-checked using TShark.

The synthetic fixture contained five ESP packets, and pytest reported:

```text
1 passed
```

The synthetic fixture was used to validate the packet-counting implementation independently of the real tunnel capture.

### 5. Network Impairment Results

With 200 ms delay and 10% configured packet loss on both router interfaces:

- A preliminary 10-packet ping test observed 8 replies, corresponding to 20% observed packet loss.
- The average RTT was approximately 426.270 ms.
- A later 10-packet ping test through the established tunnel received all 10 replies.
- The average RTT was approximately 426.225 ms.

The difference in observed packet loss is expected with a small sample when loss is random. Configured loss and observed loss are not expected to match exactly in every short test.

The router capture contained 75 packets, with zero packets dropped by the capture kernel.

The packet breakdown was:

| Traffic | Packets |
|---|---:|
| UDP traffic | 35 |
| Native ESP traffic | 40 |
| Total IP packets | 75 |

The UDP traffic included IKE traffic over UDP 500 and UDP-encapsulated traffic over UDP 4500.

StrongSwan logs showed an INFORMATIONAL request being retransmitted approximately four seconds after its initial transmission. The endpoint logs also showed retransmission handling and response reception.

This retransmission occurred during old Child SA deletion following successful rekeying. Network impairment was a plausible contributing factor, but the exact dropped packet could not be established from the logs alone.

Also, because the capture was performed using `tcpdump -i any`, packets observed on different router interfaces could appear more than once. These duplicate observations were distinguished from actual retransmissions by correlating the packet capture with strongSwan logs.

### 6. Automation Results

The automated setup successfully:

- Created all three namespaces.
- Started both strongSwan instances.
- Made both VICI sockets available.
- Loaded both endpoint configurations.
- Established the IKE_SA and Child SA automatically.

The automated connection output confirmed successful PSK authentication, IKE_SA establishment, and Child SA establishment.

After setup, a four-packet ping test produced:

```text
4 packets transmitted, 4 received, 0% packet loss
```

The SA counters showed:

- Outbound ESP: 4 packets, 336 bytes.
- Inbound ESP: 4 packets, 336 bytes.

The teardown script successfully stopped processes in `ns1`, `ns2`, and `ns3`, and removed the testbed.

The setup was executed again after cleanup, demonstrating repeatability.

### 7. Screenshots and Evidence

Each stage's detailed implementation and screenshots are available in the corresponding evidence directory.

| Stage | Evidence directory | Contents |
|---|---|---|
| 1 | `evidence/01-tunnel-establishment/` | Tunnel configuration and successful establishment |
| 2 | `evidence/02-ike-handshake/` | IKE handshake packet analysis |
| 3 | `evidence/03-proposal-mismatch/` | Proposal mismatch and failure diagnosis |
| 4 | `evidence/04-child-sa-rekey-and-esp-analysis/` | Child SA rekeying and ESP SPI analysis |
| 5 | `evidence/05-scapy-pytest/` | Scapy output and pytest validation |
| 6 | `evidence/06-network-impairment/` | Network impairment and IKE retransmission analysis |
| 7 | `evidence/07-automation/` | Automated setup, tunnel establishment, IPsec verification, and teardown |

---

## Issues Faced & Fixes

### 1. strongSwan Service and Daemon Management

**Issue:** The installed `strongswan-starter` service uses the starter-based configuration approach, whereas our experiment required independently managed `charon` instances and `swanctl` configuration.

**Fix:** Used separate `charon` processes inside the endpoint namespaces and managed their connections through `swanctl` and VICI sockets instead of relying on the system-wide starter service.

### 2. VICI Socket Permissions

**Issue:** Running `swanctl` without sufficient permissions to access the VICI socket resulted in connection errors.

**Fix:** Executed the relevant commands with appropriate privileges and specified the correct VICI socket URI when communicating with the independent daemon instances.

### 3. strongSwan Daemon Isolation

**Issue:** Running separate strongSwan instances inside two network namespaces required isolating their runtime environments.

**Fix:** Used separate mount namespaces, runtime directories, and VICI sockets for the two `charon` instances. This prevented the daemons from interfering with each other's runtime files.

### 4. VICI Socket Readiness

**Issue:** Attempting to load configurations before the daemon was ready could result in connection failures.

**Fix:** Added a readiness check that waits for the VICI sockets to become available before executing `swanctl` commands.

### 5. IKE Proposal Mismatch

**Issue:** Different IKE proposals on the endpoints prevented successful negotiation.

**Fix:** Inspected the packet capture and strongSwan logs, identified the mismatch, and restored compatible proposals.

### 6. Scapy Test Fixture and Python Imports

**Issue:** A reproducible test was needed without depending on a live IPsec tunnel or modifying real tunnel captures. Additionally, the `week-2` directory name contains a hyphen, making a conventional dotted Python module import unsuitable.

**Fix:** Created a small synthetic PCAP fixture containing known ESP SPI values and expected packet counts. Used `importlib` to load the analysis script in the pytest file and validate its output independently.

### 7. Network Impairment and Retransmission Identification

**Issue:** Capturing on multiple router interfaces using `tcpdump -i any` produced duplicate observations of packets, which could be mistaken for retransmissions.

**Fix:** Correlated packet captures with strongSwan logs and distinguished packets observed on different interfaces from actual IKE retransmission behavior.

### 8. Automation and Cleanup

**Issue:** Existing processes, stale runtime sockets, and missing log directories could interfere with repeated setup executions.

**Fix:**

- Added cleanup before recreating namespaces.
- Removed stale VICI sockets.
- Created the log directory automatically.
- Added daemon readiness checks.
- Used `set -e` to stop the setup script on command failures.

### 9. Manual Tunnel Initiation

**Issue:** Initially, the IPsec tunnel had to be initiated manually after running the setup script.

**Fix:** Integrated `swanctl --initiate` into `setup.sh`, making tunnel establishment part of the automated setup process.

---