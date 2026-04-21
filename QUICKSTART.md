# QUICKSTART — Rebuild from Scratch

Step-by-step walkthrough from bare VMs to a fully deployed homelab cluster. For architecture and variable reference see [README.md](README.md) and [CONFIGURATION.md](CONFIGURATION.md).

> **Tip:** Put your vault password in a file and reference it from `ansible.cfg` (`vault_password_file = ./vault-pass.txt`) so you don't have to retype it for every playbook. Add that file to `.gitignore`.

---

## Assumed starting state

- **3 VMs** (control plane + 2 workers) running RHEL/Rocky 9 or 10 with:
  - Static IPs on the same L2 network
  - An admin user with `sudo` (passwordless ideal)
  - `sshd` running
- **A Kubernetes-ready network**: ideally a private range where you can reserve ~10 IPs for MetalLB (for the Gateway VIP and any LoadBalancer services).
- **Optional — Tailscale** for external admin access without punching holes in your firewall.

### Where you work from

- The **control plane node is the Ansible controller**. All playbooks run from there against `inventory`; it has SSH to the workers.
- For external access, install Tailscale on the control plane, advertise your LAN subnet, and use split DNS so `{{ cluster_domain }}` resolves via that node.

---

## 0. Repo setup

```bash
git clone <your-fork>
cd k8s-kickstart

cp ansible.cfg.example        ansible.cfg
cp inventory.example          inventory
cp group_vars/all/config.yml.example   group_vars/all/config.yml
cp group_vars/all/secrets.yml.example  group_vars/all/secrets.yml
```

Edit `inventory` with your node FQDNs and IPs. Edit `config.yml` — at minimum set `cluster_domain`, `metallb_ip_pool_range`, `gateway_loadbalancer_ip`, and all `*_hostname` values you care about. Fill in real secrets in `secrets.yml`.

Encrypt secrets:

```bash
ansible-vault encrypt group_vars/all/secrets.yml
```

Install dependencies on the control plane:

```bash
sudo ./install_ansible.sh
pip3 install kubernetes
ansible-galaxy collection install kubernetes.core ansible.posix
```

---

## 1. Distribute SSH keys

Ansible runs from the control plane and SSHes to workers (and to itself):

```bash
ssh-keygen -t ed25519 -f ~/.ssh/id_ed25519 -N ""

# Copy to every node including the control plane itself
ssh-copy-id <admin>@<node01>
ssh-copy-id <admin>@<node02>
ssh-copy-id <admin>@<node03>

ansible -i inventory all -m ping   # expect all three to pong
```

---

## 2. Set node hostnames

Do this before joining Tailscale — Tailscale reads the OS hostname at registration. The `hostname` tag is idempotent and doesn't touch cluster state.

```bash
ansible-playbook site.yml -K --ask-vault-pass --tags hostname
ansible -i inventory all -m command -a "hostname -f"
```

---

## 3. (Optional) Tailscale

Install on every node, then on the control plane advertise your LAN subnet so Tailscale clients can reach `LoadBalancer` VIPs:

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up --authkey=tskey-auth-XXXX
```

Control plane only:

```bash
sudo tailscale up --advertise-routes=<your-lan-cidr>

echo 'net.ipv4.ip_forward = 1'           | sudo tee -a /etc/sysctl.d/99-tailscale.conf
echo 'net.ipv6.conf.all.forwarding = 1'  | sudo tee -a /etc/sysctl.d/99-tailscale.conf
sudo sysctl -p /etc/sysctl.d/99-tailscale.conf
```

Then approve the subnet route in the Tailscale admin UI.

---

## 4. Bootstrap the cluster

Installs containerd + kubeadm on all nodes, runs `kubeadm init` on the control plane, joins the workers.

```bash
ansible-playbook site.yml -K --ask-vault-pass \
  --tags setup,k8s_install,control_plane,kubectl_config,worker_join,cilium_cli
```

Deploy the CNI (Cilium):

```bash
ansible-playbook site.yml --ask-vault-pass --tags helm
```

Verify nodes Ready + Hubble flows:

```bash
ansible-playbook site.yml --ask-vault-pass \
  --tags node_verify,coredns,cilium_verify,cilium_test,hubble

kubectl get nodes   # all three Ready
```

---

## 5. Platform services

Run in order:

```bash
ansible-playbook playbooks/deploy-local-path-provisioner.yml --ask-vault-pass
ansible-playbook playbooks/deploy-cert-manager.yml --ask-vault-pass
ansible-playbook playbooks/deploy-metallb.yml --ask-vault-pass
ansible-playbook playbooks/deploy-gateway-api.yml --ask-vault-pass
ansible-playbook playbooks/configure-node-firewall.yml --ask-vault-pass
ansible-playbook playbooks/configure-coredns.yml -K --ask-vault-pass
ansible-playbook playbooks/configure-node-dns.yml -K --ask-vault-pass

