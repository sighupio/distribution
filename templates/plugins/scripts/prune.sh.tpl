#!/usr/bin/env sh

set -e

. "$(dirname "$0")/common.sh"

# Deletes exactly one plugin removed from spec.plugins; furyctl calls it once per removed item.
# kapp keeps the objects it ignores by default (the PVCs created by a StatefulSet), unless the plugin holds their Namespace. helm uninstall keeps the custom resource definitions that the chart does not template.
# With --check it only checks that the plugin can be deleted, and deletes nothing.
check=false
if [ "${1:-}" = "--check" ]; then
  check=true
  shift
fi

# A missing namespace would make helm act on its default namespace, so a wrong argument count is refused too.
case "$1:$#" in
  kustomize:2)
    objects="$(appObjects "kfd-plugin-$2")"
    storageClasses="$(printf '%s\n' "$objects" | "$yqbin" '.[] | select(.kind == "StorageClass") | .metadata.name')"
    ;;
  helm:3)
    manifest="$(releaseManifest "$2" "$3")"
    storageClasses="$(printf '%s\n' "$manifest" | "$yqbin" ea 'select(.kind == "StorageClass") | .metadata.name')"
    ;;
  *)
    echo "usage: prune.sh [--check] kustomize <name> | prune.sh [--check] helm <name> <namespace>" >&2
    exit 1
    ;;
esac

# Unlike delete.sh, the cluster stays in use: the PVCs in the plugin's own namespaces block too, so no namespace is passed.
if [ -n "$storageClasses" ]; then
  # shellcheck disable=SC2034 # storageInUse reads it.
  providers="$(printf '%s\t%s\t' "$2" "$(echo "$storageClasses" | paste -s -d, -)")"
  inUse="$(storageInUse)"
  if [ -n "$inUse" ]; then
    # The message goes last: furyctl shows only the last lines of the output.
    printf '%s\nCannot delete the %s plugin %s: delete or move these PersistentVolumeClaims first.\n' "$inUse" "$1" "$2" >&2
    exit 1
  fi
fi

if [ "$check" = true ]; then
  exit 0
fi

if [ "$1" = kustomize ]; then
  exec "$kappbin" delete -a "kfd-plugin-$2" -n kube-system -y --wait-timeout 15m
fi

exec "$helmbin" uninstall "$2" -n "$3" --ignore-not-found --wait --timeout 15m
