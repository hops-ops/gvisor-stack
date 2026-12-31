import models.io.upbound.dev.meta.v1alpha1 as metav1alpha1

# ==============================================================================
# Unit tests for GVisorStack XRD
# ==============================================================================
_items = [
    # ==========================================================================
    # Test 1: minimal claim composes gVisor nodes and the gvisor RuntimeClass.
    # ==========================================================================
    metav1alpha1.CompositionTest {
        metadata.name = "minimal-renders-gvisor-nodes"
        spec = {
            compositionPath = "apis/gvisorstacks/composition.yaml"
            xrdPath = "apis/gvisorstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = {
                apiVersion = "hops.ops.com.ai/v1alpha1"
                kind = "GVisorStack"
                metadata.name = "gvisor"
                spec = {
                    clusterName = "my-cluster"
                    karpenter.role = "my-cluster-node"
                }
            }
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "gvisor-ec2nodeclass"
                    spec.forProvider.manifest = {
                        kind = "EC2NodeClass"
                        metadata.name = "hops-gvisor"
                        spec = {
                            role = "my-cluster-node"
                            securityGroupSelectorTerms = [
                                {
                                    tags = {
                                        "aws:eks:cluster-name" = "my-cluster"
                                    }
                                }
                            ]
                            subnetSelectorTerms = [
                                {
                                    tags = {
                                        "karpenter.sh/discovery" = "my-cluster"
                                    }
                                }
                            ]
                        }
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "gvisor-nodepool"
                    spec.forProvider.manifest = {
                        kind = "NodePool"
                        metadata.name = "hops-gvisor"
                        spec.template = {
                            metadata.labels = {
                                "gvisor.hops.ops.com.ai/enabled" = "true"
                            }
                            spec.taints = [
                                {
                                    key = "gvisor.hops.ops.com.ai/enabled"
                                    value = "true"
                                    effect = "NoSchedule"
                                }
                            ]
                            spec.startupTaints = [
                                {
                                    key = "gvisor.hops.ops.com.ai/enabled-not-ready"
                                    value = "true"
                                    effect = "NoSchedule"
                                }
                            ]
                        }
                    }
                }
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "gvisor-runtimeclass-gvisor"
                    spec.forProvider.manifest = {
                        kind = "RuntimeClass"
                        metadata.name = "gvisor"
                        handler = "runsc"
                        scheduling = {
                            nodeSelector = {
                                "gvisor.hops.ops.com.ai/enabled" = "true"
                            }
                            tolerations = [
                                {
                                    key = "gvisor.hops.ops.com.ai/enabled"
                                    operator = "Equal"
                                    value = "true"
                                    effect = "NoSchedule"
                                }
                            ]
                        }
                    }
                }
            ]
        }
    }
    # ==========================================================================
    # Test 2: default requirements select Graviton families and at least 2 vCPU.
    # ==========================================================================
    metav1alpha1.CompositionTest {
        metadata.name = "default-graviton-requirements"
        spec = {
            compositionPath = "apis/gvisorstacks/composition.yaml"
            xrdPath = "apis/gvisorstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xrPath = "examples/gvisorstacks/standard.yaml"
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "gvisor-nodepool"
                    spec.forProvider.manifest.spec.template.spec.requirements = [
                        {key = "kubernetes.io/arch", operator = "In", values = ["arm64"]}
                        {key = "kubernetes.io/os", operator = "In", values = ["linux"]}
                        {key = "karpenter.sh/capacity-type", operator = "In", values = ["on-demand"]}
                        {key = "karpenter.k8s.aws/instance-family", operator = "In", values = ["c7g", "m7g", "r7g", "t4g"]}
                        {key = "karpenter.k8s.aws/instance-cpu", operator = "Gte", values = ["2"]}
                        {key = "karpenter.k8s.aws/instance-size", operator = "NotIn", values = ["metal", "metal-24xl", "metal-48xl", "metal-16xl", "metal-32xl"]}
                    ]
                }
            ]
        }
    }
    # ==========================================================================
    # Test 3: amd64 example switches the default families.
    # ==========================================================================
    metav1alpha1.CompositionTest {
        metadata.name = "amd64-families"
        spec = {
            compositionPath = "apis/gvisorstacks/composition.yaml"
            xrdPath = "apis/gvisorstacks/definition.yaml"
            xrPath = "examples/gvisorstacks/amd64.yaml"
            timeoutSeconds = 60
            validate = False
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "gvisor-nodepool"
                    spec.forProvider.manifest.spec.template.spec.requirements = [
                        {key = "kubernetes.io/arch", operator = "In", values = ["amd64"]}
                        {key = "kubernetes.io/os", operator = "In", values = ["linux"]}
                        {key = "karpenter.sh/capacity-type", operator = "In", values = ["on-demand"]}
                        {key = "karpenter.k8s.aws/instance-family", operator = "In", values = ["c7i", "m7i", "r7i"]}
                        {key = "karpenter.k8s.aws/instance-cpu", operator = "Gte", values = ["2"]}
                        {key = "karpenter.k8s.aws/instance-size", operator = "NotIn", values = ["metal", "metal-24xl", "metal-48xl", "metal-16xl", "metal-32xl"]}
                    ]
                }
            ]
        }
    }
    # ==========================================================================
    # Test 4: provider config refs default to clusterName.
    # ==========================================================================
    metav1alpha1.CompositionTest {
        metadata.name = "provider-config-refs-default-to-cluster-name"
        spec = {
            compositionPath = "apis/gvisorstacks/composition.yaml"
            xrdPath = "apis/gvisorstacks/definition.yaml"
            timeoutSeconds = 60
            validate = False
            xr = {
                apiVersion = "hops.ops.com.ai/v1alpha1"
                kind = "GVisorStack"
                metadata.name = "gvisor"
                spec = {
                    clusterName = "prod-cluster"
                    karpenter.role = "prod-cluster-node"
                }
            }
            assertResources = [
                {
                    apiVersion = "kubernetes.m.crossplane.io/v1alpha1"
                    kind = "Object"
                    metadata.name = "gvisor-namespace"
                    spec.providerConfigRef = {
                        name = "prod-cluster"
                        kind = "ProviderConfig"
                    }
                }
            ]
        }
    }
]

items = _items
