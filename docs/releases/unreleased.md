# SIGHUP Distribution Release vTBD

Welcome to the latest release of SD maintained by SIGHUP by ReeVo team.

## New features 🌟

- [[#667](https://github.com/sighupio/distribution/pull/667)] Immutable: the new `spec.infrastructure.upgradeFiles.source` option lets you choose how the nodes get the Flatcar update and the sysext packages during an upgrade. With `registry`, the default, the nodes pull them from the registry. With `furyctl`, furyctl downloads them and copies them to the nodes, for example when your registry mirror cannot hold them.

## Breaking changes 💔

- [[#659](https://github.com/sighupio/distribution/pull/659)] On the OnPremises and Immutable kinds, `furyctl apply` now updates the node taints when you change the `taints` of the control plane or of a node group. Before, the taints were set only when a node joined the cluster. furyctl removes only the taints that the previous configuration had, so taints added by hand stay on the nodes. The first apply after the upgrade also adds the taints that you added to the configuration after the nodes joined. A `NoExecute` taint evicts at once the pods that do not tolerate it, so check the `taints` in your configuration before you upgrade. A taint that you removed from the configuration before this release stays on the nodes: remove it with `kubectl taint`.
- [[#666](https://github.com/sighupio/distribution/pull/666)] On the OnPremises and Immutable kinds, the schema now requires `spec.kubernetes.advanced.oidc.issuer_url` and `spec.kubernetes.advanced.oidc.client_id` when `spec.distribution.modules.utilities.headlamp.type` is `sso`. Before, furyctl accepted the `sso` type without OIDC on the API server. Headlamp forwards the OIDC token of the user to the API server, so every request failed. A configuration that sets the Headlamp type to `sso` without these fields now fails validation: set them before you upgrade. This fixes [#660](https://github.com/sighupio/distribution/issues/660).
- [[#674](https://github.com/sighupio/distribution/issues/674)] Immutable: the schema now validates the units in `spec.infrastructure.nodes[].systemd.units` and their `dropins`. A configuration with an unknown key, a wrong type, no `name` defined or an empty `systemd` was accepted before and now fails validation: correct it before you upgrade.
- [[#676](https://github.com/sighupio/distribution/issues/676)] All kinds: the schema now refuses `spec.distribution.modules.auth.provider.basicAuth` when `provider.type` is not `basicAuth`. A configuration with an unused `basicAuth` block was accepted before and now fails validation: remove the block, or set the type to `basicAuth`, before you upgrade.

## New features 🌟

- [[#640](https://github.com/sighupio/distribution/pull/640)] The distribution and the plugins have a new `scripts/diff.sh`, used by `furyctl diff` ([furyctl#818](https://github.com/sighupio/furyctl/pull/818)) to list the resources the kapp step of an apply would create, update or delete: the distribution modules and the kustomize plugins. It renders the manifests like `scripts/apply.sh` and runs kapp in diff mode, so it never writes to the cluster. When kapp fails, the script prints the error of kapp. A furyctl version without this feature does not call the script.

## Bug fixes 🐞

- [[#652](https://github.com/sighupio/distribution/issues/652)] When `spec.distribution.modules.ingress.certManager.clusterIssuer.type` is `http01` and HAProxy uses `tls.provider: certManager`, the ClusterIssuer could not issue certificates. The HTTP-01 solver set the class with `class`, which sets only the `kubernetes.io/ingress.class` annotation. HAProxy ignores this annotation, so the challenge got a 404. The NGINX and HAProxy solvers now set `ingressClassName`.
- [[#658](https://github.com/sighupio/distribution/pull/658)] On the Immutable kind, when the etcd members run on dedicated nodes (`spec.kubernetes.etcd`), Prometheus did not scrape the etcd metrics, so the etcd dashboards and alerts had no data. The ScrapeConfig for dedicated etcd was rendered only on the OnPremises kind. It now also targets the hostnames of the Immutable etcd members on port 2378.
- [[#670](https://github.com/sighupio/distribution/pull/670), [#671](https://github.com/sighupio/distribution/issues/671)] `furyctl apply` does not fail anymore when Gatekeeper has `installDefaultPolicies: false` and the default policies were never installed.
