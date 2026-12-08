# Stage 5: Automating Network Setup and Teardown

## Objective
 
The objective of this stage was to automate the creation and removal of the network topology using shell scripts instead of manually executing multiple networking commands every time.

We created two scripts:

- `setup.sh` – Creates and configures the network topology.
- `teardown.sh` – Removes the network topology.

## 1. Setup Script

We already had a `setup.sh` script from the previous stage. We reviewed it and used it to recreate the complete topology.

### Script: `setup.sh`

```bash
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
```

### Explanation

1. `set -e` stops the script if a command fails.
2. Existing namespaces are removed before creating new ones.
3. Three namespaces (`ns1`, `ns2`, `ns3`) are created.
4. Two veth pairs connect the endpoint namespaces to the router namespace.
5. IP addresses are assigned to all interfaces.
6. Loopback and network interfaces are brought up.
7. Default routes are configured on `ns1` and `ns2`.
8. IPv4 forwarding is enabled inside `ns3`, allowing it to route packets between the two networks.

### Executing the setup script

```bash
chmod +x setup.sh
sudo ./setup.sh
```

### Observed output

```text
net.ipv4.ip_forward = 1
Network topology created successfully!
```

We verified the namespaces using:

```bash
sudo ip netns list
```

The output showed:

```text
ns3 (id: 1)
ns2 (id: 2)
ns1 (id: 0)
```

## 2. Teardown Script

We created a separate script to remove the network topology.

### Script: `teardown.sh`

```bash
#!/bin/bash
set -e

# Remove existing namespaces
for ns in ns1 ns2 ns3; do
    ip netns del "$ns" 2>/dev/null || true
done

echo "Network topology removed successfully!"
```

### Explanation

1. The script iterates through all three namespaces.
2. `ip netns del` deletes the namespace.
3. `2>/dev/null` suppresses error messages if a namespace does not exist.
4. `|| true` allows the loop to continue even if a deletion command fails.
5. The final message confirms that the script has reached its end.

Deleting a namespace also removes the network interfaces contained within it, including the veth interfaces.

### Executing the teardown script

```bash
chmod +x teardown.sh
sudo ./teardown.sh
```

We initially inspected its execution using:

```bash
sudo bash -x ./teardown.sh
```

The trace showed that all three namespace deletion commands executed successfully.

We then verified removal using:

```bash
sudo ip netns list
```

The command returned no namespaces, confirming successful teardown.

## 3. Testing Setup and Teardown Together

After verifying teardown, we tested whether the setup script could recreate the topology.

### Step 1: Run setup

```bash
sudo ./setup.sh
```

### Step 2: Verify namespaces

```bash
sudo ip netns list
```

All three namespaces (`ns1`, `ns2`, and `ns3`) were present.

### Step 3: Verify connectivity

We tested connectivity between the two endpoint namespaces:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

### Observed output

```text
4 packets transmitted, 4 received, 0% packet loss
```

The ping was successful, confirming that the setup script correctly recreated the topology, configured routing, and enabled packet forwarding.

## 4. Learnings

- Shell scripts can automate repetitive network configuration tasks.
- Network namespaces provide isolated network environments.
- Veth pairs allow communication between different namespaces.
- Deleting a namespace removes its associated virtual network interfaces.
- Setup and teardown scripts make network experiments easier to reproduce.
- Automated setup can be verified by checking namespace creation and testing end-to-end connectivity.

## Conclusion

In this stage, we automated the creation and removal of the three-namespace network topology using `setup.sh` and `teardown.sh`.

Both scripts were tested successfully. After running the setup script, we verified that all namespaces were recreated and that communication between `ns1` and `ns2` worked with zero packet loss.

This completed the network setup and teardown automation exercise.