# Apps — run whatever you want, in any order
ansible-playbook playbooks/deploy-awx.yml --ask-vault-pass
ansible-playbook playbooks/deploy-harbor.yml --ask-vault-pass
ansible-playbook playbooks/deploy-harbor-node-trust.yml -K --ask-vault-pass
ansible-playbook playbooks/deploy-kyverno.yml --ask-vault-pass
ansible-playbook playbooks/deploy-vaultwarden.yml --ask-vault-pass
ansible-playbook playbooks/deploy-prometheus-stack.yml --ask-vault-pass
ansible-playbook playbooks/deploy-falco.yml --ask-vault-pass
ansible-playbook playbooks/deploy-cloudflared.yml --ask-vault-pass   # only if you set cloudflared_tunnel_token
```

Why this order for the platform layer:

- **local-path-provisioner** — default StorageClass; anything with a PVC needs it.
- **cert-manager** — bootstraps `selfsigned-issuer`, then creates an internal CA and `ca-issuer` ClusterIssuer. Every app cert chains to that CA so clients only need to trust one root.
- **metallb** — hands out LoadBalancer IPs for the Gateway and any legacy ingress.
- **gateway-api** — installs the **experimental** CRDs (required — Cilium watches `TLSRoute`), flips `gatewayAPI.enabled=true` on Cilium, and creates the wildcard `*.{{ cluster_domain }}` cert + shared Gateway pinned to `gateway_loadbalancer_ip`. New apps attach HTTPRoutes to this Gateway.
- **configure-node-firewall** — opens the NodePort range (30000–32767) and adds `tailscale0` to the trusted zone on every node.
- **configure-coredns** — patches CoreDNS with a `{{ cluster_domain }}` zone and exposes it on NodePort 30053, then restarts dnsmasq to flush its cache.
- **configure-node-dns** — installs dnsmasq on the control plane as a port-53 front-end to the CoreDNS NodePort.
- **harbor-node-trust** — fetches the internal CA out of the cluster and installs it on every node (containerd `certs.d` + OS trust store) so pods can pull from Harbor.
- **cloudflared** — publishes selected in-cluster Services to the public internet via a Cloudflare Tunnel. The tunnel and its public hostname routes are managed in the Cloudflare dashboard; this playbook only runs the connector. One tunnel per environment — reusing a token makes multiple connectors join the same tunnel and Cloudflare round-robins between them.

---

## 6. Trust the internal CA on your workstation (one-time)

`ca-issuer` signs every `*.{{ cluster_domain }}` cert. Trust that one root and your browser/curl stop complaining.

On the control plane:

```bash
kubectl -n cert-manager get secret internal-ca-tls \
  -o jsonpath='{.data.ca\.crt}' | base64 -d > internal-ca.crt
```

Copy it to your workstation and trust it (macOS example):

```bash
scp <admin>@<control-plane>:~/internal-ca.crt .
sudo security add-trusted-cert -d -r trustRoot \
  -k /Library/Keychains/System.keychain internal-ca.crt
```

Quit the browser fully and reopen — cert chains are cached per session.

---

## 7. Tailscale split DNS (one-time, optional)

1. **admin.tailscale.com → DNS → Nameservers → Add custom:** control plane's Tailscale IP, restricted to `{{ cluster_domain }}`.
2. **Enable MagicDNS.**
3. **Subnet routes:** approve your LAN CIDR on the control plane if you want LAN IPs reachable from Tailscale clients.

Restart Tailscale on each client to pick up changes.

---

## 8. Verify

From the control plane:

```bash
dig @127.0.0.1 awx.<your-domain> +short       # expect gateway_loadbalancer_ip
dig @127.0.0.1 harbor.<your-domain> +short

curl -I https://awx.<your-domain>
curl -I https://harbor.<your-domain>

echo | openssl s_client -connect harbor.<your-domain>:443 \
  -servername harbor.<your-domain> 2>/dev/null \
  | openssl x509 -noout -issuer
```

Then browse to `https://awx.<your-domain>`, `https://harbor.<your-domain>`, etc. and log in with the credentials from your vault.

---

## Troubleshooting

### Inventory host doesn't match

Inventory uses FQDNs in `[control_plane]` / `[workers]`. If a playbook's `hosts: node01.example.com` skips, confirm your inventory still uses the FQDN form (not the short name).

### AWX login returns 401

The Django password got out of sync with the Secret. Reset directly:

```bash
kubectl exec -n awx deploy/awx-task -c awx-task -it -- \
  awx-manage changepassword <awx_admin_user>
```

### DNS resolves but the Gateway VIP times out from Tailscale

`tailscale0` isn't in firewalld's trusted zone on the node serving the request. Re-run `configure-node-firewall.yml`.

### CoreDNS returns the old IP after updating `internal_dns_records`

`configure-coredns.yml` restarts dnsmasq automatically (becomes root — pass `-K`). If you patched the ConfigMap manually, restart dnsmasq on the control plane yourself.

### Gateway never gets an address

If the Cilium operator started before the Gateway API CRDs existed, it disabled the gateway-api controller for that pod's lifetime and helm upgrades won't fix it. `deploy-gateway-api.yml` now forces a rollout, but if you hit it again:

```bash
kubectl -n kube-system rollout restart deploy/cilium-operator
kubectl -n kube-system rollout restart ds/cilium
kubectl -n kube-system logs deploy/cilium-operator | grep -i gateway
# Should NOT say "Required GatewayAPI resources are not found"
```

### `x509: certificate signed by unknown authority` pulling from Harbor

Nodes don't trust the internal CA. Re-run `deploy-harbor-node-trust.yml`.

### Workstation can't reach the Gateway VIP over Tailscale

Tailscale caches the subnet router table and split-DNS config on the client. After any subnet/DNS change, restart Tailscale (`sudo tailscale down && sudo tailscale up`).
