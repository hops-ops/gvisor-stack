# gvisor-stack

Installs the [gVisor](https://gvisor.dev/) `runsc` runtime and a `gvisor`
RuntimeClass on self-managed EKS, and provisions Karpenter nodes that register
the containerd handler.

**API group:** `hops.ops.com.ai`

This stack is independent of Agent Substrate. Workloads, including
`hops-ops/agent-sandbox-stack`, opt in with `runtimeClassName: gvisor`.

## What it creates

| Resource | Purpose |
|---|---|
| Namespace `gvisor-system` | Startup-taint remover |
| RuntimeClass `gvisor` | Handler `runsc`; selects gVisor nodes and tolerates the permanent taint |
| Karpenter `EC2NodeClass` | Amazon Linux 2023 userData that installs runsc |
| Karpenter `NodePool` | Graviton families by default |

Node userData follows the current gVisor release layout:

- download the pinned `gvisor.tar.bz2` and check the published SHA-512
- install `runsc`, `containerd-shim-runsc-v1`, and `gvisor-bin/`
- write the nodeadm drop-in for the `runsc` handler before `nodeadm-run`
- start the reload unit from userData so nodeadm is re-run even when userData
  executes after `nodeadm-run` has already finished
- re-run nodeadm after the node joins so containerd loads that handler

nodeadm caches NodeConfig before it reads later drop-ins, and a plain
containerd restart only reloads that cached config. The bootstrap writes the
drop-in first, then re-runs nodeadm.

## Prerequisites

1. Crossplane with `provider-kubernetes`.
2. Self-managed OSS Karpenter. `hops-ops/aws-eks-cluster` installs Karpenter.
   EKS Auto Mode is not supported by this stack.
3. [`aws-eks-cluster`](https://github.com/hops-ops/aws-eks-cluster) selects
   subnets by ID and does not apply the `karpenter.sh/discovery` tag. Set
   `spec.karpenter.subnetSelectorTerms` to those subnet IDs. Security groups
   default to `aws:eks:cluster-name=<clusterName>`, which that stack applies
   to the cluster security group. Override
   `spec.karpenter.securityGroupSelectorTerms` when the cluster uses a
   different tag.

## Usage

```yaml
apiVersion: hops.ops.com.ai/v1alpha1
kind: GVisorStack
metadata:
  name: gvisor
  namespace: default
spec:
  clusterName: my-cluster
  karpenter:
    role: my-cluster-node
```

Workloads opt in with `runtimeClassName: gvisor`. The RuntimeClass selects
nodes labeled `gvisor.hops.ops.com.ai/enabled=true` and tolerates the permanent
taint `gvisor.hops.ops.com.ai/enabled=true:NoSchedule`.

The NodePool also sets the startup taint
`gvisor.hops.ops.com.ai/enabled-not-ready=true:NoSchedule`. Karpenter rejects a
NodePool that repeats the same taint key and effect in both `taints` and
`startupTaints`. A DaemonSet removes the startup taint after `runsc`, the
containerd shim, and the handler reload have finished.

Default nodes are Graviton (`arm64`, families `c7g`, `m7g`, `r7g`, `t4g`, at
least 2 vCPU). Set `karpenter.architecture: amd64` to use Intel families
instead.

## Spec reference

| Field | Default | Description |
|---|---|---|
| `clusterName` | required | Target cluster; default ProviderConfig name |
| `gvisorRelease` | `20261231.0` | gVisor point release installed on the nodes |
| `karpenter.role` | required | EC2NodeClass IAM node role |
| `karpenter.architecture` | `arm64` | Node architecture |
| `karpenter.minCPU` | `2` | Minimum instance vCPU count |

## Status

```yaml
status:
  ready: true
  namespace: gvisor-system
  nodePoolName: hops-gvisor
  nodeClassName: hops-gvisor
  runtimeClassName: gvisor
  gvisorRelease: "20261231.0"
  architecture: arm64
```

## Development

```bash
make render
make validate
make test
```

## E2E

CI creates a real EKS cluster with [`aws-eks-cluster`](https://github.com/hops-ops/aws-eks-cluster)
`v0.10.1` and self-managed OSS Karpenter, applies GVisorStack, and waits for a
verification Job. That Job:

1. Starts a launcher pod that asks Karpenter to provision a node from NodePool
   `hops-gvisor`.
2. Waits until the startup taint is gone.
3. Starts a pod with `runtimeClassName: gvisor`.
4. Requires the pod to complete on that node.
5. Requires `dmesg` inside the pod to show the gVisor sentry, and requires the
   guest kernel to differ from the host node's `status.nodeInfo.kernelVersion`.

The test fails if the pod never schedules, if Karpenter does not create the
node, if `dmesg` does not mention gVisor, or if the guest kernel matches the
host kernel.

The `hops-github-actions` role session lasts 2 hours, so the e2e test and
ordered cleanup are capped to finish inside that window. A leftover-cleanup
job then re-assumes the role and deletes any remaining `e2e-gvisor-<digits>`
clusters and nodes, skipping a cluster whose workflow run is still in progress.

```bash
make e2e
```

## License

Apache-2.0
