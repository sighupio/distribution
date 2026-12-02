# SIGHUP Distribution Release vTBD

Welcome to the latest release of SD maintained by SIGHUP by ReeVo team.

## Bug fixes 🐞

- [[#652](https://github.com/sighupio/distribution/issues/652)] When `spec.distribution.modules.ingress.certManager.clusterIssuer.type` is `http01` and HAProxy uses `tls.provider: certManager`, the ClusterIssuer could not issue certificates. The HTTP-01 solver set the class with `class`, which sets only the `kubernetes.io/ingress.class` annotation. HAProxy ignores this annotation, so the challenge got a 404. The NGINX and HAProxy solvers now set `ingressClassName`.
