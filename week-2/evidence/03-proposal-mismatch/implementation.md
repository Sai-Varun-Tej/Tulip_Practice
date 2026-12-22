# Stage 3: Proposal Mismatch and Failure Diagnosis

## 1. Objective

The objective of this stage was to intentionally introduce an IKE proposal mismatch between the two strongSwan endpoints, observe the resulting IKEv2 negotiation failure, and diagnose its cause using packet captures and daemon logs.

After identifying the issue, the original configuration was restored and the tunnel was re-established to verify successful recovery.

## 2. Steps / Implementation

### 2.1 Verify Baseline Configuration and Existing Tunnel

Initially, both endpoints used the same IKE and ESP proposals.

The configurations were checked using:

```bash
grep -n "proposals" week-2/config/ns1/swanctl.conf
grep -n "proposals" week-2/config/ns2/swanctl.conf
```

Both endpoints had:

**IKE proposal:**
```conf
proposals = aes128-sha256-modp2048
```

**ESP proposal:**
```conf
esp_proposals = aes128-sha256
```

The daemon status was checked through the VICI interfaces:

```bash
sudo swanctl --stats --uri unix:///tmp/charon-ns1.vici
sudo swanctl --stats --uri unix:///tmp/charon-ns2.vici
```

The existing Security Associations were inspected:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici
sudo swanctl --list-sas --uri unix:///tmp/charon-ns2.vici
```

An existing IKE SA was present, so it was terminated before conducting the mismatch experiment:

```bash
sudo swanctl --terminate --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

The SA listings were checked again to confirm termination:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici
sudo swanctl --list-sas --uri unix:///tmp/charon-ns2.vici
```

### 2.2 Introduce an IKE Proposal Mismatch

A backup of the original ns1 configuration was created:

```bash
cp week-2/config/ns1/swanctl.conf /tmp/ns1-swanctl.conf.stage3-backup
```

The backup was compared with the original:

```bash
diff -u week-2/config/ns1/swanctl.conf /tmp/ns1-swanctl.conf.stage3-backup
```

No differences were reported.

The IKE encryption algorithm on ns1 was changed from AES-128 to AES-256:

```bash
sed -i 's/proposals = aes128-sha256-modp2048/proposals = aes256-sha256-modp2048/' week-2/config/ns1/swanctl.conf
```

The ns2 configuration was left unchanged.

Both configurations were checked:

```bash
grep -n "proposals" week-2/config/ns1/swanctl.conf
grep -n "proposals" week-2/config/ns2/swanctl.conf
```

The resulting proposals were:

**ns1:**
```conf
proposals = aes256-sha256-modp2048
```

**ns2:**
```conf
proposals = aes128-sha256-modp2048
```

The ESP proposals remained unchanged on both endpoints.

The modified ns1 connection was loaded into charon:

```bash
sudo swanctl --load-conns \
  --file "$PWD/week-2/config/ns1/swanctl.conf" \
  --uri unix:///tmp/charon-ns1.vici
```

The loaded connection was inspected:

```bash
sudo swanctl --list-conns --uri unix:///tmp/charon-ns1.vici
```

### 2.3 Capture the Failed IKE Negotiation

A packet capture was started on the router interface `r1`:

```bash
sudo ip netns exec ns3 tcpdump -i r1 -nn -s 0 \
  -w week-2/captures/stage-3-proposal-mismatch.pcap \
  'host 10.0.1.1 and host 10.0.2.1'
```

The tunnel initiation was triggered from ns1 in another terminal:

```bash
sudo swanctl --initiate --child net --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

The initiation failed with:

```text
parsed IKE_SA_INIT response 0 [ N(NO_PROP) ]
received NO_PROPOSAL_CHOSEN notify error
initiate failed: establishing CHILD_SA 'net' failed
```

The capture was stopped using Ctrl+C.

The capture summary reported:

```text
2 packets captured
2 packets received by filter
0 packets dropped by kernel
```

The capture contained:

- IKE_SA_INIT request from ns1 to ns2.
- IKE_SA_INIT response from ns2 to ns1.

The responder's response contained the `NO_PROPOSAL_CHOSEN` notification.

### 2.4 Diagnose the Failure Using Logs and Wireshark

The daemon logs were searched for proposal-related errors:

```bash
grep -i -E "no proposal|proposal.*found|NO_PROPOSAL_CHOSEN" \
  week-2/logs/ns1-charon.log week-2/logs/ns2-charon.log
```

The last 40 lines of both daemon logs were inspected:

```bash
tail -n 40 week-2/logs/ns1-charon.log
tail -n 40 week-2/logs/ns2-charon.log
```

The ns2 daemon log showed the proposals received and configured:

```text
received proposals:
IKE:AES_CBC_256/HMAC_SHA2_256_128/PRF_HMAC_SHA2_256/MODP_2048

configured proposals:
IKE:AES_CBC_128/HMAC_SHA2_256_128/PRF_HMAC_SHA2_256/MODP_2048

received proposals unacceptable
```

This established that the encryption algorithms did not match:

- ns1 offered AES-256.
- ns2 accepted AES-128.

The other IKE proposal components were identical.

The ns1 log confirmed receipt of the rejection:

