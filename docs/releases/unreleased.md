# SIGHUP Distribution Release vTBD

Welcome to the latest release of SD maintained by SIGHUP by ReeVo team.

## Breaking changes 💔

- [[#659](https://github.com/sighupio/distribution/pull/659)] On the OnPremises and Immutable kinds, `furyctl apply` now updates the node taints when you change the `taints` of the control plane or of a node group. Before, the taints were set only when a node joined the cluster. furyctl removes only the taints that the previous configuration had, so taints added by hand stay on the nodes. The first apply after the upgrade also adds the taints that you added to the configuration after the nodes joined. A `NoExecute` taint evicts at once the pods that do not tolerate it, so check the `taints` in your configuration before you upgrade. A taint that you removed from the configuration before this release stays on the nodes: remove it with `kubectl taint`.
- [[#668](https://github.com/sighupio/distribution/pull/668)] On the EKSCluster kind, furyctl replaces furyagent for the VPN management. Create the VPN profiles with `furyctl create vpn-client <name>` instead of `furyagent configure openvpn-client`, with AWS credentials that can read the VPN bucket and the infrastructure state, see the [installer-eks upgrade guide](https://github.com/sighupio/installer-eks/blob/v4.0.0/docs/upgrades/v3.x-to-v4.0.0.md#permissions-for-the-vpn-client-commands). The upgrade replaces the VPN instances, existing profiles keep working and connected clients reconnect on their own. Clients need OpenVPN 2.4 or later.

## New features 🌟

- [[#668](https://github.com/sighupio/distribution/pull/668)] On the EKSCluster kind, the new `furyctl create vpn-client`, `furyctl delete vpn-client`, `furyctl get vpn-clients` and `furyctl renew vpn-server-certificate` commands manage the VPN clients and the VPN server certificate.
- [[#666](https://github.com/sighupio/distribution/pull/666)] On the OnPremises and Immutable kinds, the schema now requires `spec.kubernetes.advanced.oidc.issuer_url` and `spec.kubernetes.advanced.oidc.client_id` when `spec.distribution.modules.utilities.headlamp.type` is `sso`. Before, furyctl accepted the `sso` type without OIDC on the API server. Headlamp forwards the OIDC token of the user to the API server, so every request failed. A configuration that sets the Headlamp type to `sso` without these fields now fails validation: set them before you upgrade. This fixes [#660](https://github.com/sighupio/distribution/issues/660).

## Bug fixes 🐞

- [[#652](https://github.com/sighupio/distribution/issues/652)] When `spec.distribution.modules.ingress.certManager.clusterIssuer.type` is `http01` and HAProxy uses `tls.provider: certManager`, the ClusterIssuer could not issue certificates. The HTTP-01 solver set the class with `class`, which sets only the `kubernetes.io/ingress.class` annotation. HAProxy ignores this annotation, so the challenge got a 404. The NGINX and HAProxy solvers now set `ingressClassName`.
- [[#658](https://github.com/sighupio/distribution/pull/658)] On the Immutable kind, when the etcd members run on dedicated nodes (`spec.kubernetes.etcd`), Prometheus did not scrape the etcd metrics, so the etcd dashboards and alerts had no data. The ScrapeConfig for dedicated etcd was rendered only on the OnPremises kind. It now also targets the hostnames of the Immutable etcd members on port 2378.
