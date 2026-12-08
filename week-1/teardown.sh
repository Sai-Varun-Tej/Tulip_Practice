#!/bin/bash
set -e

# Remove existing namespaces
for ns in ns1 ns2 ns3; do
    ip netns del "$ns" 2>/dev/null || true
done

echo "Network topology removed successfully!"
 