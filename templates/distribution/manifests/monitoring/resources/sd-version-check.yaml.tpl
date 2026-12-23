# Copyright (c) 2017-present SIGHUP s.r.l All rights reserved.
# Use of this source code is governed by a BSD-style
# license that can be found in the LICENSE file.

{{- /* SD vX.Y.Z supports Kubernetes X.Y, and Z carries all the other SD changes (not semver). The check */}}
{{- /* probes the OCI artifacts of the next SD version for the same Kubernetes version and of the first */}}
{{- /* SD version for the next Kubernetes version: 200 means that it is released, 404 means that it is */}}
{{- /* not. Other codes (rate limit, no egress) mean unknown. Z has no gaps, so Z+1 is enough. */}}
{{- /* The third probe tells that the cluster is too far behind: SD maintains the latest 3 Kubernetes */}}
{{- /* versions. The alert does not say "unsupported", because the support can be extended. */}}
{{- if and .spec.distribution.common.versionCheckEnabled (eq .spec.distribution.modules.monitoring.type "prometheus" "mimir") }}
{{- $current := toString ((index . "kfd") | digAny "version" .spec.distributionVersion) }}
{{- $version := semver $current }}
{{- $sameKubernetes := printf "v%d.%d.%d" $version.Major $version.Minor (add1 $version.Patch) }}
{{- if $version.Prerelease }}
{{- $sameKubernetes = printf "v%d.%d.%d" $version.Major $version.Minor $version.Patch }}
{{- end }}
{{- $nextKubernetes := printf "v%d.%d.0" $version.Major (add1 $version.Minor) }}
{{- $tooFarBehind := printf "v%d.%d.0" $version.Major (add $version.Minor 3) }}
{{- /* The Harbor REST API, not the registry API: anonymous reads need no token exchange. The release */}}
{{- /* CI pushes sd/distribution after the GitHub release, so a 200 means a published release. */}}
{{- $releasesURL := "https://registry.sighup.io/api/v2.0/projects/sd/repositories/distribution/artifacts/" }}
{{- range $check := list
  (dict "name" "same-kubernetes" "release" $sameKubernetes "kubernetes" (printf "%d.%d" $version.Major $version.Minor))
  (dict "name" "next-kubernetes" "release" $nextKubernetes "kubernetes" (printf "%d.%d" $version.Major (add1 $version.Minor)))
  (dict "name" "too-far-behind" "release" $tooFarBehind "kubernetes" (printf "%d.%d" $version.Major (add $version.Minor 3)))
}}
---
apiVersion: monitoring.coreos.com/v1
kind: Probe
metadata:
  name: sd-version-check-{{ $check.name }}
  namespace: monitoring
spec:
  jobName: sd-version-check
  # One request a day for each probe.
  interval: 24h
  module: http_2xx
  prober:
    url: blackbox-exporter.monitoring.svc:19115
  targets:
    staticConfig:
      static:
        - {{ print $releasesURL $check.release }}
      labels:
        release: {{ $check.release }}
        kubernetes: "{{ $check.kubernetes }}"
{{- end }}
---
apiVersion: monitoring.coreos.com/v1
kind: PrometheusRule
metadata:
  name: sd-version-check
  namespace: monitoring
  labels:
    role: alert-rules
spec:
  groups:
    - name: sd-version-check
      rules:
        {{- /* With a 24h interval, a plain instant query is empty 5m after each probe. The 49h window */}}
        {{- /* survives one missed probe. The release matchers resolve the alert right after an upgrade. */}}
        - alert: SDNewVersionAvailable
          annotations:
            summary: A newer SD version is available.
            description: "SD {{ "{{ $labels.release }}" }} (Kubernetes {{ "{{ $labels.kubernetes }}" }}) is available. This cluster runs SD {{ $current }}."
          expr: |-
            last_over_time(probe_http_status_code{job="sd-version-check",release="{{ $sameKubernetes }}"}[49h]) == 200
            or
            last_over_time(probe_http_status_code{job="sd-version-check",release="{{ $nextKubernetes }}"}[49h]) == 200
          labels:
            severity: info
        - alert: SDVersionTooFarBehind
          annotations:
            summary: The SD version of this cluster is too far behind.
            description: "This cluster runs SD {{ $current }}, and SD {{ "{{ $labels.release }}" }} (Kubernetes {{ "{{ $labels.kubernetes }}" }}) is already available. Plan an upgrade."
          expr: last_over_time(probe_http_status_code{job="sd-version-check",release="{{ $tooFarBehind }}"}[49h]) == 200
          labels:
            severity: warning
{{- end }}
