#!/bin/bash
set -e
 
# Remove existing namespaces if they exist
for ns in ns1 ns2 ns3; do
    ip netns del "$ns" 2>/dev/null || true
done

# Create namespaces
ip netns add ns1
ip netns add ns2
ip netns add ns3

# Create veth pairs
ip link add veth1 type veth peer name r1
ip link add veth2 type veth peer name r2

# Move interfaces into namespaces
ip link set veth1 netns ns1
ip link set r1 netns ns3
ip link set veth2 netns ns2
ip link set r2 netns ns3

# Configure IP addresses
ip -n ns1 addr add 10.0.1.1/24 dev veth1
ip -n ns3 addr add 10.0.1.254/24 dev r1
ip -n ns3 addr add 10.0.2.254/24 dev r2
ip -n ns2 addr add 10.0.2.1/24 dev veth2

# Bring interfaces up
for ns in ns1 ns2 ns3; do
    ip -n "$ns" link set lo up
done

ip -n ns1 link set veth1 up
ip -n ns2 link set veth2 up
ip -n ns3 link set r1 up
ip -n ns3 link set r2 up

# Configure default routes
ip -n ns1 route add default via 10.0.1.254
ip -n ns2 route add default via 10.0.2.254

# Enable IPv4 forwarding on router
ip netns exec ns3 sysctl -w net.ipv4.ip_forward=1

echo "Network topology created successfully!"
