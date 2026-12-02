# Stage 1 of the VM appliance build (see deploy/vm/README.md).
#
# Builds the app exactly as it will sit inside the VM - /opt/advisor with the
# backend virtualenv and the built frontend - on the same OS as the VM
# (Ubuntu 24.04, Python 3.12, Node 22), then packs it as /advisor-app.tar.gz.
# build-vm.sh copies that tarball into the official Ubuntu cloud image.
# Build context: the repository root.
FROM ubuntu:24.04

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      python3 python3-venv python3-pip ca-certificates curl gnupg \
 && curl -fsSL https://deb.nodesource.com/setup_22.x | bash - \
 && apt-get install -y --no-install-recommends nodejs \
 && rm -rf /var/lib/apt/lists/*

COPY . /opt/advisor
WORKDIR /opt/advisor

# Backend: its own virtual environment, with PDF/image transcript support.
RUN python3 -m venv backend/.venv \
 && backend/.venv/bin/pip install --no-cache-dir --upgrade pip \
 && backend/.venv/bin/pip install --no-cache-dir -e "backend[ingestion]"

# Frontend: built once; served in the VM by `vite preview`, which proxies /api.
RUN cd frontend && npm ci --no-audit --no-fund && npm run build

RUN tar -C /opt -czf /advisor-app.tar.gz advisor
