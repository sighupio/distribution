#!/usr/bin/env sh

set -e

kappbin="{{ .paths.kapp }}"
helmbin="{{ .paths.helm }}"

# Deletes exactly one plugin removed from spec.plugins; furyctl calls it once per removed item.
# kapp keeps the objects it ignores by default (the PVCs created by a StatefulSet), unless the plugin holds their Namespace. helm uninstall keeps the CRDs of the chart's crds folder.
case "$1:$#" in
  kustomize:2)
    exec "$kappbin" delete -a "kfd-plugin-$2" -n kube-system -y --wait-timeout 15m
    ;;
  helm:3)
    exec "$helmbin" uninstall "$2" -n "$3" --ignore-not-found --wait --timeout 15m
    ;;
esac

# A missing namespace would make helm act on its default namespace, so a wrong argument count is refused too.
echo "usage: prune.sh kustomize <name> | prune.sh helm <name> <namespace>" >&2
exit 1
