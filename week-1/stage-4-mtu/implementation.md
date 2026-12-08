# Stage 4: MTU, Packet Size and IP Fragmentation

## Objective 

Understand the effect of Maximum Transmission Unit (MTU) on packet transmission by reducing the MTU of one network link and testing different ICMP payload sizes using `ping`.

Observe the difference between allowing and preventing IPv4 fragmentation, and verify fragmentation using `tcpdump`.

## 1. Recreating the Network Topology

Since network namespaces are temporary and did not persist after the previous WSL session, recreated the topology using the `setup.sh` script created in `week-1`.

```bash
sudo ./setup.sh
```

Verified that the namespaces were created:

```bash
sudo ip netns list
```

Output:

```text
ns1
ns2
ns3
```

Verified connectivity between the endpoints:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

Result: 4 packets transmitted, 4 received, 0% packet loss.

## 2. Checking the Default MTU

Inspected the MTU of the two interfaces forming the link between `ns3` and `ns2`.

```bash
sudo ip -n ns3 link show r2
sudo ip -n ns2 link show veth2
```

Both interfaces initially had:

```text
mtu 1500
```

## 3. Reducing the MTU

Reduced the MTU of both ends of the `ns3`–`ns2` virtual Ethernet link to 500 bytes.

```bash
sudo ip -n ns3 link set dev r2 mtu 500
sudo ip -n ns2 link set dev veth2 mtu 500
```

Verified the configuration:

```bash
sudo ip -n ns3 link show r2
sudo ip -n ns2 link show veth2
```

Both interfaces now showed:

```text
mtu 500
```

## 4. Understanding the Maximum Packet Size

For IPv4 ping packets without IP options:

- IPv4 header = 20 bytes
- ICMP header = 8 bytes
- ICMP payload = variable

Therefore:

```text
Total IPv4 packet size = Payload + 8 + 20
                       = Payload + 28
```

With an MTU of 500 bytes:

```text
Maximum ICMP payload = 500 - 28
                     = 472 bytes
```

## 5. Testing with Fragmentation Disabled

Used `-M do` to set the Don't Fragment (DF) flag.

### Test 1: Payload of 472 bytes

```bash
sudo ip netns exec ns1 ping -M do -s 472 -c 4 10.0.2.1
```

Observed:

```text
PING 10.0.2.1 (10.0.2.1) 472(500) bytes of data.
480 bytes from 10.0.2.1
```

Result: 4 packets transmitted, 4 received, 0% packet loss.

The total IPv4 packet size was exactly 500 bytes, so it fitted within the link MTU.

The received size of 480 bytes represents the ICMP message:

```text
472 bytes payload + 8 bytes ICMP header = 480 bytes
```

### Test 2: Payload of 473 bytes

```bash
sudo ip netns exec ns1 ping -M do -s 473 -c 4 10.0.2.1
```

Observed:

```text
PING 10.0.2.1 (10.0.2.1) 473(501) bytes of data.
From 10.0.1.254 icmp_seq=1 Frag needed and DF set (mtu = 500)
```

Result: 4 packets transmitted, 0 received, 100% packet loss.

The router (`ns3`) received a 501-byte IPv4 packet but could not forward it through the link with MTU 500.

Since DF was set, fragmentation was prohibited.

The router returned an ICMP Fragmentation Needed error.

## 6. Testing with Fragmentation Allowed

Used `-M dont` to allow IPv4 fragmentation.

```bash
sudo ip netns exec ns1 ping -M dont -s 473 -c 4 10.0.2.1
```

Observed:

```text
PING 10.0.2.1 (10.0.2.1) 473(501) bytes of data.
481 bytes from 10.0.2.1
```

Result: 4 packets transmitted, 4 received, 0% packet loss.

Unlike the previous test, the oversized packet could now be fragmented by the router and forwarded to the destination.

## 7. Capturing and Inspecting Fragments

Captured outgoing packets on the router's `r2` interface using `tcpdump`.

