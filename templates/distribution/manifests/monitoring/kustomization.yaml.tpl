# Copyright (c) 2017-present SIGHUP s.r.l All rights reserved.
# Use of this source code is governed by a BSD-style
# license that can be found in the LICENSE file.

{{- $providerType := .spec.distribution.common.provider.type }}
{{- $vendorPrefix := print "../" .spec.distribution.common.relativeVendorPath }}
{{- $monitoringType := .spec.distribution.modules.monitoring.type }}
{{- $installEnhancedHPAMetrics := .spec.distribution.modules.monitoring.prometheusAdapter.installEnhancedHPAMetrics }}
{{- $haproxyType := .spec.distribution.modules.ingress.haproxy.type }}
{{- $isBYOIC := .spec.distribution.modules.ingress.byoic.enabled }}
{{- $hasAnyIngress := or (ne .spec.distribution.modules.ingress.nginx.type "none") (ne $haproxyType "none") $isBYOIC }}
{{- /* Only Prometheus and Mimir evaluate the rules of the check. */}}
{{- $versionCheck := and .spec.distribution.common.versionCheckEnabled (eq $monitoringType "prometheus" "mimir") }}
{{- $defaultKubeProxyType := "ipvs" }}
{{- if eq $providerType "immutable" }}
  {{- $defaultKubeProxyType = "nftables" }}
{{- end }}
---
apiVersion: kustomize.config.k8s.io/v1beta1
kind: Kustomization

