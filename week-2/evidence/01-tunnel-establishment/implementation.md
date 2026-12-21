# Stage 1: IKEv2 Tunnel Establishment

## 1. Objective

Establish an IPsec site-to-site tunnel between two Linux network namespaces, `ns1` and `ns2`, using strongSwan and IKEv2.

The namespaces communicate through the router namespace `ns3`. The tunnel uses:

- IKEv2 for key exchange and peer authentication.
- Pre-shared key (PSK) authentication.
- ESP for protecting IP packets.
- Tunnel mode for carrying traffic between the endpoint IP addresses.

The objective is to verify successful IKE and Child SA establishment, inspect the negotiated Security Associations (SAs), and test connectivity through the tunnel.

## 2. Steps / Implementation

### 2.1 Network topology

The Week 1 topology is reused:

```text
ns1                         ns3                         ns2
10.0.1.1/24  ---  10.0.1.254/24   10.0.2.254/24  ---  10.0.2.1/24
                       Router
```

- `ns1`: IPsec endpoint 1.
- `ns2`: IPsec endpoint 2.
- `ns3`: Router forwarding packets between the endpoints.

The tunnel endpoints are `10.0.1.1` and `10.0.2.1`.

### 2.2 Running separate strongSwan daemons

A separate `charon` daemon is run inside each endpoint namespace.

Each daemon uses:

- Its own mount namespace and private `/run` directory to avoid PID-file conflicts.
- Its own strongSwan configuration.
- Its own VICI socket for management.
- Its own log file.

Start the ns1 daemon:

```bash
sudo env REPO="$PWD" ip netns exec ns1 unshare --mount --propagation private bash -c '
mount --bind /tmp/tulip-run-ns1 /run &&
export STRONGSWAN_CONF="$REPO/week-2/config/ns1/strongswan.conf" &&
exec /usr/lib/ipsec/charon
'
```

Start the ns2 daemon in another terminal:

```bash
sudo env REPO="$PWD" ip netns exec ns2 unshare --mount --propagation private bash -c '
mount --bind /tmp/tulip-run-ns2 /run &&
export STRONGSWAN_CONF="$REPO/week-2/config/ns2/strongswan.conf" &&
exec /usr/lib/ipsec/charon
'
```

The daemons run in the foreground. Keep both terminals open.

Separate private `/run` mounts are required because both daemon instances would otherwise attempt to use the same `/run/charon.pid`.

### 2.3 Verify daemon connectivity

Check the ns1 daemon:

```bash
sudo swanctl --stats --uri unix:///tmp/charon-ns1.vici
```

Check the ns2 daemon:

```bash
sudo swanctl --stats --uri unix:///tmp/charon-ns2.vici
```

Both commands should return daemon statistics. Before tunnel establishment, the IKE SA count is zero.

The VICI interface allows `swanctl` to communicate with the corresponding `charon` instance.

### 2.4 Configure the IKE connection

The connection is defined in each endpoint's `swanctl.conf`.

The important parameters are:

| Parameter | Value |
|---|---|
| IKE version | IKEv2 |
| Connection name | `net-net` |
| Local authentication | PSK |
| Remote authentication | PSK |
| IKE proposal | `aes128-sha256-modp2048` |
| ESP proposal | `aes128-sha256` |
| Child SA mode | Tunnel |
| ns1 traffic selector | `10.0.1.1/32` |
| ns2 traffic selector | `10.0.2.1/32` |

The endpoint identities are `ns1` and `ns2`. Both configurations use the same lab-only pre-shared key.

The local and remote addresses, identities, and traffic selectors are reversed in the ns2 configuration.

### 2.5 Load the configurations

Load the ns1 configuration:

```bash
sudo swanctl --load-all \
  --file "$PWD/week-2/config/ns1/swanctl.conf" \
  --uri unix:///tmp/charon-ns1.vici
```

Load the ns2 configuration:

