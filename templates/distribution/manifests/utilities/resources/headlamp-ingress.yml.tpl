# Copyright (c) 2017-present SIGHUP s.r.l All rights reserved.
# Use of this source code is governed by a BSD-style
# license that can be found in the LICENSE file.

{{- $headlampType := .spec | digAny "distribution" "modules" "utilities" "headlamp" "type" "none" }}
{{- $enabled := and (eq .spec.distribution.common.provider.type "onpremises" "immutable") (has $headlampType (list "token-auth" "sso")) }}
{{- if $enabled }}

{{ $infrastructureIngressController := index .spec.distribution.modules.ingress "infrastructureIngressController" }}
{{ $isHaproxy := false }}
{{ if $infrastructureIngressController }}
  {{ $isHaproxy = hasPrefix "haproxy" $infrastructureIngressController }}
{{ else if ne .spec.distribution.modules.ingress.nginx.type "none" }}
  {{ $isHaproxy = false }}
{{ else if ne .spec.distribution.modules.ingress.haproxy.type "none" }}
  {{ $isHaproxy = true }}
{{ end }}
{{ $tlsProvider := .spec.distribution.modules.ingress.nginx.tls.provider }}
{{ if $isHaproxy }}
  {{ $tlsProvider = .spec.distribution.modules.ingress.haproxy.tls.provider }}
{{ end }}
{{ $host := print "dashboard." .spec.distribution.modules.ingress.baseDomain }}
{{ $isSSO := eq $headlampType "sso" }}

---
apiVersion: networking.k8s.io/v1
kind: Ingress
metadata:
  {{- template "http01SolverLabel" (dict "labelsKey" true "spec" .spec) }}
  name: headlamp
{{- if $isSSO }}
  namespace: pomerium
{{- else }}
  namespace: headlamp
{{- end }}
  annotations:
    forecastle.stakater.com/expose: "true"
    forecastle.stakater.com/appName: "Headlamp"
    forecastle.stakater.com/icon: "https://headlamp.dev/img/logo.svg"
{{- if and $isSSO (not .spec.distribution.modules.ingress.overrides.ingresses.forecastle.disableAuth) }}
    forecastle.stakater.com/group: "headlamp"
{{- end }}
{{- if or (eq $tlsProvider "certManager") .spec.distribution.modules.ingress.byoic.enabled }}
    {{ template "certManagerClusterIssuer" . }}
    {{ template "byoicAnnotations" . }}
{{- end }}
spec:
  ingressClassName: {{ template "globalIngressClass" (dict "spec" .spec "type" "internal") }}
  rules:
    - host: {{ $host }}
      http:
        paths:
          - path: /
            pathType: Prefix
            backend:
              service:
{{- if $isSSO }}
                # SSO mode: Pomerium (not Headlamp directly) terminates the request, authenticates
                # the user against the IdP and injects the bearer token before proxying to Headlamp.
                name: pomerium
{{- else }}
                name: headlamp
{{- end }}
                port:
                  number: 80
{{- if ne $tlsProvider "none" }}
  tls:
    - hosts:
        - {{ $host }}
{{- if eq $tlsProvider "certManager" }}
      secretName: headlamp-tls
{{- end }}
{{- end }}
{{- end }}
