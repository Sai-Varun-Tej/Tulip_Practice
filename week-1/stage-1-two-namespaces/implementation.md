# Stage 1 — Communication Between Two Network Namespaces

## 1. Objective  

Create two isolated Linux network namespaces and connect them using a Virtual Ethernet (veth) pair. Assign IP addresses to both namespaces and verify connectivity using ICMP ping.

## 2. Network Topology

```text
       Namespace: ns1
       10.0.0.1/24
            |
          veth1
            |
       Virtual Ethernet
          Pair
            |
          veth2
            |
       Namespace: ns2
       10.0.0.2/24
```

## 3. Implementation

### Step 1: Create Network Namespaces

```bash
sudo ip netns add ns1
sudo ip netns add ns2
```

Verify:

```bash
sudo ip netns list
```

### Step 2: Create a veth Pair

```bash
sudo ip link add veth1 type veth peer name veth2
```

A veth pair consists of two interconnected virtual Ethernet interfaces. Packets transmitted through one interface are received by its peer.

### Step 3: Move Interfaces Into Namespaces

```bash
sudo ip link set veth1 netns ns1
sudo ip link set veth2 netns ns2
```

Each namespace now owns one end of the veth pair.

### Step 4: Assign IP Addresses

```bash
sudo ip netns exec ns1 ip addr add 10.0.0.1/24 dev veth1

sudo ip netns exec ns2 ip addr add 10.0.0.2/24 dev veth2
```

### Step 5: Bring Interfaces UP

```bash
sudo ip netns exec ns1 ip link set lo up
sudo ip netns exec ns1 ip link set veth1 up

sudo ip netns exec ns2 ip link set lo up
sudo ip netns exec ns2 ip link set veth2 up
```

Note: The loopback interface (`lo`) was also enabled in both namespaces.

### Step 6: Verify Configuration

```bash
sudo ip netns exec ns1 ip addr
sudo ip netns exec ns2 ip addr
```

Both namespaces displayed their assigned IP addresses and active network interfaces.

## 4. IP Addressing Table

| Namespace | Interface | IP Address |
|---|---|---|
| ns1 | veth1 | 10.0.0.1/24 |
| ns2 | veth2 | 10.0.0.2/24 |

Both addresses belong to the same subnet: `10.0.0.0/24`.

## 5. Connectivity Testing

Executed the following command:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.0.2
```

### Result

- Packets transmitted: 4
- Packets received: 4
- Packet loss: 0%
- Average RTT: 0.065 ms

**Result: Successful communication between ns1 and ns2.**

## 6. Concepts Learned

### Network Namespaces

Network namespaces provide isolated networking environments within Linux. Each namespace maintains its own network interfaces, IP addresses and routing tables.

### Virtual Ethernet (veth) Pair

A veth pair provides a virtual point-to-point Ethernet connection between two interfaces. It is commonly used to connect Linux network namespaces and containers.

### IP Addressing and Subnets

Both namespaces were assigned IP addresses within the same `/24` subnet. Therefore, they could communicate directly without requiring a router.

### ARP (Address Resolution Protocol)

Before sending an IPv4 packet over Ethernet, ns1 needs to discover the MAC address associated with ns2's IP address. ARP performs this resolution.

### ICMP (Internet Control Message Protocol)

The `ping` utility uses ICMP Echo Request and Echo Reply messages to test network connectivity.

## 7. Key Takeaway

Successfully created two isolated Linux network namespaces, connected them using a veth pair, configured IP addressing and verified end-to-end connectivity using ICMP.

This experiment establishes the foundation for understanding Linux virtual networking, routing and packet communication.