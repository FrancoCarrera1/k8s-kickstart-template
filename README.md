# k8s-kickstart

Git-native Ansible platform for bootstrapping a Kubernetes cluster on bare metal or VMs, then deploying the usual homelab platform services via Helm — Cilium CNI, MetalLB, Gateway API, cert-manager, AWX, Harbor, Kyverno, Vaultwarden, kube-prometheus-stack, Falco, and Cloudflared.

This is a **template**. Fork it, drop in your own `group_vars/all/config.yml`, `group_vars/all/secrets.yml`, `inventory`, and `ansible.cfg` (copy the `.example` files), point it at your nodes, and run the playbooks.

See [CONFIGURATION.md](./CONFIGURATION.md) for a full inventory of every variable.

---

## Repo layout

```
k8s-kickstart/
├── ansible.cfg.example                        # Copy to ansible.cfg
├── inventory.example                          # Copy to inventory
├── site.yml                                   # Node bootstrap + Cilium deploy
│
├── group_vars/all/
│   ├── config.yml.example                     # Copy to config.yml
│   └── secrets.yml.example                    # Copy to secrets.yml, ansible-vault encrypt
│
├── k8s-kickstart/                             # Role: OS prereqs → kubeadm cluster → CoreDNS verify
├── k8s-helm-deploy/                           # Role: deploy Cilium via Helm (called from site.yml)
├── helm_chart/                                # Reusable role: deploy any Helm chart with Jinja values
│   └── templates/                             #   one values template per service
│
└── playbooks/
    ├── configure-coredns.yml                  # Patch CoreDNS with internal zone + NodePort
    ├── configure-node-dns.yml                 # dnsmasq on the control plane as a DNS front-end
    ├── configure-node-firewall.yml            # Open NodePort range; trust tailscale0
    ├── deploy-local-path-provisioner.yml      # Default StorageClass
    ├── deploy-cert-manager.yml                # cert-manager + internal CA bootstrap
    ├── deploy-metallb.yml                     # L2 LoadBalancer for bare metal
    ├── deploy-gateway-api.yml                 # Gateway API CRDs + shared cluster Gateway
    ├── deploy-ingress-nginx.yml               # (Optional) ingress-nginx — prefer Gateway API
    ├── deploy-awx.yml                         # AWX Operator + instance
    ├── deploy-harbor.yml                      # Harbor container registry
    ├── deploy-harbor-node-trust.yml           # Push internal CA to containerd on every node
    ├── deploy-kyverno.yml                     # Kyverno + Policy Reporter UI
    ├── deploy-vaultwarden.yml                 # Vaultwarden (Bitwarden-compatible)
    ├── deploy-prometheus-stack.yml            # Prometheus + Grafana + AlertManager
    ├── deploy-falco.yml                       # Falco + Falcosidekick + UI
    └── deploy-cloudflared.yml                 # Cloudflare Tunnel connector (optional)
```

---

## Quick start

```bash
# 1. Clone and copy the template files
git clone <this-repo>
cd k8s-kickstart
cp ansible.cfg.example ansible.cfg
cp inventory.example inventory
cp group_vars/all/config.yml.example group_vars/all/config.yml
cp group_vars/all/secrets.yml.example group_vars/all/secrets.yml

# 2. Edit for your environment (see CONFIGURATION.md)
$EDITOR group_vars/all/config.yml
$EDITOR group_vars/all/secrets.yml
$EDITOR inventory

# 3. Encrypt secrets
ansible-vault encrypt group_vars/all/secrets.yml

# 4. Install deps
pip install ansible kubernetes
ansible-galaxy collection install kubernetes.core ansible.posix

# 5. Bootstrap the cluster (see QUICKSTART.md for the full walkthrough)
ansible-playbook site.yml --ask-vault-pass \
  --tags setup,k8s_install,control_plane,kubectl_config,worker_join,cilium_cli
```

Then deploy the platform services in whatever order suits you — start with `deploy-metallb.yml` and `deploy-cert-manager.yml`, then `deploy-gateway-api.yml`, then the apps.

Full step-by-step is in [QUICKSTART.md](./QUICKSTART.md).

---

## Design notes

- **`cluster_domain`** — every service's hostname is derived from this single var, so you can rebrand the whole stack by editing one line in `config.yml`.
- **Shared Gateway** — apps don't run their own ingress; they attach HTTPRoutes to a single Cilium-backed Gateway. One wildcard cert, one VIP.
- **Internal CA** — `deploy-cert-manager.yml` bootstraps a self-signed CA, and every app uses `ca-issuer` to request certs. Trust the CA once on your client and every `*.<cluster_domain>` cert is valid.
- **Rollout restart on config change** — the `helm_chart` role can rollout-restart Deployments/DaemonSets when a Helm upgrade reports `changed=true`, so Secret/ConfigMap updates consumed via `envFrom` actually take effect.

---

## External access (optional)

This template includes `deploy-cloudflared.yml` for publishing services to the internet via a Cloudflare Tunnel. The tunnel and its public hostname routes are configured in the Cloudflare dashboard — the playbook only deploys the connector. Leave `cloudflared_tunnel_token` empty in `secrets.yml` to skip it.

For admin access without exposing services publicly, Tailscale works well: install on a node, advertise your node subnet, and point split DNS at that node's Tailscale IP for `{{ cluster_domain }}`.

I WONT BE GOING OVER HOW TO DO THISS!! Please DYOR.
---

## Contributing / using as a template

This repo is explicitly meant to be forked. PRs that add new platform services (following the existing `playbooks/deploy-<app>.yml` + `helm_chart/templates/<app>.yml.j2` pattern) are welcome.
