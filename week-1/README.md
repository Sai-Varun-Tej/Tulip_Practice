# TULIP – Week 1: Linux Networking Fundamentals

## Overview

This week focused on understanding Linux networking fundamentals through hands-on experiments using **network namespaces, virtual Ethernet (veth) pairs, IP routing, packet capture, MTU, and IPv4 fragmentation**.

Instead of relying only on theoretical explanations, we built a virtual network environment using Linux networking tools and observed how packets travel through the network.

## Objectives

- Understand and work with Linux network namespaces.
- Connect isolated network namespaces using veth pairs.
- Configure IP addresses, routing, and packet forwarding.
- Capture and inspect network packets using `tcpdump` and Wireshark.
- Understand Ethernet, IPv4, and ICMP headers.
- Experiment with MTU and observe IPv4 fragmentation.
- Automate network topology creation and cleanup using shell scripts.

## Environment and Tools

| Component | Tool |
|---|---|
| Operating System | Ubuntu 22.04 (WSL2) |
| Network namespaces | `ip netns` |
| Network configuration | `iproute2` |
| Packet capture | `tcpdump` |
| Packet analysis | Wireshark |
| Scripting | Bash |

---

## Network Topology

We created a network consisting of two endpoint namespaces connected through a third namespace acting as a router.

### Topology diagram

```text
                  ns3 (Router)
              ┌──────────────────┐
              │                  │
              │ r1          r2   │
              │                  │
              └──┬──────────┬────┘
                 │          │
              veth1        veth2
                 │          │
              ┌──┴──┐    ┌──┴──┐
              │ ns1 │    │ ns2 │
              │     │    │     │
              └─────┘    └─────┘
```

### IP Address Configuration

| Namespace | Interface | IP Address | Role |
|---|---|---|---|
| ns1 | veth1 | 10.0.1.1/24 | Endpoint 1 |
| ns3 | r1 | 10.0.1.254/24 | Router interface 1 |
| ns3 | r2 | 10.0.2.254/24 | Router interface 2 |
| ns2 | veth2 | 10.0.2.1/24 | Endpoint 2 |

### Connections

- `veth1` in `ns1` is connected to `r1` in `ns3`.
- `veth2` in `ns2` is connected to `r2` in `ns3`.
- `ns3` acts as the router between the two endpoint networks.

The endpoint namespaces use the router interfaces as their default gateways.

---

# Stage 1: Network Namespaces and Virtual Ethernet

**Objective:** Understand network namespaces and establish connectivity using virtual Ethernet interfaces.

### Concepts

**Network namespaces**

A network namespace provides an isolated network environment with its own network interfaces, routing tables, and networking configuration.

This allows us to create multiple independent network environments on a single Linux machine.

**Virtual Ethernet (veth) pairs**

A veth pair consists of two interconnected virtual Ethernet interfaces. A packet transmitted through one end is received at the other end.

We use veth pairs to connect different network namespaces.

### Work performed

- Worked with Linux network namespaces.
- Created isolated networking environments.
- Used virtual Ethernet interfaces to connect namespaces.
- Assigned IP addresses and brought interfaces up.
- Used `ping` to test connectivity.

### Key learning

Network namespaces allow multiple isolated network environments to run on the same host, while veth pairs provide connectivity between them.

---

# Stage 2: Routing Between Network Namespaces

**Objective:** Introduce a third namespace as a router and establish communication between two different networks.

### Work performed

We configured `ns3` as a router between `ns1` and `ns2`.

The two endpoint networks were:

- `10.0.1.0/24`
- `10.0.2.0/24`

We configured default routes on both endpoints.

On `ns1`:

```bash
ip route add default via 10.0.1.254
```

On `ns2`:

```bash
ip route add default via 10.0.2.254
```

We enabled IPv4 forwarding inside the router namespace:

```bash
ip netns exec ns3 sysctl -w net.ipv4.ip_forward=1
```

### Connectivity verification

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

The ping was successful, confirming that packets could travel from `ns1` to `ns2` through `ns3`.

### Key learning

- A router forwards packets between different IP networks.
- Default routes specify where packets should be sent when no more specific route matches.
- IPv4 forwarding must be enabled for a Linux namespace to route packets between interfaces.

---

# Stage 3: Packet Capture and Analysis

**Objective:** Capture network traffic and inspect Ethernet, IPv4, and ICMP headers.

### Tools used

- `tcpdump` – Command-line packet capture tool.
- Wireshark – Graphical packet analysis tool.

