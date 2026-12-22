
#!/bin/bash
set -e

echo "Stopping TULIP Week 2..."

# Stop strongSwan processes and remove namespaces
for ns in ns1 ns2 ns3; do
    if ip netns list | grep -q "^$ns"; then
        echo "Stopping processes in $ns..."

        for pid in $(ip netns pids "$ns" 2>/dev/null); do
            kill "$pid" 2>/dev/null || true
        done

        sleep 1

        # Force-stop any remaining processes
        for pid in $(ip netns pids "$ns" 2>/dev/null); do
            kill -9 "$pid" 2>/dev/null || true
        done

        ip netns del "$ns" 2>/dev/null || true
    fi
done

# Remove stale VICI sockets
rm -f /tmp/charon-ns1.vici /tmp/charon-ns2.vici

echo "TULIP Week 2 teardown completed."
