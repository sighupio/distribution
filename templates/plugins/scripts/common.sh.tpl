# shellcheck shell=sh
# Sourced by delete.sh and prune.sh: the reads that both need before they delete a plugin.

kappbin="{{ .paths.kapp }}"
kubectlbin="{{ .paths.kubectl }}"
helmbin="{{ .paths.helm }}"
yqbin="{{ .paths.yq }}"

# The objects of a kapp app as one JSON array: kapp inspect --raw prints a header, then "---" before each object, then "Succeeded".
# shellcheck disable=SC2016 # $o is a yq variable.
# An app that does not exist has no objects; any other error of kapp fails, never an empty answer.
appObjects() {
  app="$1"
  shift
  if ! raw="$("$kappbin" inspect -a "$app" -n kube-system --raw "$@" 2> "kapp-inspect-$app.err")"; then
    if grep -q "App '$app' (namespace: kube-system) does not exist" "kapp-inspect-$app.err"; then
      rm -f "kapp-inspect-$app.err"
      echo '[]'
      return 0
    fi
    cat "kapp-inspect-$app.err" >&2
    rm -f "kapp-inspect-$app.err"
    return 1
  fi
  rm -f "kapp-inspect-$app.err"
  printf '%s\n' "$raw" | awk 'f || /^---$/ { f = 1; print }' | grep -v '^Succeeded$' | "$yqbin" ea -o json -I0 '. as $o ireduce ([]; . + [$o])'
}

# A release that is not installed has nothing to delete; any other error of helm fails, never an empty manifest.
releaseManifest() {
  if ! manifest="$("$helmbin" get manifest "$1" -n "$2" 2> "helm-get-$1.err")"; then
    if grep -q 'release: not found' "helm-get-$1.err"; then
      rm -f "helm-get-$1.err"
      return 0
    fi
    cat "helm-get-$1.err" >&2
    rm -f "helm-get-$1.err"
    return 1
  fi
  rm -f "helm-get-$1.err"
  printf '%s\n' "$manifest"
}

# storageInUse prints, for each StorageClass provider, the bound PVCs outside its own namespaces that use its StorageClasses.
# It runs in a command substitution, where errexit may not hold: a failed read returns non-zero, never an empty answer.
# shellcheck disable=SC2016,SC2154 # $scs, $nss, $sc and $ns are yq variables; the script that sources this file sets providers.
storageInUse() {
  pvcs="$("$kubectlbin" get persistentvolumeclaims -A -o json)" || return
  while IFS="$(printf '\t')" read -r plugin storageClasses namespaces; do
    [ -n "$plugin" ] || continue
    used="$(printf '%s\n' "$pvcs" | SCS="$storageClasses" NSS="$namespaces" "$yqbin" -p json -o yaml '
      (strenv(SCS) | split(",")) as $scs | (strenv(NSS) | split(",")) as $nss
      | .items[] | select(.status.phase == "Bound")
      | select(.spec.storageClassName as $sc | $scs | any_c(. == $sc))
      | select(.metadata.namespace as $ns | $nss | any_c(. == $ns) | not)
      | "PersistentVolumeClaim " + .metadata.namespace + "/" + .metadata.name')" || return
    if [ -n "$used" ]; then
      printf 'plugin %s: its StorageClass is used by\n%s\n' "$plugin" "$used"
    fi
  done <<EOF
$providers
EOF
}