### Packet capture

We generated ICMP traffic using ping and captured packets at different points in the topology.

Capture locations:

1. `ns1:veth1`
2. `ns3:r1`
3. `ns3:r2`

Example capture command:

```bash
sudo ip netns exec ns1 tcpdump -i veth1 -nn -w capture.pcap icmp
```

The captures were saved as PCAP files and inspected using Wireshark.

### Header analysis

We inspected the following protocol headers:

**Ethernet II**

- Source MAC address
- Destination MAC address
- EtherType

**IPv4**

- Source and destination IP addresses
- TTL
- Identification
- Total Length
- Header checksum

**ICMP**

- ICMP Type
- Code
- Checksum
- Identifier
- Sequence number

### Observations

1. The source and destination IP addresses remained unchanged while packets were forwarded through the router.
2. The Ethernet source and destination MAC addresses changed at each network hop.
3. The TTL value decreased by one when the packet passed through the router.
4. The IPv4 header checksum was updated because the TTL field changed.
5. ICMP Echo Request packets use Type 8, while Echo Reply packets use Type 0.

For the default ping packet:

```text
IPv4 Header = 20 bytes
ICMP Message = 64 bytes
Total IPv4 Packet = 84 bytes
```

### Key learning

IP addresses identify the communicating endpoints, whereas MAC addresses are used for communication over individual network links.

Routers forward packets using the destination IP address and construct a new link-layer frame for the next hop.

---

# Stage 4: MTU and IPv4 Fragmentation

**Objective:** Understand the effect of MTU on packet transmission and observe IPv4 fragmentation.

### What is MTU?

MTU (Maximum Transmission Unit) is the maximum size of an IP packet that can be transmitted over a network link without fragmentation.

The default MTU of our veth interfaces was 1500 bytes.

We reduced the MTU of the `ns3`–`ns2` link to 500 bytes.

### Changing the MTU

```bash
sudo ip -n ns3 link set dev r2 mtu 500
sudo ip -n ns2 link set dev veth2 mtu 500
```

We changed both ends of the veth link to ensure consistent MTU configuration.

### Calculating the maximum ICMP payload

For a normal IPv4 packet without IP options:

```text
IPv4 Header = 20 bytes
ICMP Header = 8 bytes
MTU = 500 bytes
```

Therefore:

```text
Maximum ICMP Payload
= MTU - IPv4 Header - ICMP Header
= 500 - 20 - 8
= 472 bytes
```

### Experiment 1: Packet fits within MTU

We used:

```bash
sudo ip netns exec ns1 ping -M do -s 472 -c 4 10.0.2.1
```

The ping succeeded.

The complete IPv4 packet size was:

```text
472 + 8 + 20 = 500 bytes
```

### Experiment 2: Packet exceeds MTU with DF set

We increased the payload by one byte:

```bash
sudo ip netns exec ns1 ping -M do -s 473 -c 4 10.0.2.1
```

The ping failed with:

```text
Frag needed and DF set (mtu = 500)
```

The complete IPv4 packet size was:

```text
473 + 8 + 20 = 501 bytes
```

Since the packet exceeded the outgoing link MTU and the Don't Fragment (DF) flag was set, the router could not fragment it.

Instead, it returned an ICMP Fragmentation Needed error.

### Experiment 3: Allow fragmentation

We then allowed fragmentation:

```bash
sudo ip netns exec ns1 ping -M dont -s 473 -c 4 10.0.2.1
```

The ping succeeded.

This demonstrated that the router could fragment an oversized IPv4 packet when fragmentation was allowed.

### Capturing the fragments

We captured packets on the router's outgoing interface:

```bash
sudo ip netns exec ns3 tcpdump \
-i r2 -nn -vv -c 8 \
-w /tmp/stage4-fragments.pcap \
'ip src 10.0.1.1 and dst 10.0.2.1'
```

We generated traffic from another terminal:

```bash
sudo ip netns exec ns1 ping -M dont -s 473 -c 4 10.0.2.1
```

We inspected the capture using:

```bash
sudo tcpdump -nn -vv -r /tmp/stage4-fragments.pcap
```

### Observed fragmentation

The original IPv4 packet was 501 bytes:

```text
IPv4 Header = 20 bytes
IP Payload = 481 bytes
Total = 501 bytes
```

It was divided into two fragments:

