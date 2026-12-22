
#!/bin/bash
set -e

# Find project root
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"

# Ensure required directories exist
mkdir -p "$REPO/week-2/logs"

# Stop existing processes and remove old topology
cleanup() {
    for ns in ns1 ns2 ns3; do
        if ip netns list | grep -q "^$ns"; then
            for pid in $(ip netns pids "$ns" 2>/dev/null); do
                kill "$pid" 2>/dev/null || true
            done

            sleep 1

            for pid in $(ip netns pids "$ns" 2>/dev/null); do
                kill -9 "$pid" 2>/dev/null || true
            done

            ip netns del "$ns" 2>/dev/null || true
        fi
    done
}

echo "Cleaning up previous TULIP topology..."
cleanup

# Remove stale VICI sockets
rm -f /tmp/charon-ns1.vici /tmp/charon-ns2.vici

echo "Creating network namespaces..."

ip netns add ns1
ip netns add ns2
ip netns add ns3

# Create virtual Ethernet pairs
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

# Configure routes
ip -n ns1 route add default via 10.0.1.254
ip -n ns2 route add default via 10.0.2.254

# Enable router forwarding
ip netns exec ns3 sysctl -w net.ipv4.ip_forward=1

echo "Network topology created."

# Start strongSwan in both endpoint namespaces
for ns in ns1 ns2; do
    echo "Starting strongSwan in $ns..."

    mkdir -p "/tmp/tulip-run-$ns"

    REPO="$REPO" ip netns exec "$ns" \
        unshare --mount --propagation private bash -c '
            mount --bind "/tmp/tulip-run-'"$ns"'" /run
            export STRONGSWAN_CONF="$REPO/week-2/config/'"$ns"'/strongswan.conf"
            exec /usr/lib/ipsec/charon
        ' > "$REPO/week-2/logs/$ns-charon.log" 2>&1 &
done

# Wait for VICI sockets
for ns in ns1 ns2; do
    socket="/tmp/charon-$ns.vici"
    echo "Waiting for $ns strongSwan..."

    ready=false

    for i in {1..20}; do
        if [ -S "$socket" ] && \
           swanctl --stats --uri "unix://$socket" >/dev/null 2>&1; then
            ready=true
            break
        fi
        sleep 1
    done

    if [ "$ready" = false ]; then
        echo "ERROR: strongSwan failed to start in $ns."
        cleanup
        exit 1
    fi
done

# Load ns1 configuration
echo "Loading ns1 configuration..."

swanctl --load-all \
    --file "$REPO/week-2/config/ns1/swanctl.conf" \
    --uri unix:///tmp/charon-ns1.vici

# Load ns2 configuration
echo "Loading ns2 configuration..."

swanctl --load-all \
    --file "$REPO/week-2/config/ns2/swanctl.conf" \
    --uri unix:///tmp/charon-ns2.vici

# Verify ns1 connection configuration
swanctl --list-conns --uri unix:///tmp/charon-ns1.vici

# Establish IPsec tunnel
echo "Establishing IPsec tunnel..."

swanctl --initiate \
    --child net \
    --uri unix:///tmp/charon-ns1.vici

echo "IPsec tunnel established successfully."
echo "TULIP Week 2 setup completed successfully."