```bash
sudo swanctl --load-all \
  --file "$PWD/week-2/config/ns2/swanctl.conf" \
  --uri unix:///tmp/charon-ns2.vici
```

Successful loading produces messages similar to:

```text
loaded ike secret 'ike-1'
no authorities found, 0 unloaded
no pools found, 0 unloaded
loaded connection 'net-net'
successfully loaded 1 connections, 0 unloaded
```

The missing certificate-directory warnings are expected in this PSK-based setup. The connection and IKE secret still load successfully.

### 2.6 Initiate the tunnel

Initiate the Child SA from ns1:

```bash
sudo swanctl --initiate \
  --child net \
  --ike net-net \
  --uri unix:///tmp/charon-ns1.vici
```

This triggers the IKEv2 negotiation:

1. **IKE_SA_INIT:** The peers negotiate cryptographic parameters and establish keying material.
2. **IKE_AUTH:** The peers authenticate each other using the configured PSK and establish the IKE SA.
3. **Child SA establishment:** The peers negotiate the ESP parameters and traffic selectors to protect data traffic.

The successful initial negotiation establishes the IKE SA and the first Child SA.

### 2.7 Inspect the Security Associations

Inspect the ns1 SAs:

```bash
sudo swanctl --list-sas \
  --uri unix:///tmp/charon-ns1.vici
```

Inspect the ns2 SAs:

```bash
sudo swanctl --list-sas \
  --uri unix:///tmp/charon-ns2.vici
```

Verify that:

- The IKE SA state is `ESTABLISHED`.
- The Child SA state is `INSTALLED`.
- The Child SA operates in `TUNNEL` mode.
- The local and remote traffic selectors are correct.
- The inbound and outbound ESP SPIs correspond between the endpoints.

The inbound SPI at one endpoint must match the outbound SPI at the other endpoint, because the SPI identifies the receiving endpoint's inbound Security Association.

### 2.8 Test connectivity

Send ICMP packets from ns1 to ns2:

```bash
sudo ip netns exec ns1 ping -c 4 10.0.2.1
```

After the ping, inspect the SA listings again to check whether ESP packet and byte counters have increased.

The packet counters help verify that traffic is actually being carried through the IPsec tunnel, rather than merely confirming that the IKE connection was established.

## 3. Observations / Outputs

### 3.1 Configuration loading

Both endpoints successfully loaded one connection and the IKE secret.

Representative output:

```text
loaded ike secret 'ike-1'
no authorities found, 0 unloaded
no pools found, 0 unloaded
loaded connection 'net-net'
successfully loaded 1 connections, 0 unloaded
```

Although certificate-directory warnings appeared, they did not prevent the PSK secret or connection from loading.

### 3.2 IKEv2 negotiation

The initial successful negotiation showed:

```text
IKE_SA net-net[1] established between
10.0.1.1[ns1]...10.0.2.1[ns2]
```

The negotiated IKE proposal was:

```text
IKE:AES_CBC_128/HMAC_SHA2_256_128/PRF_HMAC_SHA2_256/MODP_2048
```

The Child SA was established using:

```text
ESP:AES_CBC_128/HMAC_SHA2_256_128/NO_EXT_SEQ
```

The initial Child SA establishment reported:

```text
CHILD_SA net{1} established with SPIs
c8b78098_i cb8f9666_o
```

The initiation completed successfully.

The IKE_AUTH exchange authenticated the remote endpoint using the configured PSK. The endpoints then installed the negotiated Child SA in tunnel mode.

### 3.3 Security Association details

The first successful ns1 SA listing contained:

```text
net-net: #1, ESTABLISHED, IKEv2

local 'ns1' @ 10.0.1.1[4500]
remote 'ns2' @ 10.0.2.1[4500]

AES_CBC-128/HMAC_SHA2_256_128/PRF_HMAC_SHA2_256/MODP_2048

net: #1, reqid 1, INSTALLED, TUNNEL

in  c8b78098
out cb8f9666

local  10.0.1.1/32
remote 10.0.2.1/32
```

