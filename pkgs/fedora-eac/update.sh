#!/usr/bin/env bash
# bump pkgs/fedora-eac to the newest kernel, shim and grub2 in fedora's
# stable updates (koji tag f<release>-updates), and refresh kernel.config from
# the new kernel-core rpm. these come from koji's kojipkgs, which keeps every
# build, so an old pin keeps building after fedora moves on.
#
#   pkgs/fedora-eac/update.sh        # same fedora release as sources.json
#   pkgs/fedora-eac/update.sh 46     # move to another release
#
# fedora ships kernel security fixes this way now, not through nixpkgs: run
# it about weekly, review the kernel.config diff, rebuild.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
release=${1:-$(jq -r .fedora "$here/sources.json")}
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# name version release, one line per package
cat > "$work/koji.py" <<'EOF'
import sys, xmlrpc.client
k = xmlrpc.client.ServerProxy("https://koji.fedoraproject.org/kojihub", allow_none=True)
for pkg in ["kernel", "shim", "grub2"]:
    b = k.getLatestBuilds(f"f{sys.argv[1]}-updates", None, pkg)
    if not b:
        sys.exit(f"no {pkg} build tagged f{sys.argv[1]}-updates")
    print(pkg, b[0]["version"], b[0]["release"])
EOF
builds=$(python3 -I "$work/koji.py" "$release")
echo "$builds"

declare -A ver rel
while read -r name v r; do ver[$name]=$v; rel[$name]=$r; done <<<"$builds"

rpms=(
  "kernel kernel-core"
  "kernel kernel-modules-core"
  "kernel kernel-modules"
  "kernel kernel-modules-extra"
  "shim shim-x64"
  "grub2 grub2-efi-x64"
)
json=$(jq -n --arg f "$release" --arg v "${ver[kernel]}" --arg r "${rel[kernel]}" \
  '{fedora: $f, kernel: {version: $v, release: $r}, rpms: {}}')
for entry in "${rpms[@]}"; do
  read -r src name <<<"$entry"
  url="https://kojipkgs.fedoraproject.org/packages/$src/${ver[$src]}/${rel[$src]}/x86_64/$name-${ver[$src]}-${rel[$src]}.x86_64.rpm"
  mapfile -t out < <(nix-prefetch-url --print-path --type sha256 "$url" 2>/dev/null)
  hash=$(nix hash convert --hash-algo sha256 --to sri "${out[0]}")
  json=$(jq --arg n "$name" --arg u "$url" --arg h "$hash" '.rpms[$n] = {url: $u, hash: $h}' <<<"$json")
  [ "$name" = kernel-core ] && core=${out[1]}
done

moddir="lib/modules/${ver[kernel]}-${rel[kernel]}.x86_64"
(cd "$work" && nix shell nixpkgs#rpm nixpkgs#cpio -c sh -c \
  "rpm2cpio '$core' | cpio -idm --quiet --no-absolute-filenames './$moddir/config'")
cp "$work/$moddir/config" "$here/kernel.config"
jq . <<<"$json" > "$here/sources.json"

# what eac v2 and pyria rely on; fail loudly if fedora ever drops one
for opt in BPF_LSM SECURITY_LOCKDOWN_LSM MODULE_SIG TCG_TPM EFI_STUB IA32_EMULATION; do
  grep -qx "CONFIG_$opt=y" "$here/kernel.config" || { echo "warning: CONFIG_$opt is no longer =y" >&2; }
done
echo "pinned kernel ${ver[kernel]}-${rel[kernel]}, shim ${ver[shim]}-${rel[shim]}, grub2 ${ver[grub2]}-${rel[grub2]}"