```bash
sudo ip netns exec ns3 tcpdump \
-i r2 -nn -vv -c 8 \
-w /tmp/stage4-fragments.pcap \
'ip src 10.0.1.1 and dst 10.0.2.1'
```

Generated traffic using:

```bash
sudo ip netns exec ns1 ping -M dont -s 473 -c 4 10.0.2.1
```

Read the capture:

```bash
sudo tcpdump -nn -vv -r /tmp/stage4-fragments.pcap
```

### Observed Fragment Details

For the first Echo Request, tcpdump showed:

**First fragment:**

```text
IP (ttl 63, id 25943, offset 0, flags [+],
proto ICMP (1), length 500)
```

**Second fragment:**

```text
IP (ttl 63, id 25943, offset 480, flags [none],
proto ICMP (1), length 21)
```

### Interpretation

The original IPv4 packet was 501 bytes:

```text
IPv4 header = 20 bytes
IP payload  = 481 bytes
```

The router split the IP payload into two fragments.

| Field | First Fragment | Second Fragment |
|---|---:|---:|
| IPv4 total length | 500 bytes | 21 bytes |
| IPv4 header | 20 bytes | 20 bytes |
| Fragment data | 480 bytes | 1 byte |
| Fragment offset | 0 | 480 |
| More Fragments (MF) | 1 | 0 |
| Identification | 25943 | 25943 |

The two fragments have the same IPv4 Identification value, indicating that they belong to the same original packet.

The first fragment has the More Fragments flag set (`flags [+]`), indicating that additional fragments follow.

The second fragment has no More Fragments flag (`flags [none]`), indicating that it is the last fragment.

The fragment offset of 480 means that the second fragment's data starts at byte 480 of the original IP payload.

### Why Does the Second Fragment Not Contain an ICMP Header?

The original ICMP message was part of the IPv4 payload.

```text
Original IP payload:
ICMP header (8 bytes) + ICMP data (473 bytes)
```

Fragmentation splits this IP payload:

- First fragment carries the complete 8-byte ICMP header and 472 bytes of ICMP data.
- Second fragment carries only the remaining 1 byte of ICMP data.

Each fragment gets its own IPv4 header, but the ICMP header is not recreated in every fragment.

The destination reassembles the fragments into the original IPv4 packet before passing the complete ICMP message to the ICMP layer.

## 8. Comparison of Experiments

| Test | Command | Result |
|---|---|---|
| 472-byte payload, DF set | `ping -M do -s 472` | Success |
| 473-byte payload, DF set | `ping -M do -s 473` | Fragmentation Needed error |
| 473-byte payload, fragmentation allowed | `ping -M dont -s 473` | Success |

## 9. Key Learnings

- MTU defines the maximum IP packet size that can be transmitted over a link without fragmentation.
- The IPv4 header and ICMP header must be included when calculating packet size.
- `ping -s` controls the ICMP payload size.
- `ping -M do` prohibits fragmentation by setting the DF flag.
- When DF is set and a packet exceeds the outgoing link MTU, the router can return an ICMP Fragmentation Needed error.
- When fragmentation is allowed, the router can split an oversized IPv4 packet into smaller fragments.
- All fragments belonging to an original IPv4 packet share the same Identification value.
- Fragment Offset identifies the position of fragment data within the original IP payload.
- The More Fragments (MF) flag indicates whether additional fragments follow.
- Each fragment has its own IPv4 header, but the ICMP header is present only in the fragment containing the beginning of the original ICMP message.

## 10. Conclusion

Successfully reduced the MTU of the `ns3`–`ns2` link to 500 bytes and experimentally determined that the maximum ICMP payload without fragmentation was 472 bytes.

Verified that a 473-byte payload fails when DF is set, but succeeds when fragmentation is allowed.

Used `tcpdump` to capture and inspect the resulting IPv4 fragments, understanding their Identification, Fragment Offset, MF flag, and packet lengths.

**Stage 4: Completed.**