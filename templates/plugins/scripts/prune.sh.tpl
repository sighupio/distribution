#!/usr/bin/env sh

set -e

kappbin="{{ .paths.kapp }}"
helmbin="{{ .paths.helm }}"
kubectlbin="{{ .paths.kubectl }}"
yqbin="{{ .paths.yq }}"

# Deletes exactly one plugin removed from spec.plugins; furyctl calls it once per removed item.
# kapp keeps the objects it ignores by default (the PVCs created by a StatefulSet), unless the plugin holds their Namespace. helm uninstall keeps the custom resource definitions that the chart does not template.
# A missing namespace would make helm act on its default namespace, so a wrong argument count is refused too.
case "$1:$#" in
  kustomize:2)
    storageClasses="$("$kappbin" inspect -a "kfd-plugin-$2" -n kube-system --filter-kind StorageClass --json 2> /dev/null | "$yqbin" -p json '.Tables[].Rows[].name')"
    ;;
  helm:3)
    storageClasses="$("$helmbin" get manifest "$2" -n "$3" 2> /dev/null | "$yqbin" ea 'select(.kind == "StorageClass") | .metadata.name')"
    ;;
  *)
    echo "usage: prune.sh kustomize <name> | prune.sh helm <name> <namespace>" >&2
    exit 1
    ;;
esac

# As delete.sh does for a whole cluster: a StorageClass provider goes only when no bound PVC uses its StorageClasses.
# shellcheck disable=SC2016 # $scs and $sc are yq variables.
if [ -n "$storageClasses" ]; then
  used="$("$kubectlbin" get persistentvolumeclaims -A -o json | SCS="$storageClasses" "$yqbin" -p json '
    (strenv(SCS) | split("\n")) as $scs | .items[] | select(.status.phase == "Bound")
    | select(.spec.storageClassName as $sc | $scs | any_c(. == $sc)) | .metadata.namespace + "/" + .metadata.name')"
  if [ -n "$used" ]; then
    echo "Cannot delete the $1 plugin $2: delete or move these PersistentVolumeClaims of its StorageClasses first:" >&2
    printf '%s\n' "$used" >&2
    exit 1
  fi
fi

if [ "$1" = kustomize ]; then
  exec "$kappbin" delete -a "kfd-plugin-$2" -n kube-system -y --wait-timeout 15m
fi

exec "$helmbin" uninstall "$2" -n "$3" --ignore-not-found --wait --timeout 15m