| Property | Fragment 1 | Fragment 2 |
|---|---:|---:|
| Total IP length | 500 bytes | 21 bytes |
| Fragment offset | 0 | 480 bytes |
| More Fragments (MF) | 1 | 0 |
| IP payload | 480 bytes | 1 byte |

The two fragments shared the same IPv4 Identification value, allowing the destination to associate them during reassembly.

**Important observation:**

The IPv4 fragment offset is measured in units of 8 bytes. The `tcpdump` output displayed the offset in bytes, which is why the second fragment showed:

```text
offset 480
```

The first fragment contained the ICMP header and the first 472 bytes of ICMP data.

The second fragment contained only the remaining 1 byte of IP payload. It did not contain another ICMP header.

### Key learning

- MTU determines the maximum IP packet size that can be transmitted over a link without fragmentation.
- The DF flag prevents IPv4 fragmentation.
- When DF is set and a packet exceeds the outgoing MTU, the router returns an ICMP Fragmentation Needed message.
- IPv4 fragmentation splits the IP payload into smaller fragments.
- Each fragment has its own IPv4 header.
- The destination reassembles the fragments before passing the complete ICMP message to the ICMP layer.

---

# Stage 5: Automating Network Setup and Teardown

**Objective:** Automate the creation and removal of the network topology using shell scripts.

We created two scripts:

- `setup.sh`
- `teardown.sh`

### 1. Setup script

The `setup.sh` script performs the following operations:

1. Removes existing namespaces if present.
2. Creates `ns1`, `ns2`, and `ns3`.
3. Creates the veth pairs.
4. Moves interfaces into their respective namespaces.
5. Assigns IP addresses.
6. Brings up the interfaces.
7. Configures default routes.
8. Enables IPv4 forwarding inside `ns3`.

Run it using:

```bash
sudo ./setup.sh
```

The script uses:

```bash
set -e
```

to stop execution if an unexpected command fails.

It also removes existing namespaces before creating new ones, allowing us to recreate a fresh topology.

### 2. Teardown script

The `teardown.sh` script removes all three namespaces.

```bash
sudo ./teardown.sh
```

Deleting a namespace also removes the network interfaces contained inside it.

We verified that the namespaces were removed using:

```bash
sudo ip netns list
```

The command returned no namespaces after successful teardown.

### 3. Testing automation

After testing teardown, we ran the setup script again:

```bash
sudo ./setup.sh
```

We verified namespace creation:

```bash
sudo ip netns list
```

Then we tested connectivity:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

Observed result:

```text
4 packets transmitted, 4 received, 0% packet loss
```

This confirmed that the topology was successfully recreated and routing was working.

### Why have two scripts?

Although `setup.sh` also removes existing namespaces, its purpose is to prepare a fresh topology before creating it.

`teardown.sh` is used independently when we want to remove the topology after experimentation without creating it again.

### Key learning

Shell scripts make network experiments reproducible and reduce the need to manually execute multiple configuration commands.

---

## Final Project Structure

```text
Tulip_Practice
├── week-1
│   ├── stage-1-two-namespaces
│   │   └── implementation.md
│   ├── stage-2-router
│   │   └── implementation.md
│   ├── stage-3-packet-capture
│   │   ├── implementation.md
│   │   ├── stage3-ns1.pcap
│   │   ├── stage3-ns3-r1.pcap
│   │   └── stage3-ns3-r2.pcap
│   ├── stage-4-mtu
│   │   ├── implementation.md
│   │   └── stage4-fragments.pcap
│   └── stage-5-automation
│       └── implementation.md
├── setup.sh
└── teardown.sh
```

Each stage directory contains its corresponding implementation notes and any saved experiment artifacts.

## Overall Learnings

Through this week's experiments, I gained practical experience with:

1. Linux network namespaces and network isolation.
2. Virtual Ethernet pairs and communication between namespaces.
3. IP addressing, routing, and IPv4 packet forwarding.
4. Ethernet, IPv4, and ICMP packet structures.
5. Packet capture and analysis using `tcpdump` and Wireshark.
6. TTL changes and MAC address rewriting during routing.
7. MTU, the DF flag, and IPv4 fragmentation.
8. Automating network configuration using Bash scripts.

## Conclusion

Week 1 provided hands-on exposure to fundamental networking concepts using Linux networking tools.

By building a virtual routed network, capturing and inspecting packets, experimenting with MTU and fragmentation, and automating the environment, I developed a better understanding of how packets move through a network and how Linux handles network configuration and forwarding.