resources:
{{- /* common components for all the monitoring types */}}
  - kapp-configs/prometheus-operator-crd.yaml
  - {{ print $vendorPrefix "/modules/monitoring/katalog/prometheus-operator" }}
{{- /* The `digAny` condition needs to be specified exactly as written below to properly check if the field has been populated */}}
{{- if ne (.spec | digAny "kubernetes" "advanced" "kubeProxy" "type" $defaultKubeProxyType) "none" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/kube-proxy-metrics" }}
{{- end }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/kube-state-metrics" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/node-exporter" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/x509-exporter" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/blackbox-exporter" }}
{{- if eq $providerType "onpremises" "kfddistribution" "immutable" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/kubeadm-sm" }}
  {{- if or (.spec | digAny "kubernetes" "loadBalancers" "enabled" false) (gt (.spec | digAny "infrastructure" "loadBalancers" "members" list | len) 0) }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/haproxy" }}
  - resources/haproxy-scrapeConfig.yaml
  {{- end }}
  {{- if .spec | digAny "kubernetes" "etcd" nil }}
  - resources/etcd-scrapeConfig.yaml
  {{- end }}
{{- end }}
{{- if eq $providerType "eks" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/eks-sm" }}
{{- end }}
{{- if or (eq $monitoringType "prometheus") (eq $monitoringType "mimir") }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/alertmanager-operated" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/prometheus-adapter" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/grafana" }}
    {{- if .checks.storageClassAvailable }}
        {{- if eq $monitoringType "prometheus" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/prometheus-operated" }}
        {{- else if eq $monitoringType "mimir" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/mimir" }}
            {{- if eq .spec.distribution.modules.monitoring.mimir.backend "minio" }}
  - {{ print $vendorPrefix "/modules/monitoring/katalog/minio-ha" }}
            {{- end }}
        {{- end }}
    {{- end }}
    {{- if $hasAnyIngress }}{{/* we don't need ingresses for Prometheus in Agent mode */}}
  - resources/ingress-infra.yml
    {{- end }}
{{- end }}
{{- if eq $monitoringType "prometheusAgent" }}
  - ./resources/prometheus-agent/
{{- end }}
{{- if $versionCheck }}
  - resources/sd-version-check.yaml
{{- end }}
{{- if or .spec.distribution.modules.monitoring.alertmanager.deadManSwitchWebhookUrl .spec.distribution.modules.monitoring.alertmanager.slackWebhookUrl }}
  - secrets/alertmanager.yml
{{- end }}

{{ if eq .spec.distribution.common.networkPoliciesEnabled true }}
  - policies
{{- end }}

patches:
  - path: patches/infra-nodes.yml
{{- if $versionCheck }}
  {{- /* A 404 of the SD version check means "not released", not a failure. */}}
  - target:
      kind: PrometheusRule
      name: blackbox-exporter-rules
      namespace: monitoring
    patch: |-
      - op: test
        path: /spec/groups/0/rules/0/expr
        value: probe_success == 0
      - op: replace
        path: /spec/groups/0/rules/0/expr
        value: probe_success{job!="sd-version-check"} == 0
{{- end }}
{{- if .spec | digAny "kubernetes" "etcd" nil }}
  - patch: |-
      $patch: delete
      apiVersion: v1
      kind: Service
      metadata:
        name: etcd-metrics
        namespace: kube-system
  - patch: |-
      $patch: delete
      apiVersion: monitoring.coreos.com/v1
      kind: ServiceMonitor
      metadata:
        name: etcd-metrics
        namespace: kube-system
{{- end }}
{{- if eq $providerType "eks" }}{{/* in EKS there are no files to monitor on nodes */}}
  - patch: |-
      $patch: delete
      apiVersion: apps/v1
      kind: DaemonSet
      metadata:
        namespace: monitoring
        name: x509-certificate-exporter-data-plane
{{- end }}
{{- if or (eq $monitoringType "prometheus") (eq $monitoringType "mimir") }}
  - path: patches/alertmanager-operated.yml
  {{- if .checks.storageClassAvailable }}
  {{- /* notice that prometheus-operated is (also) installed as a dependency of mimir in its kustomize base */}}
  - path: patches/prometheus-operated.yml
    {{- if and (eq $monitoringType "mimir") (eq .spec.distribution.modules.monitoring.mimir.backend "minio") }}
  - path: patches/minio.yml
    {{- end }}
  {{- end }}
{{- end }}
{{- if .spec.distribution.modules.monitoring.alertmanager.installDefaultRules }}
{{- if eq $monitoringType "prometheus" "mimir" }}
{{- if eq .spec.distribution.modules.monitoring.alertmanager.deadManSwitchWebhookUrl "" }}
  - patch: |-
      $patch: delete
      apiVersion: monitoring.coreos.com/v1alpha1
      kind: AlertmanagerConfig
      metadata:
        namespace: monitoring
        name: deadmanswitch
{{- end }}
{{- if eq .spec.distribution.modules.monitoring.alertmanager.slackWebhookUrl "" }}
  - patch: |-
      $patch: delete
      apiVersion: monitoring.coreos.com/v1alpha1
      kind: AlertmanagerConfig
      metadata:
        namespace: monitoring
        name: infra
  - patch: |-
      $patch: delete
      apiVersion: monitoring.coreos.com/v1alpha1
      kind: AlertmanagerConfig
      metadata:
        namespace: monitoring
        name: k8s
{{- end }}
{{- else }}
{{- if .spec.distribution.modules.monitoring.alertmanager.deadManSwitchWebhookUrl }}
  - patch: |-
      $patch: delete
      apiVersion: v1
      kind: Secret
      metadata:
        namespace: monitoring
        name: healthchecks-webhook
{{- end }}
{{- if .spec.distribution.modules.monitoring.alertmanager.slackWebhookUrl }}
  - patch: |-
      $patch: delete
      apiVersion: v1
      kind: Secret
      metadata:
        namespace: monitoring
        name: infra-slack-webhook
  - patch: |-
      $patch: delete
      apiVersion: v1
      kind: Secret
      metadata:
        namespace: monitoring
        name: k8s-slack-webhook
{{- end }}
{{- end }}
{{- end }}
{{- if or (eq $monitoringType "prometheus") (eq $monitoringType "mimir") }}
  {{- if not $installEnhancedHPAMetrics }}
  - patch: |-
      $patch: delete
      apiVersion: apiregistration.k8s.io/v1
      kind: APIService
      metadata:
        name: v1beta1.custom.metrics.k8s.io
  - patch: |-
      $patch: delete
      apiVersion: apiregistration.k8s.io/v1
      kind: APIService
      metadata:
        name: v1beta1.external.metrics.k8s.io
  {{- end }}
{{- end }}

configMapGenerator:
{{- if .checks.storageClassAvailable }}
  {{- if eq $monitoringType "mimir" }}
  - name: mimir-distributed-config
    namespace: monitoring
    behavior: replace
    files:
      - patches/mimir.yaml
  {{- end }}
{{- end }}
{{- if or (eq $monitoringType "prometheus") (eq $monitoringType "mimir") }}
  {{- if not $installEnhancedHPAMetrics }}
  - name: adapter-config
    namespace: monitoring
    behavior: replace
    files:
      - config.yaml=patches/adapter-config.yml
  {{- end }}
{{- end }}

secretGenerator:
{{- if .checks.storageClassAvailable }}
  {{- if and (eq .spec.distribution.modules.monitoring.type "mimir") (eq .spec.distribution.modules.monitoring.mimir.backend "minio") }}
  - name: minio-monitoring
    namespace: monitoring
    behavior: replace
    envs:
      - patches/minio.root.env
  {{- end }}
{{- end }}
{{- if or (eq $monitoringType "prometheus") (eq $monitoringType "mimir") }}
  {{- if eq .spec.distribution.modules.auth.provider.type "sso" }}
  - name: grafana-config
    behavior: merge
    namespace: monitoring
    files:
      - grafana.ini=patches/grafana.ini
  {{- end }}
{{- end }}
