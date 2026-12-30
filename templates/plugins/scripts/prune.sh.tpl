#!/usr/bin/env sh

set -e

. "$(dirname "$0")/common.sh"

# Deletes exactly one plugin removed from spec.plugins; furyctl calls it once per removed item.
# A kustomize plugin leaves its PVs in the cluster, and its PVCs, written in the plugin or created by a StatefulSet, unless the plugin holds their Namespace. helm uninstall deletes the PVCs that the chart templates, and keeps the custom resource definitions that the chart does not template.
# With --check it only checks that the plugin can be deleted, prints what else goes with it, and deletes nothing.
check=false
if [ "${1:-}" = "--check" ]; then
  check=true
  shift
fi

# A missing namespace would make helm act on its default namespace, so a wrong argument count is refused too.
case "$1:$#" in
  kustomize:2)
    objects="$(appObjects "kfd-plugin-$2")"
    others="$(printf '%s\n' "$objects" | "$yqbin" -o json -I0 '.[] | select(.kind // "" | test("^(StorageClass|PersistentVolume.*|Volume.*)$") | not)')"
    storageClasses="$(printf '%s\n' "$objects" | "$yqbin" '.[] | select(.kind == "StorageClass") | .metadata.name')"
    ;;
  helm:3)
    manifest="$(releaseManifest "$2" "$3")"
    others="$(printf '%s\n' "$manifest" | "$yqbin" 'select(.kind // "" | test("^(StorageClass|PersistentVolume.*|Volume.*)$") | not)')"
    storageClasses="$(printf '%s\n' "$manifest" | "$yqbin" ea 'select(.kind == "StorageClass") | .metadata.name')"
    ;;
  *)
    echo "usage: prune.sh [--check] kustomize <name> | prune.sh [--check] helm <name> <namespace>" >&2
    exit 1
    ;;
esac

# A plugin can also provision for a StorageClass that is not its object: Longhorn creates its own at run time. Another object of the plugin then names the provisioner. The kinds left out of $others name it too, but only use it.
served="$("$kubectlbin" get storageclasses -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.provisioner}{"\n"}{end}')"
while IFS="$(printf '\t')" read -r class provisioner; do
  case "$provisioner" in
    "" | kubernetes.io/no-provisioner) continue ;;
  esac
  case "$others" in
    *"$provisioner"*) storageClasses="$(printf '%s\n%s\n' "$storageClasses" "$class" | sed '/^$/d')" ;;
  esac
done <<EOF
$served
EOF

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
  # No bound PVC uses these StorageClasses, but the next PVC can stay Pending without the provisioner.
  if [ -n "$storageClasses" ]; then
    printf '%s\n' "$storageClasses" | sort -u | sed 's/.*/StorageClass &, which may stop creating volumes/'
  fi
  # A Namespace takes all its PVCs with it. helm also deletes the PVCs of the chart, except the ones it is told to keep.
  written=""
  if [ "$1" = kustomize ]; then
    # kapp leaves these objects in the cluster.
    objects="$(printf '%s\n' "$objects" | "$yqbin" -o json -I0 '[.[] | select(.metadata.annotations["kapp.k14s.io/delete-strategy"] != "orphan")]')"
    namespaces="$(printf '%s\n' "$objects" | "$yqbin" '.[] | select(.kind == "Namespace") | .metadata.name')"
    crds="$(printf '%s\n' "$objects" | "$yqbin" '.[] | select(.kind == "CustomResourceDefinition") | .metadata.name')"
    # kapp takes over an object that no app owns, and deletes it with the plugin: such an object is older than the app record.
    if [ "$objects" != "[]" ]; then
      since="$("$kubectlbin" get configmap "kfd-plugin-$2" -n kube-system -o jsonpath='{.metadata.creationTimestamp}')"
      created="$(printf '%s\n' "$objects" | "$yqbin" '.[] | select(.kind // "" | test("^PersistentVolume") | not)
        | .metadata.creationTimestamp + " " + .kind + " " + ((.metadata.namespace // "") + "/" | sub("^/$", "")) + .metadata.name')"
      printf '%s\n' "$created" | awk -v since="$since" '$1 < since && NF { print $2 " " $3 ", older than the plugin" }'
    fi
  else
    namespaces="$(printf '%s\n' "$manifest" | "$yqbin" -N 'select(.kind == "Namespace" and .metadata.annotations["helm.sh/resource-policy"] != "keep") | .metadata.name')"
    crds="$(printf '%s\n' "$manifest" | "$yqbin" -N 'select(.kind == "CustomResourceDefinition" and .metadata.annotations["helm.sh/resource-policy"] != "keep") | .metadata.name')"
    written="$(printf '%s\n' "$manifest" | NS="$3" "$yqbin" -N 'select(.kind == "PersistentVolumeClaim" and .metadata.annotations["helm.sh/resource-policy"] != "keep")
      | (.metadata.namespace // strenv(NS)) + "/" + .metadata.name')"
  fi
  # A CustomResourceDefinition takes all its objects with it, also the ones that the plugin did not create.
  for crd in $crds; do
    crdObjects="$("$kubectlbin" get "$crd" -A -o name)"
    if [ -n "$crdObjects" ]; then
      echo "CustomResourceDefinition $crd, with all its objects: $(printf '%s\n' "$crdObjects" | wc -l | tr -d ' ')"
    fi
  done
  if [ -n "$namespaces$written" ]; then
    pvcs="$("$kubectlbin" get persistentvolumeclaims -A -o json)"
    # A Namespace can also hold objects of other plugins or of the user.
    if [ -n "$namespaces" ]; then
      printf '%s\n' "$namespaces" | sed 's/.*/Namespace &, with everything in it/'
    fi
    # shellcheck disable=SC2016 # $nss, $written, $ns and $pvc are yq variables.
    printf '%s\n' "$pvcs" | NSS="$namespaces" WRITTEN="$written" "$yqbin" -p json -o yaml '
      (strenv(NSS) | split("\n")) as $nss | (strenv(WRITTEN) | split("\n")) as $written
      | .items[] | select((.metadata.namespace as $ns | $nss | any_c(. == $ns))
        or ((.metadata.namespace + "/" + .metadata.name) as $pvc | $written | any_c(. == $pvc)))
      | "PersistentVolumeClaim " + .metadata.namespace + "/" + .metadata.name'
  fi
  exit 0
fi

if [ "$1" = kustomize ]; then
  # kapp does not delete the PVCs of a StatefulSet, but waits for them until the timeout: the filter leaves all the PVCs out. It leaves the PVs out too, because a PV is not deleted while its PVC exists. kapp then keeps the app record, and uses it again if the plugin comes back.
  # A plugin with another name can take these PVs and PVCs only after their label kapp.k14s.io/app is removed.
  exec "$kappbin" delete -a "kfd-plugin-$2" -n kube-system -y --wait-timeout 15m --filter '{"not":{"resource":{"kinds":["PersistentVolumeClaim","PersistentVolume"]}}}'
fi

exec "$helmbin" uninstall "$2" -n "$3" --ignore-not-found --wait --timeout 15m
