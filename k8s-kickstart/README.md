# k8s-kickstart

An Ansible role that automates preparation of Linux nodes as Kubernetes cluster prerequisites. Ensures all nodes are in a known, correct state before Kubernetes components are installed.

This role implements comprehensive prerequisite configuration for Kubernetes clusters on RedHat-based systems (Rocky Linux, CentOS, Fedora, RHEL) to maintain idempotency and prevent silent failures common with Kubernetes deployment.

## Requirements

- **Ansible**: 2.9 or later
- **Target OS**: RedHat-based Linux (Rocky Linux, RHEL, CentOS 8+, Fedora)
- **Access**: Root or sudo access on target nodes
- **Firewall**: firewalld should be installed (not disabled)
- **Network**: All nodes must have network connectivity and resolved hostnames

## Role Variables

### Hosts Configuration

```yaml
k8s_hosts:
  - name: k8s-master
    ip: 192.168.1.10
  - name: k8s-worker1
    ip: 192.168.1.11
  - name: k8s-worker2
    ip: 192.168.1.12
```

List of Kubernetes cluster nodes for `/etc/hosts` configuration. Each node must have a name and IP address.

### Firewall Ports - Control Plane

```yaml
control_node_ports:
  - port: 6443
    protocol: tcp
    comment: Kubernetes API server
  - port: 2379-2380
    protocol: tcp
    comment: etcd server client API
  - port: 10250
    protocol: tcp
    comment: Kubelet API
  - port: 10259
    protocol: tcp
    comment: kube-scheduler
  - port: 10257
    protocol: tcp
    comment: kube-controller-manager
```

Ports required for control plane nodes. Automatically opened via firewalld on nodes in the `control_plane` inventory group.

### Firewall Ports - Worker Nodes

```yaml
worker_node_ports:
  - port: 10250
    protocol: tcp
    comment: Kubelet API
  - port: 10256
    protocol: tcp
    comment: kube-proxy
  - port: 4194
    protocol: tcp
    comment: kubelet cAdvisor
```

Ports required for worker nodes. Automatically opened via firewalld on nodes in the `workers` inventory group.

### Kernel Modules

```yaml
k8s_kernel_modules:
  - br_netfilter # Bridge netfilter for iptables on bridge interfaces
  - overlay # OverlayFS for container image storage
```

Kernel modules required for Kubernetes networking. These are loaded at boot and immediately.

### Sysctl Parameters

```yaml
k8s_sysctl_params:
  net.bridge.bridge-nf-call-iptables: 1 # Allow iptables on bridges
  net.bridge.bridge-nf-call-ip6tables: 1 # Allow IPv6 iptables on bridges
  net.ipv4.ip_forward: 1 # Enable IP forwarding
  net.ipv4.conf.all.forwarding: 1 # Global IP forwarding
  net.ipv4.conf.default.forwarding: 1 # IP forwarding on new interfaces
```

Networking parameters required for Kubernetes pod-to-pod communication. Set to persist across reboots.

### Containerd Configuration

```yaml
containerd_config_version: 3
containerd_cgroup_driver: systemd # Must match kubelet cgroup driver
containerd_storage_type: overlay2 # OverlayFS storage driver
```

Containerd container runtime configuration. The cgroup driver must match kubelet's configuration.

### Required Inventory Variable

- `node_hostname`: The hostname for the current node (hosts should be in `control_plane` or `workers` group)

## Dependencies

None. The role is self-contained and does not depend on other Galaxy roles.

## Phase Breakdown

### Phase 1: Security Updates

- Applies all available security updates via `dnf update`

### Phase 2: Hostname and Network

- Sets node hostname to `{{ node_hostname }}.{{ cluster_domain }}`
- Configures `/etc/hosts` with all cluster nodes for DNS resolution
- Uses block markers for idempotent updates

### Phase 3: Swap Disabling

- Queries current swap status to determine if action needed
- Disables active swap with `swapoff -a`
- Removes swap entries from `/etc/fstab` for permanent disabling
- **Why**: Kubernetes does not support swap; it causes unpredictable performance

### Phase 4: Kernel Modules

- Loads `br_netfilter` and `overlay` modules at boot via `/etc/modules-load.d/k8s.conf`
- Loads modules immediately with `modprobe`
- Verifies modules are present with `lsmod`

**Why**:

- `br_netfilter`: Allows iptables/netfilter to work on bridge interfaces (required for pod networking)
- `overlay`: Enables OverlayFS for container image storage layers

### Phase 5: Sysctl Parameters

- Creates persistent sysctl configuration in `/etc/sysctl.d/99-k8s.conf`
- Applies parameters immediately using `ansible.posix.sysctl`
- Verifies settings persist across reboots

**Why**:

- `net.bridge.bridge-nf-call-iptables=1`: Ensures iptables rules apply to bridged traffic
- `net.ipv4.ip_forward=1`: Enables routing between nodes for pod-to-pod communication
- IPv6 callouts: IPv6 analogs for dual-stack capability