The ns2 listing showed the reverse direction:

```text
in  cb8f9666
out c8b78098

local  10.0.2.1/32
remote 10.0.1.1/32
```

This confirms that the outbound SPI at one endpoint is the inbound SPI at the other endpoint.

The two endpoints therefore have matching Security Associations for traffic in both directions.

### 3.4 Connectivity test

The successful ping test produced:

```text
4 packets transmitted, 4 received, 0% packet loss
```

The tunnel successfully carried traffic between the two endpoint namespaces.

After the ping, the ESP packet and byte counters can be inspected using `swanctl --list-sas`. An increase in these counters confirms that protected traffic has passed through the Child SA.

### 3.5 Screenshots and evidence

The terminal screenshots are maintained in:

```text
week-2/evidence/01-tunnel-establishment/
```

| Screenshot | Evidence |
|---|---|
| `01-daemons.png` | Running `charon` processes and VICI daemon statistics at both endpoints. |
| `02-config-loaded.png` | Configuration-loading commands and their output for ns1 and ns2. |
| `03-ike-handshake.png` | A later Child SA creation exchange using `CREATE_CHILD_SA`, including the negotiated ESP proposal and new SPIs. |
| `04-established-sas.png` | SA listings from both endpoints, showing the established IKE SA and installed Child SAs. |
| `05-tunnel-ping.png` | Successful ping and updated ESP packet and byte counters. |

**Note:** The screenshots were captured during a later verification run, after an IKE SA was already established. Therefore, the initiation screenshot shows an additional Child SA being created through `CREATE_CHILD_SA`, rather than the original `IKE_SA_INIT` and `IKE_AUTH` exchange. The SPIs shown in later screenshots differ from the first successful run because SPIs are negotiated dynamically and can change between SA establishments.

## 4. Issues Faced & Fixes

### 4.1 Multiple charon instances sharing the same PID file

**Issue:** Starting two strongSwan daemons caused a PID-file conflict because both attempted to use the shared `/run/charon.pid`.

**Fix:** Each daemon was placed in a separate mount namespace with a private `/run` directory.

The working launch sequence runs `ip netns exec` before creating the private mount namespace. This ensures that the network namespace remains accessible while `/run` is mounted privately.

### 4.2 strongSwan starter automatically restarting

**Issue:** The `strongswan-starter` service could automatically start another daemon.

**Fix:** The service was disabled and stopped:

```bash
sudo systemctl disable --now strongswan-starter
```

The lab uses manually launched `charon` processes instead.

### 4.3 Missing certificate-directory warnings

**Issue:** `swanctl --load-all` displayed warnings about missing certificate and key directories.

**Cause:** The configuration directory does not contain certificate-related folders. This experiment uses PSK authentication, so certificates are not required.

**Resolution:** Verified that the IKE secret and connection loaded successfully. No certificate directories were needed.

### 4.4 Network namespaces disappearing after WSL restart

**Issue:** Network namespaces do not persist across a WSL environment restart.

**Fix:** Recreate the Week 1 topology using the existing Week 1 setup script before starting the Week 2 experiment.

### 4.5 Separate daemon runtime directories

**Issue:** Both `charon` instances use the default runtime directory, which can cause conflicts when running multiple instances.

**Fix:** Created separate runtime directories for the two endpoints and bind-mounted them privately:

- `/tmp/tulip-run-ns1` for ns1.
- `/tmp/tulip-run-ns2` for ns2.

This allowed both daemon instances to run independently while using their respective network namespaces and VICI sockets.

---

**Result:** The IKEv2 IPsec tunnel was successfully established between `ns1` and `ns2`. Both endpoints authenticated using PSK, negotiated IKE and ESP parameters, and installed the Child SA in tunnel mode. End-to-end connectivity was verified with a successful ping, and ESP counters confirmed that traffic passed through the tunnel.