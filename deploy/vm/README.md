# VM appliance

`multimodal-academic-advisor.ova` is an importable VirtualBox appliance: Ubuntu 24.04
with the advisor pre-installed. Both servers start on boot as systemd services.

## Use it

1. Install VirtualBox 7.x, then **File → Import Appliance…** → the `.ova` → **Finish**.
2. Forward the web port once (the VM uses NAT networking). Either:
   - GUI: select the VM → **Settings → Network → Adapter 1 → Advanced → Port
     Forwarding → +**, Host Port `5173`, Guest Port `5173` → OK; or
   - command line (VirtualBox closed or VM powered off):
     ```
     VBoxManage modifyvm "Multimodal Academic Advisor" --natpf1 "web,tcp,127.0.0.1,5173,,5173"
     ```
3. Start the VM, wait for the login prompt (about a minute), then open
   **<http://localhost:5173>** on the host.

| | |
|---|---|
| Login | `student` / `advisor` (has `sudo`) |
| App | `/opt/advisor` (a copy of this repository, built) |
| Services | `advisor-backend` (uvicorn, 127.0.0.1:8000), `advisor-frontend` (`vite preview`, 0.0.0.0:5173) |
| Status / logs | `systemctl status advisor-backend advisor-frontend`, `journalctl -u advisor-backend` |
| Settings | `/opt/advisor/backend/.env`, created on first boot with a random `JWT_SECRET` |

No API keys are inside the appliance. Without them the advisor answers from the degree
engine and voice is off. To enable Gemini or voice, add `LLM_PROVIDER=gemini`,
`GEMINI_API_KEY=…` and/or `DEEPGRAM_API_KEY=…` to `/opt/advisor/backend/.env`, then
`sudo systemctl restart advisor-backend`.

## Build it

The appliance is built reproducibly from this folder; nothing is configured by hand.

1. `Dockerfile` builds `/opt/advisor` on Ubuntu 24.04 (Python 3.12 virtualenv, `npm ci`,
   `npm run build`) and packs it as `advisor-app.tar.gz`.
2. `build-vm.sh` (in an Alpine container with QEMU/KVM) takes the **official Ubuntu
   24.04 cloud image**, checks it against Ubuntu's SHA256SUMS, and boots it once with
   `user-data` (cloud-init). That installs Node 22 and the app, enables the services,
   makes networking work on any NIC, disables cloud-init, and powers off.
3. The disk is converted to a streamOptimized VMDK and packed with `advisor.ovf.in`
   (SATA disk, E1000 NIC, 2 CPUs, 2 GB RAM) and a SHA-256 manifest into the `.ova`.

```bash
# from the repository root, with Docker running (Linux/WSL2 host with /dev/kvm)
mkdir -p deploy/vm/out
docker build -f deploy/vm/Dockerfile -t advisor-vm-app .
cid=$(docker create advisor-vm-app) && docker cp "$cid:/advisor-app.tar.gz" deploy/vm/out/ && docker rm "$cid"
docker run --rm --device /dev/kvm -v "$PWD/deploy/vm/out:/work" -v "$PWD/deploy/vm:/src:ro" alpine sh /src/build-vm.sh
```

The `.ova` (about 1 GB) is too large for git; it is attached to a GitHub Release instead.