### Phase 6: Firewall Configuration

- Ensures firewalld is started and enabled (not disabled)
- Opens control plane ports on nodes in `control_plane` group
- Opens worker ports on nodes in `workers` group
- Reloads firewalld to apply all rules atomically

**Port Reference**:

- **6443/tcp**: Kubernetes API server (control plane)
- **2379-2380/tcp**: etcd peer communication (control plane only)
- **10250/tcp**: kubelet API (all nodes)
- **10256/tcp**: kube-proxy (worker nodes)
- **10259/tcp**: kube-scheduler (control plane only)
- **10257/tcp**: kube-controller-manager (control plane only)
- **4194/tcp**: kubelet cAdvisor metrics (worker nodes)

**Cgroup Driver Mismatch Impact**: If kubelet is configured with `cgroupfs` but containerd uses `systemd` (or vice versa), containers will fail to start with cryptic resource limit errors.

### Phase 7: Containerd Installation

- Installs containerd package from distribution repositories
- Generates default configuration
- Sets `SystemdCgroup = true` in containerd config (matches kubelet default)
- Starts and enables containerd service

**Why systemd cgroup driver**:

- Matches kubelet's default cgroup driver
- More reliable process tracking and resource cleanup
- Recommended by Kubernetes project
- Any mismatch between kubelet and containerd cgroup drivers causes container startup failures

### Phase 8: Verification

- Checks hostname is set correctly
- Confirms swap is disabled
- Verifies kernel modules are loaded
- Checks sysctl parameters are applied
- Confirms containerd service is active
- Tests containerd CLI works
- Verifies firewalld is running
- Displays comprehensive verification summary

## Example Playbook

### Inventory File (`inventory.yml`)

```yaml
---
all:
  children:
    control_plane:
      hosts:
        rocky-master:
          ansible_host: 192.168.1.10
          node_hostname: k8s-master
    workers:
      hosts:
        rocky-worker1:
          ansible_host: 192.168.1.11
          node_hostname: k8s-worker1
        rocky-worker2:
          ansible_host: 192.168.1.12
          node_hostname: k8s-worker2
  vars:
    ansible_user: root
```

### Playbook File (`site.yml`)

```yaml
---
- name: Prepare Kubernetes cluster prerequisites
  hosts: all
  gather_facts: true
  become: true
  roles:
    - k8s-kickstart
```

### Run the Playbook

```bash
# Test syntax
ansible-playbook -i inventory.yml site.yml --syntax-check

# Run with verbose output
ansible-playbook -i inventory.yml site.yml -v

# Run against specific group
ansible-playbook -i inventory.yml site.yml -l control_plane
```

## Post-Deployment Verification

After running the role, manually verify on each node:

```bash
# Check hostname
hostname -f

# Verify swap is disabled
swapon --show

# Check kernel modules
lsmod | grep -E "br_netfilter|overlay"

# Verify sysctl parameters
sysctl net.ipv4.ip_forward
sysctl net.bridge.bridge-nf-call-iptables

# Check containerd
systemctl status containerd
ctr version
ctr plugins list

# Check firewall rules
firewall-cmd --list-all

# Verify nodes can reach each other
ping <other-node-hostname>
```

## Idempotency

This role is fully idempotent. Running it multiple times on the same node produces the same result:

- **First run**: Applies all configuration changes
- **Second+ runs**: Reports no changes (all tasks skipped or report changed=false)

This is achieved through:

- Conditional checks before destructive operations (e.g., swap status check)
- Using Ansible modules that support `state: absent/present`
- Block markers for idempotent file modifications
- Handler-triggered restarts only when configuration changes

## Troubleshooting

### "failed to create network namespace" during kubelet startup

- Check `sysctl net.ipv4.ip_forward` is 1
- Verify `br_netfilter` kernel module is loaded
- Check `net.bridge.bridge-nf-call-iptables` is 1

### Pods cannot communicate between nodes

- Verify all nodes have the same sysctl parameters applied
- Check firewall port 10250 is open between all nodes
- Confirm iptables rules are not blocking inter-node traffic

### Containerd fails to start ("connection refused")

- Verify `systemd` cgroup driver matches kubelet configuration
- Check `/etc/containerd/config.toml` has `SystemdCgroup = true`
- Review containerd logs: `journalctl -u containerd -f`

### Firewall rules not applied

- Confirm firewalld service is running: `systemctl status firewalld`
- Check rule was added: `firewall-cmd --list-ports`
- Verify zone is correct: `firewall-cmd --get-active-zones`

## License

MIT-0 (No Attribution Required)

## Author Information

Created for Kubernetes cluster automation. For questions or improvements, see the project repository.

## Acknowledgments

Prerequisites derived from official Kubernetes documentation and CRI-O/containerd installation guides.
