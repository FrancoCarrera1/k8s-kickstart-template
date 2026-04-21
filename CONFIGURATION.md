# Configuration reference

Every tunable in `group_vars/all/config.yml` and `group_vars/all/secrets.yml`. Start from the `.example` files and only override what you actually need.

---

## Cluster-wide basics (`config.yml`)

| Variable | Default | What it does |
|---|---|---|
| `cluster_domain` | `example.com` | Internal domain. Every `*_hostname` below is derived from this. CoreDNS serves this zone; dnsmasq on the control plane fronts it. |
| `cluster_cert_issuer` | `ca-issuer` | cert-manager ClusterIssuer. Every app chains to the same internal CA. |
| `cluster_ingress_class` | `nginx` | Only relevant if you use ingress-nginx; Gateway API workloads don't reference this. |
| `internal_ca_cert_name` | `internal-ca` | Name of the `Certificate` that bootstraps the internal CA. |
| `internal_ca_secret` | `internal-ca-tls` | Secret holding the signed CA — exported to nodes by `deploy-harbor-node-trust.yml`. |
| `internal_ca_common_name` | `{{ cluster_domain }} internal CA` | CN on the internal CA cert. |

## MetalLB

| Variable | Default | What it does |
|---|---|---|
| `metallb_namespace` | `metallb-system` | |
| `metallb_chart_version` | `0.14.9` | |
| `metallb_ip_pool_name` | `primary-pool` | IPAddressPool name. |
| `metallb_ip_pool_range` | `192.168.1.240-192.168.1.250` | **MUST** be a contiguous unused range on your node LAN. |
| `ingress_loadbalancer_ip` | `192.168.1.240` | Pinned VIP for ingress-nginx (skip if you're Gateway-only). |

## Gateway API

| Variable | Default | What it does |
|---|---|---|
| `gateway_api_crd_version` | `v1.2.0` | CRD bundle version. |
| `gateway_namespace` | `gateway-system` | |
| `gateway_name` | `cluster-gateway` | Shared Gateway name — HTTPRoutes in app namespaces reference this. |
| `gateway_loadbalancer_ip` | `192.168.1.241` | Shared Gateway VIP. Must be inside `metallb_ip_pool_range`. |
| `wildcard_cert_name` / `wildcard_cert_secret` | `wildcard-cluster` / `wildcard-cluster-tls` | Wildcard cert for the Gateway's HTTPS listener. |

## Internal DNS

| Variable | Default | What it does |
|---|---|---|
| `internal_dns_records` | list of `{hostname, ip}` | Populates the `{{ cluster_domain }}` zone in CoreDNS. Re-run `configure-coredns.yml` after editing. |

## AWX

| Variable | Default |
|---|---|
| `awx_instance_name` | `awx` |
| `awx_namespace` | `awx` |
| `awx_hostname` | `awx.{{ cluster_domain }}` |
| `awx_admin_user` | `admin` |
| `awx_replicas` | `1` |
| `awx_resource_requests_cpu` / `awx_resource_requests_memory` | `500m` / `1Gi` |
| `awx_resource_limits_cpu` / `awx_resource_limits_memory` | `2` / `4Gi` |

## Kyverno + Policy Reporter UI

| Variable | Default |
|---|---|
| `kyverno_namespace` | `kyverno` |
| `kyverno_chart_version` | `3.3.4` |
| `kyverno_admission_replicas` / `kyverno_background_replicas` / `kyverno_cleanup_replicas` / `kyverno_reports_replicas` | `1` |
| `kyverno_ui_enabled` | `true` |
| `policy_reporter_chart_version` | `2.24.2` |
| `policy_reporter_hostname` | `kyverno.{{ cluster_domain }}` |

## Vaultwarden

| Variable | Default |
|---|---|
| `vaultwarden_namespace` | `vaultwarden` |
| `vaultwarden_chart_version` | `0.31.6` |
| `vaultwarden_hostname` | `vault.{{ cluster_domain }}` |
| `vaultwarden_storage_class` | `local-path` |
| `vaultwarden_data_size` | `5Gi` |
| `vaultwarden_domain` | `https://{{ vaultwarden_hostname }}` — **must** match the URL clients type in the browser. |

## Cloudflared (optional)

| Variable | Default |
|---|---|
| `cloudflared_namespace` | `cloudflared` |
| `cloudflared_replicas` | `1` |
| `cloudflared_image` | `cloudflare/cloudflared:2025.1.1` |

Leave `cloudflared_tunnel_token` empty in `secrets.yml` to skip the deploy.

## kube-prometheus-stack

| Variable | Default |
|---|---|
| `prometheus_stack_namespace` | `monitoring` |
| `prometheus_stack_chart_version` | `67.4.0` |
| `prometheus_storage_class` | `local-path` |
| `prometheus_retention` | `15d` |
| `prometheus_storage_size` | `50Gi` |
| `alertmanager_storage_size` | `5Gi` |
| `grafana_storage_size` | `5Gi` |
| `grafana_hostname` | `grafana.{{ cluster_domain }}` |
| `grafana_admin_user` | `admin` |

## Falco

| Variable | Default |
|---|---|
| `falco_namespace` | `falco` |
| `falco_chart_version` | `8.0.2` |
| `falco_driver` | `modern_ebpf` — use `ebpf` or `kmod` on kernels `< 5.8` |
| `falco_ui_enabled` | `true` |
| `falco_hostname` | `falco.{{ cluster_domain }}` |
| `falco_ui_user` | `admin` |

## Harbor

| Variable | Default |
|---|---|
| `harbor_namespace` | `harbor` |
| `harbor_chart_version` | `1.14.0` |
| `harbor_hostname` | `harbor.{{ cluster_domain }}` |
| `harbor_tls_secret` | `harbor-tls` |
| `harbor_storage_class` | `local-path` |
| `harbor_registry_size` / `harbor_jobservice_size` / `harbor_database_size` / `harbor_redis_size` / `harbor_trivy_size` | `20Gi` / `5Gi` / `5Gi` / `2Gi` / `5Gi` |

---

## Secrets (`secrets.yml` — ansible-vault encrypted)

| Variable | Used by |
|---|---|
| `ansible_ssh_pass` / `ansible_become_password` | Only if your inventory doesn't use key-based auth + NOPASSWD sudo. |
| `awx_admin_password` | `deploy-awx.yml` |
| `grafana_admin_password` | `deploy-prometheus-stack.yml` |
| `harbor_admin_password` | `deploy-harbor.yml` |
| `vaultwarden_admin_token` | `deploy-vaultwarden.yml`. Generate with `docker run --rm vaultwarden/server /vaultwarden hash`. |
| `falco_ui_password` | `deploy-falco.yml` — falcosidekick-ui login. |
| `cloudflared_tunnel_token` | `deploy-cloudflared.yml`. Leave empty to skip. |

---

## The `helm_chart` role

Every `playbooks/deploy-<app>.yml` calls the reusable `helm_chart` role. Key role variables you can pass:

| Variable | Purpose |
|---|---|
| `helm_repo_name` / `helm_repo_url` | Chart repo to add. |
| `helm_chart_name` / `helm_chart_ref` / `helm_chart_version` | Chart to install. `helm_chart_version` is optional; omit for latest. |
| `helm_release_name` | Defaults to `helm_chart_name`. |
| `helm_namespace` / `helm_create_namespace` | Target namespace. |
| `helm_values` | Inline dict of values. |
| `helm_values_files` | Static values files (passed as-is). |
| `helm_values_templates` | Jinja-templated values files; rendered to `{{ helm_render_dir }}` before being passed to `helm`. |
| `helm_rollout_restart` | List of `{kind, name, namespace?}` to `kubectl rollout restart` after a `changed=true` helm upgrade. Use this when a chart consumes its Secret/ConfigMap via `envFrom` (Kubernetes doesn't re-read those in running pods). |
| `helm_wait` / `helm_wait_timeout` | Pass `wait` / `wait_timeout` through to `kubernetes.core.helm`. Defaults: `true` / `10m`. |
| `helm_kubeconfig` / `helm_kube_context` | Override kubeconfig path / context. Defaults to `$KUBECONFIG`. |
