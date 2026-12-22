# Stage 7: strongSwan Setup and Teardown Automation

## Objective

Automate the creation and removal of the Week 2 IPsec testbed, including starting and stopping strongSwan in both endpoint network namespaces and automatically establishing the IPsec tunnel.

## Steps / Implementation

### 1. Created Week 2 automation scripts

Created two new scripts under `week-2/scripts/`:

- `setup.sh` – Creates the network namespaces, configures virtual Ethernet interfaces, assigns IP addresses, configures routes, enables IP forwarding, starts strongSwan in `ns1` and `ns2`, loads their configurations, and initiates the IPsec tunnel.
- `teardown.sh` – Stops processes in all three namespaces, removes the namespaces, and cleans up stale VICI sockets.

The existing Week 1 scripts were left unchanged.

### 2. Automated strongSwan startup

The setup script starts `/usr/lib/ipsec/charon` separately inside `ns1` and `ns2`.

Each daemon uses its corresponding configuration:

- `week-2/config/ns1/strongswan.conf`
- `week-2/config/ns2/strongswan.conf`

Separate mount namespaces and runtime directories are used to isolate the two daemons.

The script waits until both VICI sockets become available before proceeding.

### 3. Automated configuration loading

The setup script uses `swanctl --load-all` with the respective endpoint configuration files.

Both endpoints successfully loaded:

- IKE connection: `net-net`
- Authentication secret: `ike-1`
- Child SA: `net`

The loaded configurations were verified using `swanctl --list-conns`.

### 4. Automated tunnel establishment

After loading both endpoint configurations, `setup.sh` automatically initiates the tunnel using:

```bash
swanctl --initiate --child net --uri unix:///tmp/charon-ns1.vici
```

The output confirmed:

- IKEv2 Security Association established successfully.
- PSK authentication completed successfully.
- Child SA installed successfully.
- ESP encryption using AES-CBC-128 and HMAC-SHA2-256-128.

The setup script reports successful completion only after the tunnel initiation command succeeds.

### 5. Verification of protected traffic

A ping test was performed after automated tunnel establishment:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

Result:

- 4 packets transmitted.
- 4 packets received.
- 0% packet loss.

The `swanctl --list-sas` output showed:

- Outbound ESP: 4 packets, 336 bytes.
- Inbound ESP: 4 packets, 336 bytes.

This confirmed that the ping traffic passed through the installed IPsec Child SA.

### 6. Teardown and repeatability

Executed `teardown.sh` to stop processes in the namespaces and remove the complete testbed.

The teardown completed successfully.

The setup script was also executed again after cleanup. The topology was recreated, both strongSwan daemons started, both endpoint configurations loaded, and the IPsec tunnel was established automatically.

This demonstrated that the automation could be reused after cleanup.

## Observations / Outputs

- Both strongSwan daemons started successfully.
- Both VICI interfaces became available.
- Both endpoint configurations loaded successfully.
- The IKE_SA and Child SA were established automatically by `setup.sh`.
- Protected ping traffic passed successfully between the endpoints.
- ESP packet counters increased after protected traffic was transmitted.
- Teardown removed the namespaces and their processes.
- Setup worked again after teardown.

The configuration-loading output included warnings about missing default certificate and private-key directories. These directories were not required for this PSK-based experiment; the connection and PSK secret loaded successfully.

## Issues Faced & Fixes

1. **Log directory missing:** Added automatic creation of `week-2/logs/` in the setup script.
2. **Existing strongSwan processes:** Added cleanup before recreating namespaces to avoid conflicts with previously running processes.
3. **Daemon readiness:** Added a VICI socket readiness check to ensure both strongSwan instances were running before loading configurations.
4. **Tunnel initiation dependency:** Initially, the tunnel had to be initiated manually after setup. Moved the `swanctl --initiate` command into `setup.sh` so tunnel establishment is now part of the automated workflow.

## Screenshots

The following screenshots are stored in `week-2/evidence/07-automation/`:

1. `01-automated-setup.png` – First part of setup script execution, showing topology creation and strongSwan startup.
2. `02-automated-tunnel-establishment.png` – Configuration loading, IKE_SA and Child SA establishment, and successful setup completion.
3. `03-ipsec-verification.png` – Successful ping and `swanctl --list-sas` output showing the established tunnel and ESP counters.
4. `04-automated-teardown.png` – Successful execution of the teardown script.

## Conclusion

Week 2 setup and teardown were automated successfully. The setup script creates the network topology, starts strongSwan in both endpoint namespaces, loads the IPsec configurations, and automatically establishes the IPsec tunnel. Successful tunnel establishment, protected ping traffic, and ESP packet counters verified the resulting setup. The teardown script cleanly removes the testbed, allowing the workflow to be repeated.