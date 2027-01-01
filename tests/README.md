# Tests

## Unit Tests (test-render)

Validates composition logic without deploying resources.

```bash
make render
make validate
make test
```

## E2E Tests (e2etest-gvisor)

Creates an EKS cluster with OSS Karpenter, installs GVisorStack, and proves a
pod with `runtimeClassName: gvisor` runs on a gVisor node. The verification Job
creates a launcher pod so Karpenter provisions a `hops-gvisor` node, waits for
the startup taint to clear, then starts a probe pod. The Job fails if the probe
does not land on that pool, if the guest kernel output does not show the gVisor
sentry, or if the guest kernel matches the host node kernel. Before it exits, the Job prints
its own pod, the probe, events, NodePool and NodeClaim status, and Karpenter
controller logs, and saves that report in a ConfigMap.

```bash
make e2e
```
