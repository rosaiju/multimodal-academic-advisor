#!/bin/sh
# Builds deploy/vm/out/multimodal-academic-advisor.ova. Runs inside an Alpine
# container (see deploy/vm/README.md), with:
#   /src  = deploy/vm (this folder, read-only)
#   /work = deploy/vm/out (must already hold advisor-app.tar.gz from the Dockerfile)
# and /dev/kvm passed through so QEMU runs at native speed.
set -eu
UBUNTU_OVA=ubuntu-24.04-server-cloudimg-amd64.ova
UBUNTU_URL=https://cloud-images.ubuntu.com/releases/noble/release
NAME=multimodal-academic-advisor

apk add -q qemu-system-x86_64 qemu-img xorriso python3 curl tar
cd /work
test -f advisor-app.tar.gz || { echo "missing advisor-app.tar.gz"; exit 1; }

# 1. Official Ubuntu image, checked against Ubuntu's published SHA256SUMS.
if [ ! -f "$UBUNTU_OVA" ]; then curl -fL -o "$UBUNTU_OVA" "$UBUNTU_URL/$UBUNTU_OVA"; fi
curl -fsSL "$UBUNTU_URL/SHA256SUMS" | grep " \*$UBUNTU_OVA\$" | sed 's/ \*/  /' | sha256sum -c -
tar -xf "$UBUNTU_OVA" --wildcards '*.vmdk'
qemu-img convert -O qcow2 ubuntu-noble-24.04-cloudimg.vmdk disk.qcow2
rm -f ubuntu-noble-24.04-cloudimg.vmdk
qemu-img resize disk.qcow2 12G

# 2. cloud-init seed: user-data installs the app, then powers the VM off.
rm -rf seed && mkdir seed
cp /src/user-data seed/user-data
printf 'instance-id: advisor-build\nlocal-hostname: advisor-vm\n' > seed/meta-data
xorriso -as mkisofs -quiet -V cidata -J -R -o seed.iso seed

# 3. Serve the app tarball to the VM (QEMU user networking: host = 10.0.2.2).
python3 -m http.server 8088 --bind 127.0.0.1 >/dev/null 2>&1 &
HTTP_PID=$!

# Same hardware the .ovf declares: AHCI (SATA) disk, Intel E1000 NIC.
echo "Installing the app inside the VM (log: out/install-boot.log) ..."
timeout 1800 qemu-system-x86_64 -enable-kvm -cpu host -smp 4 -m 4096 \
  -device ahci,id=ahci \
  -drive id=d0,file=disk.qcow2,if=none,discard=unmap,detect-zeroes=unmap \
  -device ide-hd,drive=d0,bus=ahci.0 \
  -drive file=seed.iso,media=cdrom,if=ide \
  -netdev user,id=n0 -device e1000,netdev=n0 \
  -display none -serial file:install-boot.log -no-reboot
kill "$HTTP_PID" 2>/dev/null || true
grep -q "ADVISOR_INSTALL_OK" install-boot.log || { echo "app install did not complete (see install-boot.log)"; exit 1; }
if grep -E "Failed to run module|scripts_user.*failed|Traceback" install-boot.log; then
  echo "cloud-init reported a failure (see install-boot.log)"; exit 1
fi

# 4. Pack: streamOptimized VMDK + OVF + manifest -> OVA (OVF must come first).
qemu-img convert -O vmdk -o subformat=streamOptimized disk.qcow2 "$NAME-disk1.vmdk"
SIZE=$(stat -c %s "$NAME-disk1.vmdk")
CAPACITY=$(qemu-img info --output=json disk.qcow2 | python3 -c 'import json,sys; print(json.load(sys.stdin)["virtual-size"])')
sed -e "s/@SIZE@/$SIZE/" -e "s/@CAPACITY@/$CAPACITY/" /src/advisor.ovf.in > "$NAME.ovf"
{
  echo "SHA256($NAME.ovf)= $(sha256sum "$NAME.ovf" | cut -d' ' -f1)"
  echo "SHA256($NAME-disk1.vmdk)= $(sha256sum "$NAME-disk1.vmdk" | cut -d' ' -f1)"
} > "$NAME.mf"
rm -f "$NAME.ova"
tar -cf "$NAME.ova" --format=ustar "$NAME.ovf" "$NAME.mf" "$NAME-disk1.vmdk"
sha256sum "$NAME.ova" > "$NAME.ova.sha256"
ls -l "$NAME.ova"
echo "Done: out/$NAME.ova"
