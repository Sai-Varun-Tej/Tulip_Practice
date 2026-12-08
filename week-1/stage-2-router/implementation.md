# Stage 2 — Building a Network with a Router

## 1. Objective 

Extend the two-namespace network from Stage 1 by introducing a third network namespace acting as a router.

The objective is to:
- Create two separate IP subnets.
- Connect both subnets through a router using veth pairs.
- Configure routing tables on the end hosts.
- Enable IPv4 forwarding on the router.
- Verify end-to-end connectivity using ICMP ping.

## 2. Network Topology

```text
          Network 1: 10.0.1.0/24

       ns1                         ns3
    10.0.1.1                    10.0.1.254
       |                            |
     veth1  <------ veth pair ----> r1
                                    |
                                [ ROUTER ]
                                    |
      veth2  <------ veth pair ----> r2
       |                            |
    10.0.2.1                    10.0.2.254
       ns2

          Network 2: 10.0.2.0/24
```

## 3. IP Addressing Table

| Namespace | Interface | IP Address |
|---|---|---|
| ns1 | veth1 | 10.0.1.1/24 |
| ns3 | r1 | 10.0.1.254/24 |
| ns3 | r2 | 10.0.2.254/24 |
| ns2 | veth2 | 10.0.2.1/24 |

## 4. Implementation

### Step 1: Remove the Previous Direct Connection

```bash
sudo ip -n ns1 link del veth1
```

Deleting one end of a veth pair automatically deletes its peer.

### Step 2: Create the Router Namespace

```bash
sudo ip netns add ns3
```

### Step 3: Create Two veth Pairs

```bash
sudo ip link add veth1 type veth peer name r1
sudo ip link add veth2 type veth peer name r2
```

### Step 4: Move Interfaces Into Their Namespaces

```bash
sudo ip link set veth1 netns ns1
sudo ip link set r1 netns ns3

sudo ip link set veth2 netns ns2
sudo ip link set r2 netns ns3
```

### Step 5: Assign IP Addresses

```bash
sudo ip netns exec ns1 ip addr add 10.0.1.1/24 dev veth1

sudo ip netns exec ns3 ip addr add 10.0.1.254/24 dev r1
sudo ip netns exec ns3 ip addr add 10.0.2.254/24 dev r2

sudo ip netns exec ns2 ip addr add 10.0.2.1/24 dev veth2
```

### Step 6: Bring Interfaces UP

```bash
sudo ip netns exec ns1 ip link set lo up
sudo ip netns exec ns1 ip link set veth1 up

sudo ip netns exec ns2 ip link set lo up
sudo ip netns exec ns2 ip link set veth2 up

sudo ip netns exec ns3 ip link set lo up
sudo ip netns exec ns3 ip link set r1 up
sudo ip netns exec ns3 ip link set r2 up
```

### Step 7: Configure Routing Tables

On ns1:

```bash
sudo ip netns exec ns1 ip route add default via 10.0.1.254
```

On ns2:

```bash
sudo ip netns exec ns2 ip route add default via 10.0.2.254
```

The default gateways direct packets destined for other networks towards the router.

### Step 8: Enable IPv4 Forwarding

```bash
sudo ip netns exec ns3 sysctl -w net.ipv4.ip_forward=1
```

Output:

```text
net.ipv4.ip_forward = 1
```

Enabling IPv4 forwarding allows ns3 to route packets between its network interfaces.

## 5. Routing Table Verification

### ns1

```text
default via 10.0.1.254 dev veth1
10.0.1.0/24 dev veth1 proto kernel scope link src 10.0.1.1
```

### ns2

```text
default via 10.0.2.254 dev veth2
10.0.2.0/24 dev veth2 proto kernel scope link src 10.0.2.1
```

### ns3 (Router)

```text
10.0.1.0/24 dev r1 proto kernel scope link src 10.0.1.254
10.0.2.0/24 dev r2 proto kernel scope link src 10.0.2.254
```

The router automatically learns connected routes when IP addresses are assigned to its interfaces.

## 6. Connectivity Testing

From ns1 to ns2:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

Result:
- Packets transmitted: 4
- Packets received: 4
- Packet loss: 0%
- TTL observed: 63

From ns2 to ns1:

```bash
sudo ip netns exec ns2 ping -c 4 10.0.1.1
```

Result:
- Packets transmitted: 4
- Packets received: 4
- Packet loss: 0%
- TTL observed: 63

**Result: Successful bidirectional communication through ns3.**

## 7. Concepts Learned

### Routing

Routing determines how packets reach destinations outside the directly connected subnet.

### Default Gateway

A default gateway is the next-hop router used when a destination does not match a more specific routing-table entry.

### IP Forwarding

IP forwarding allows a Linux system to forward packets between network interfaces instead of processing only packets addressed to itself.

Without IPv4 forwarding, ns3 cannot function as an IPv4 router.

### TTL (Time To Live)

IPv4 routers decrement the TTL value of forwarded packets by one.

In this experiment:
- Initial TTL: 64
- TTL observed at destination: 63

This confirms that the packet traversed one router.

### Connected Routes

Linux automatically creates routes for directly connected networks when an IP address is assigned to an interface.

## 8. Key Takeaway

Successfully built a three-namespace virtual network with two separate subnets connected through a Linux router.

Configured default gateways, enabled IPv4 forwarding and verified bidirectional communication.

This experiment demonstrates the fundamentals of IP routing and packet forwarding in Linux.