```text
parsed IKE_SA_INIT response 0 [ N(NO_PROP) ]
received NO_PROPOSAL_CHOSEN notify error
```

The PCAP was also opened in Wireshark and inspected using the display filter:

```text
isakmp
```

The two IKE_SA_INIT packets were examined. The responder's Notify payload showed:

```text
NO_PROPOSAL_CHOSEN (14)
```

This provided packet-level confirmation of the negotiation failure.

### 2.5 Restore the Original Configuration

The original ns1 configuration was restored from the backup:

```bash
cp /tmp/ns1-swanctl.conf.stage3-backup week-2/config/ns1/swanctl.conf
```

Both endpoint configurations were checked:

```bash
grep -n "proposals" week-2/config/ns1/swanctl.conf
grep -n "proposals" week-2/config/ns2/swanctl.conf
```

Both endpoints again used:

```conf
proposals = aes128-sha256-modp2048
esp_proposals = aes128-sha256
```

The restored ns1 connection was reloaded into charon:

```bash
sudo swanctl --load-conns \
  --file "$PWD/week-2/config/ns1/swanctl.conf" \
  --uri unix:///tmp/charon-ns1.vici
```

### 2.6 Re-establish and Verify the Tunnel

The tunnel was initiated again:

```bash
sudo swanctl --initiate --child net --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

The initiation completed successfully. IKE authentication using the pre-shared key succeeded, and both IKE_SA and Child SA were established.

The recovered Security Associations were inspected:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici
```

The recovered Child SA had:

- Inbound SPI: `c1f4629d`
- Outbound SPI: `c17e8082`

Connectivity was tested:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

The ping succeeded with zero packet loss.

The SA listing was checked again to verify that the ESP traffic counters had increased:

```bash
sudo swanctl --list-sas --uri unix:///tmp/charon-ns1.vici
```

## 3. Observations / Outputs

### 3.1 Proposal Mismatch

The two endpoints had incompatible IKE encryption proposals:

| Parameter | ns1 | ns2 |
|---|---|---|
| Encryption | AES-256 | AES-128 |
| Integrity | SHA-256 | SHA-256 |
| PRF | SHA-256 | SHA-256 |
| Diffie-Hellman | MODP-2048 | MODP-2048 |

The responder rejected the proposal and returned `NO_PROPOSAL_CHOSEN` during IKE_SA_INIT.

Since IKE_SA_INIT failed, IKE_AUTH was never reached and no Child SA was established during the failed attempt.

### 3.2 Packet Capture

The capture file was saved at:

`week-2/captures/stage-3-proposal-mismatch.pcap`

The capture contained exactly two packets, with zero packets dropped by the kernel.

Wireshark confirmed the `NO_PROPOSAL_CHOSEN (14)` notification in the responder's IKE_SA_INIT response.

### 3.3 Successful Recovery

After restoring compatible proposals:

- IKE_SA establishment succeeded.
- PSK authentication succeeded.
- Child SA installation succeeded.
- Ping transmitted 4 packets and received all 4.

**Ping statistics:**

```text
4 packets transmitted, 4 received, 0% packet loss
rtt min/avg/max/mdev = 0.122/0.406/1.071/0.386 ms
```

**Final ESP SA counters:**

| Direction | SPI | Packets | Bytes |
|---|---|---:|---:|
| Inbound | `c1f4629d` | 4 | 336 |
| Outbound | `c17e8082` | 4 | 336 |

Before the ping, both counters were zero. After the ping, both showed four packets and 336 bytes.

The non-zero ESP counters confirmed that traffic passed through the installed IPsec Child SA.

### 3.4 Screenshots / Evidence

The following screenshots were captured and saved under `week-2/evidence/03-proposal-mismatch/`.

| Screenshot | Description |
|---|---|
| `01-proposal-mismatch-packets.webp` | Wireshark packet list showing the two IKE_SA_INIT packets exchanged during the failed negotiation. |
| `02-no-proposal-chosen.webp` | Expanded Notify payload showing `NO_PROPOSAL_CHOSEN (14)` in the responder's IKE_SA_INIT response. |
| `03-responder-log.png` | ns2 charon log showing the received AES-256 proposal, configured AES-128 proposal, and rejection. |
| `04-initiator-log-full.png` | Full ns1 charon terminal output showing the failed IKE negotiation. |
| `04-initiator-log.png` | Filtered ns1 log showing receipt of `NO_PROPOSAL_CHOSEN` and initiation failure. |

The packet capture is stored separately at:

`week-2/captures/stage-3-proposal-mismatch.pcap`

## 4. Issues Faced & Fixes

| Issue | Cause | Fix |
|---|---|---|
| IKE negotiation failed with `NO_PROPOSAL_CHOSEN` | ns1 offered AES-256 while ns2 was configured for AES-128. | Restored the original compatible IKE proposal on ns1. |
| Tunnel remained unavailable after the deliberate mismatch | No compatible IKE proposal could be negotiated. | Reloaded the restored connection and initiated the tunnel again. |

**Key takeaway:** IKE proposal negotiation requires compatible cryptographic algorithms and parameters at both endpoints. When the proposals are incompatible, the responder can reject the negotiation with `NO_PROPOSAL_CHOSEN`. Packet captures and strongSwan daemon logs together help identify the exact cause of the failure.