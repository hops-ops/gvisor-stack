#!/bin/bash
# Install gVisor (runsc) on an EKS Amazon Linux 2023 node.
# nodeadm-config reads NodeConfig before userData, so the runsc handler belongs
# in the NodeConfig MIME part. A drop-in written later is ignored until nodeadm
# is re-run. A plain containerd restart only reloads the config nodeadm cached.
set -euxo pipefail

# renovate: datasource=github-releases depName=google/gvisor
GVISOR_RELEASE="__GVISOR_RELEASE__"
STATE_DIR="/var/lib/gvisor"
INSTALL_DIR="/usr/local/bin"
CONFIG="/etc/containerd/config.toml"

log() { echo "gvisor-bootstrap: $*"; }

case "$(uname -m)" in
  x86_64) ARCH="x86_64" ;;
  aarch64) ARCH="aarch64" ;;
  *) log "unsupported architecture $(uname -m)"; exit 1 ;;
esac

install -d -m 0755 "$STATE_DIR" "$INSTALL_DIR" /usr/bin /etc/eks/nodeadm.d /etc/containerd

# Fallback drop-in for a later nodeadm re-run when the NodeConfig MIME part
# was not applied. nodeadm-config has already cached the first NodeConfig.
cat >/etc/eks/nodeadm.d/10-gvisor.yaml <<'EOF'
apiVersion: node.eks.aws/v1alpha1
kind: NodeConfig
spec:
  containerd:
    config: |
      [plugins.'io.containerd.cri.v1.runtime'.containerd.runtimes.runsc]
        runtime_type = "io.containerd.runsc.v1"
EOF

if [ ! -x "${INSTALL_DIR}/runsc" ] || [ ! -x "${INSTALL_DIR}/containerd-shim-runsc-v1" ] || [ ! -x "${INSTALL_DIR}/gvisor-bin/gvisor_sentry" ]; then
  if ! command -v bzip2 >/dev/null 2>&1; then
    dnf install -y bzip2 tar gzip
  fi

  workdir=$(mktemp -d)
  trap 'rm -rf "$workdir"' EXIT

  BASE="https://storage.googleapis.com/gvisor/releases/release/${GVISOR_RELEASE}/${ARCH}"
  curl --fail --silent --show-error --location --retry 5 \
    --output "${workdir}/gvisor.tar.bz2" \
    "${BASE}/gvisor.tar.bz2"
  curl --fail --silent --show-error --location --retry 5 \
    --output "${workdir}/gvisor.tar.bz2.sha512" \
    "${BASE}/gvisor.tar.bz2.sha512"
  (
    cd "$workdir"
    sha512sum -c gvisor.tar.bz2.sha512
  )
  tar -xjf "${workdir}/gvisor.tar.bz2" -C "$INSTALL_DIR"
  chmod a+rx "${INSTALL_DIR}/runsc" "${INSTALL_DIR}/containerd-shim-runsc-v1"
  chmod -R a+rX "${INSTALL_DIR}/gvisor-bin"
  # containerd looks up the shim on PATH. Keep gvisor-bin next to runsc in
  # both locations because the sentry re-executes from that directory.
  cp -a "${INSTALL_DIR}/runsc" "${INSTALL_DIR}/containerd-shim-runsc-v1" /usr/bin/
  rm -rf /usr/bin/gvisor-bin
  cp -a "${INSTALL_DIR}/gvisor-bin" /usr/bin/gvisor-bin
  chmod a+rx /usr/bin/runsc /usr/bin/containerd-shim-runsc-v1
  trap - EXIT
  rm -rf "$workdir"
fi

if [ ! -x /usr/bin/containerd-shim-runsc-v1 ] || [ ! -x /usr/local/bin/runsc ]; then
  log "runsc or containerd-shim-runsc-v1 is missing after install"
  exit 1
fi

handler_ready() {
  [ -f "$CONFIG" ] && grep -q 'runtimes.runsc' "$CONFIG"
}

restart_containerd_if_running() {
  if systemctl is-active --quiet containerd; then
    systemctl restart containerd
    for _ in $(seq 1 30); do
      if [ -S /run/containerd/containerd.sock ]; then
        return 0
      fi
      sleep 1
    done
    log "containerd socket did not appear after restart"
    exit 1
  fi
}

if handler_ready; then
  # containerd may already be running if userData started after nodeadm-run.
  restart_containerd_if_running
  touch "${STATE_DIR}/bootstrap.done"
  log "gVisor runtime installed"
  exit 0
fi

nodeadm_finished() {
  nodeadm_state=$(systemctl show -p ActiveState --value nodeadm-run.service || true)
  nodeadm_exit=$(systemctl show -p ExecMainExitTimestamp --value nodeadm-run.service || true)
  [ -n "$nodeadm_exit" ] && [ "$nodeadm_exit" != "n/a" ] && [ "$nodeadm_state" != "activating" ] && [ "$nodeadm_state" != "active" ]
}

# userData normally runs before nodeadm-run. Do not wait here: nodeadm-run
# starts after userData, and waiting would block the join. The reload unit
# sets GVISOR_WAIT_FOR_NODEADM=1 and waits.
if [ "${GVISOR_WAIT_FOR_NODEADM:-}" != "1" ] && ! nodeadm_finished; then
  log "runsc handler is not in containerd config yet; reload scheduled"
  exit 0
fi

# Wait until the first nodeadm run has finished. The oneshot is inactive
# both before it starts and after it exits, so wait for its exit timestamp.
# Re-running nodeadm while that join is still in progress races it.
for _ in $(seq 1 180); do
  if nodeadm_finished; then
    break
  fi
  sleep 2
done

if ! nodeadm_finished; then
  log "nodeadm-run did not finish before the gVisor reload"
  exit 1
fi

if handler_ready; then
  restart_containerd_if_running
  touch "${STATE_DIR}/bootstrap.done"
  log "gVisor runtime installed"
  exit 0
fi

# Restarting containerd only reloads the config nodeadm already wrote.
# Re-run nodeadm so it regenerates containerd config from the drop-in,
# including the runsc runtime handler.
/usr/bin/nodeadm init \
  --config-source imds://user-data \
  --config-source file:///etc/eks/nodeadm.d/ \
  --config-cache /run/eks/nodeadm/config.json

if ! handler_ready; then
  log "containerd config is missing the runsc runtime"
  exit 1
fi

systemctl restart containerd
for _ in $(seq 1 30); do
  if [ -S /run/containerd/containerd.sock ]; then
    break
  fi
  sleep 1
done
if [ ! -S /run/containerd/containerd.sock ]; then
  log "containerd socket is missing after the runsc handler reload"
  exit 1
fi

touch "${STATE_DIR}/bootstrap.done"
log "gVisor runtime installed"
