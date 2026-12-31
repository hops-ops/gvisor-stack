# AGENTS

- Avoid Upbound-hosted configuration packages (paid-account restrictions). Favor crossplane-contrib packages.
- Target Crossplane 2+: do not set deletionPolicy on managed resources; use managementPolicies and defaults.
- Write the runsc containerd drop-in before nodeadm reads NodeConfig, then re-run nodeadm. A plain containerd restart does not reload handlers that nodeadm cached.
- `taints` and `startupTaints` must not reuse the same key and effect. Karpenter 1.15 rejects that NodePool.
- EKS Auto Mode is out of scope. This stack targets self-managed OSS Karpenter.
- Keep the startup taint until runsc, the containerd shim, and the runsc handler are ready.
