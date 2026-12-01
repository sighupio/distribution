# Copyright (c) 2017-present SIGHUP s.r.l All rights reserved.
# Use of this source code is governed by a BSD-style
# license that can be found in the LICENSE file.


{{- if .spec | digAny "kubernetes" "etcd" nil }}
---
apiVersion: monitoring.coreos.com/v1alpha1
kind: ScrapeConfig
metadata:
  name: external-etcd
  namespace: monitoring
  labels:
    prometheus: k8s
spec:
  staticConfigs:
    - labels:
        job: etcd-metrics
      targets:
        {{- if eq .spec.distribution.common.provider.type "onpremises" }}
        {{- range $h := .spec.kubernetes.etcd.hosts }}
        - {{ $h.ip }}:2378
        {{- end }}
        {{- else if eq .spec.distribution.common.provider.type "immutable" }}
        {{- /* members[].ip is ignored by the installer and nodes can use DHCP: target the hostname, like the HAProxy scrape config. */}}
        {{- range $m := .spec.kubernetes.etcd.members }}
        - {{ $m.hostname }}:2378
        {{- end }}
        {{- end }}
{{- end }}
