locals {
  cluster_name    = substr((var.cluster_name != "" ? var.cluster_name : var.nuon_id), 0, 38)
  cluster_version = var.cluster_version

  instance_types = [var.default_instance_type]
  min_size       = var.min_size
  max_size       = var.max_size
  desired_size   = var.desired_size

  // Built from the maintenance_role_cluster_admin bool so that callers who can
  // only pass strings can still request cluster-admin. Empty when false, which
  // is the module's existing default (RBAC group governs permissions).
  maintenance_cluster_admin_associations = var.maintenance_role_cluster_admin ? {
    cluster_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
  } : {}

  // access entries
  // three roles in play: provision, deprovision, maintenance
  // this becomes the provision role
  default_access_entries = {
    "provision" = {
      principal_arn       = var.provision_iam_role_arn
      kubernetes_groups   = concat(["provision"], var.provision_role_eks_kubernetes_groups)
      policy_associations = var.provision_role_eks_access_entry_policy_associations,
      tags                = local.tags
    },
    "maintenance" = {
      principal_arn     = var.maintenance_iam_role_arn
      kubernetes_groups = concat(["maintenance"], var.maintenance_role_eks_kubernetes_groups)
      # The explicit map wins; maintenance_role_cluster_admin is the scalar
      # shorthand for callers that can only pass strings (see variables.tf).
      policy_associations = length(var.maintenance_role_eks_access_entry_policy_associations) > 0 ? var.maintenance_role_eks_access_entry_policy_associations : local.maintenance_cluster_admin_associations,
      tags                = local.tags
    },
    "deprovision" = {
      principal_arn       = var.deprovision_iam_role_arn
      kubernetes_groups   = concat(["deprovision"], var.deprovision_role_eks_kubernetes_groups)
      policy_associations = var.deprovision_role_eks_access_entry_policy_associations,
      tags                = local.tags
    },
  }

  break_glass_access_entry = var.break_glass_iam_role_arn != "" ? {
    "break_glass" = {
      principal_arn       = var.break_glass_iam_role_arn
      kubernetes_groups   = concat(["break_glass"], var.break_glass_role_eks_kubernetes_groups)
      policy_associations = var.break_glass_role_eks_access_entry_policy_associations,
      tags                = local.tags
    }
  } : {}

  access_entries = merge(local.default_access_entries, local.break_glass_access_entry, var.additional_access_entry)
}

resource "aws_kms_key" "eks" {
  description = "Key for ${local.cluster_name} EKS cluster"
}

module "eks" {
  source  = "terraform-aws-modules/eks/aws"
  version = "20.35.0"

  cluster_name                    = local.cluster_name
  cluster_version                 = local.cluster_version
  cluster_endpoint_private_access = true
  cluster_endpoint_public_access  = var.cluster_endpoint_public_access

  vpc_id     = data.aws_vpc.vpc.id
  subnet_ids = local.subnets.private.ids

  create_kms_key = false
  cluster_encryption_config = {
    provider_key_arn = aws_kms_key.eks.arn
    resources        = ["secrets"]
  }

  cluster_addons = {
    coredns                = {}
    eks-pod-identity-agent = {}
    kube-proxy             = {}
    vpc-cni = {
      most_recent = true
      preserve    = true
    }
  }

  authentication_mode                      = "API_AND_CONFIG_MAP"
  access_entries                           = local.access_entries
  enable_cluster_creator_admin_permissions = false

  # Node-to-node on every port, both directions.
  #
  # The module's built-in node group rules only allow the ephemeral range
  # (tcp 1025-65535) between nodes, so a pod on node A cannot reach a pod on
  # node B on any port below 1025 -- including 80 and 443. Anything that
  # crosses a node boundary to a privileged port silently hangs and then
  # times out; nothing is logged, because the packet never arrives.
  #
  # That is not a corner case under a Service of type LoadBalancer. In
  # instance target mode every node is a target, and with
  # externalTrafficPolicy: Cluster kube-proxy forwards to whichever backend
  # pod it picks -- usually on another node. The result reads as a flaky
  # backend: a fraction of requests die after exactly 5s with
  # ERR_EMPTY_RESPONSE while the rest are fine, and the fraction tracks the
  # odds of the chosen pod being remote.
  #
  # Verified on a 3-node cluster with an ingress-nginx DaemonSet: each pod
  # reached the controller on its own node and timed out to the other two.
  # Same target pod, cross-node: :80 timed out, :10254 returned 200, :8443
  # returned 400. Only the port differs.
  #
  # This mirrors what the Paradime SaaS clusters already set
  # (node_security_group_additional_rules.ingress_self_all, protocol -1,
  # ports 0-0, self = true), which is why SaaS never hit this.
  node_security_group_additional_rules = {
    ingress_self_all = {
      description = "Node to node all ports/protocols"
      protocol    = "-1"
      from_port   = 0
      to_port     = 0
      type        = "ingress"
      self        = true
    }
    egress_self_all = {
      description = "Node to node all ports/protocols"
      protocol    = "-1"
      from_port   = 0
      to_port     = 0
      type        = "egress"
      self        = true
    }
  }

  eks_managed_node_groups = {
    default = {
      instance_types = local.instance_types
      ami_type       = var.default_ami_type
      min_size       = local.min_size
      max_size       = local.max_size
      desired_size   = local.desired_size

      # Root volume size goes here, NOT in `disk_size`.
      #
      # terraform-aws-modules/eks creates a launch template for managed node
      # groups by default, and `disk_size` is silently ignored the moment it
      # does: the size has to be expressed as a block device mapping on the
      # template instead. Setting only disk_size produces a node group that
      # reports diskSize: null and nodes that quietly take the AMI default of
      # 20 GiB -- no error, no warning, and terraform reports success.
      #
      # Verified the hard way on 2026-08-13: with disk_size = 50 the launch
      # template came back with BlockDeviceMappings: none and all three nodes
      # had 20 GiB volumes.
      block_device_mappings = {
        xvda = {
          device_name = "/dev/xvda"
          ebs = {
            volume_size           = var.default_disk_size
            volume_type           = "gp3"
            encrypted             = true
            delete_on_termination = true
          }
        }
      }

      iam_role_additional_policies = {
        additional = "arn:aws:iam::aws:policy/AmazonSSMManagedInstanceCore"
      }
    }
  }

  tags = local.tags
}

# TODO: revisit this access method
resource "aws_security_group_rule" "runner_cluster_access" {
  type                     = "ingress"
  description              = "Allow ingress traffic from runner."
  from_port                = 0
  to_port                  = 0
  protocol                 = "-1"
  security_group_id        = module.eks.cluster_security_group_id
  source_security_group_id = data.aws_security_groups.runner.ids[0] # make this less brittle

  depends_on = [module.eks]
}
