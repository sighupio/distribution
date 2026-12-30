#!/usr/bin/env sh

set -e

kustomizebin="{{ .paths.kustomize }}"
kappbin="{{ .paths.kapp }}"
kubectlbin="{{ .paths.kubectl }}"
yqbin="{{ .paths.yq }}"

# The default update strategy of kapp stops on an update that the API server refuses. Do not set fallback-on-replace
# here by default: it deletes the resource first, also when the new manifest is not valid.
kappStrategyArgs=""
{{- if .options | digAny "replaceResources" false }}
kappStrategyArgs="--apply-default-update-strategy=fallback-on-replace"
{{- end }}

{{ if (index .spec "plugins") -}}
{{ if (index .spec.plugins "kustomize") -}}
{{ range .spec.plugins.kustomize }}

echo "Deploying plugin {{ .name }}..."

$kustomizebin build --load-restrictor LoadRestrictionsNone {{ .folder }} > out.yaml

$kappbin deploy -a kfd-plugin-{{ .name }} -n kube-system -f out.yaml --allow-all-ns -y --default-label-scoping-rules=false $kappStrategyArgs -c

{{- end }}
{{- end }}
{{- end }}
