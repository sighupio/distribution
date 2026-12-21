# SIGHUP Distribution Release vTBD

Welcome to the latest release of SD maintained by SIGHUP by ReeVo team.

## Breaking changes 💔

- [[#659](https://github.com/sighupio/distribution/pull/659)] On the OnPremises and Immutable kinds, `furyctl apply` now updates the node taints when you change the `taints` of the control plane or of a node group. Before, the taints were set only when a node joined the cluster. furyctl removes only the taints that the previous configuration had, so taints added by hand stay on the nodes. The first apply after the upgrade also adds the taints that you added to the configuration after the nodes joined. A `NoExecute` taint evicts at once the pods that do not tolerate it, so check the `taints` in your configuration before you upgrade. A taint that you removed from the configuration before this release stays on the nodes: remove it with `kubectl taint`.

## Bug fixes 🐞

- [[#652](https://github.com/sighupio/distribution/issues/652)] When `spec.distribution.modules.ingress.certManager.clusterIssuer.type` is `http01` and HAProxy uses `tls.provider: certManager`, the ClusterIssuer could not issue certificates. The HTTP-01 solver set the class with `class`, which sets only the `kubernetes.io/ingress.class` annotation. HAProxy ignores this annotation, so the challenge got a 404. The NGINX and HAProxy solvers now set `ingressClassName`.
- [[#658](https://github.com/sighupio/distribution/pull/658)] On the Immutable kind, when the etcd members run on dedicated nodes (`spec.kubernetes.etcd`), Prometheus did not scrape the etcd metrics, so the etcd dashboards and alerts had no data. The ScrapeConfig for dedicated etcd was rendered only on the OnPremises kind. It now also targets the hostnames of the Immutable etcd members on port 2378.
- [[#670](https://github.com/sighupio/distribution/pull/670)] furyctl failed in the pre-apply or apply phase when it deleted the Gatekeeper default constraints and their kinds did not exist. This occurred when you changed the policy type from `none` to `gatekeeper` with `installDefaultPolicies: false`, and from `gatekeeper` with `installDefaultPolicies: false` to `none`. It could also occur on any apply with `installDefaultPolicies: false`. furyctl now skips the constraints that it cannot delete.
