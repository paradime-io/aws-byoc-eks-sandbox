locals {
  # nuon dns
  enable_nuon_dns = contains(["1", "true"], var.enable_nuon_dns)
  nuon_dns = {
    enabled              = local.enable_nuon_dns
    internal_root_domain = var.internal_root_domain
    public_root_domain   = var.public_root_domain
  }

  # tags for all of the resources
  default_tags = merge(var.tags, {
    "install.nuon.co/id"   = var.nuon_id
    "sandbox.nuon.co/name" = "aws-eks"
  })
  tags = merge(
    var.additional_tags,
    local.default_tags,
  )

  roles = {
    provision_iam_role_name   = split("/", var.provision_iam_role_arn)[length(split("/", var.provision_iam_role_arn)) - 1]
    deprovision_iam_role_name = split("/", var.deprovision_iam_role_arn)[length(split("/", var.deprovision_iam_role_arn)) - 1]
    maintenance_iam_role_name = split("/", var.maintenance_iam_role_arn)[length(split("/", var.maintenance_iam_role_arn)) - 1]
    break_glass_iam_role_name = var.break_glass_iam_role_arn != "" ? split("/", var.break_glass_iam_role_arn)[length(split("/", var.break_glass_iam_role_arn)) - 1] : ""
  }
}

#
# from cloudformation
#

variable "vpc_id" {
  type        = string
  description = "The ID of the AWS VPC to provision the sandbox in."
}

variable "maintenance_iam_role_arn" {
  type        = string
  description = "The provision IAM Role ARN"
}

variable "provision_iam_role_arn" {
  type        = string
  description = "The maintenance IAM Role ARN"
}

variable "deprovision_iam_role_arn" {
  type        = string
  description = "The deprovision IAM Role ARN"
}

variable "break_glass_iam_role_arn" {
  type        = string
  description = "The break glass IAM Role ARN. If provided, an EKS access entry will be created for this role."
  default     = ""
}

#
# values from cloudformation install stack
#

# policies and roles
variable "provision_role_eks_kubernetes_groups" {
  type        = list(any)
  description = "List of Kubernetes Groups to add this role to. The provision role is assigned to a provision group automatically. These are additional groups."
  default     = []
}

variable "maintenance_role_eks_kubernetes_groups" {
  type        = list(any)
  description = "List of Kubernetes Groups to add this role to. The maintenance role is assigned to a maintenance group automatically. These are additional groups."
  default     = []
}

variable "deprovision_role_eks_kubernetes_groups" {
  type        = list(any)
  description = "List of Kubernetes Groups to add this role to. The deprovision role is assigned to a deprovision group automatically. These are additional groups."
  default     = []
}

variable "break_glass_role_eks_kubernetes_groups" {
  type        = list(any)
  description = "List of Kubernetes Groups to add the break glass role to. The break glass role is assigned to a break_glass group automatically. These are additional groups."
  default     = []
}

#
# vendor defined via app config
#

variable "provision_role_eks_access_entry_policy_associations" {
  type        = map(any)
  description = "EKS Cluster Access Entry Policy Associations for provision role."
  default = {
    cluster_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
    eks_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
  }
}

variable "maintenance_role_eks_access_entry_policy_associations" {
  type        = map(any)
  description = "EKS Cluster Access Entry Policy Associations for maintenance role. Defaults to none meaning permissions are governed by eponymous RBAC group."
  default     = {}
  # default = {
  #   cluster_admin = {
  #     policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  #     access_scope = {
  #       type = "cluster"
  #     }
  #   }
  #   eks_admin = {
  #     policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
  #     access_scope = {
  #       type = "cluster"
  #     }
  #   }
  # }
}

# Scalar shorthand for the cluster-admin case of the map above.
#
# The map variant cannot be set by every caller. Nuon writes sandbox [vars] to a
# .tfvars file where every value is a *string*, and a quoted string is not
# coerced into a complex type:
#
#   associations = "{\"cluster_admin\":{...}}"   -> Invalid value for input variable
#
# (`-var` on the command line does coerce, so this "works" locally and still
# fails on the runner -- test with -var-file.) A bool has no such problem:
# "true" parses straight to true, so this is expressible where the map is not.
#
# It is needed because the maintenance role deploys every component, and the
# sandbox default RBAC group is deliberately "admin minus secrets get/list/watch"
# with no cluster-scoped roles. Charts that install a secret manager and its RBAC
# cannot run under that: they read back secrets they just created, need
# ClusterRoles for CSI provisioners, and are refused as privilege escalation when
# granting rights the granter does not hold.
#
# Ignored when maintenance_role_eks_access_entry_policy_associations is set, so
# callers that can express the map keep full control.
variable "maintenance_role_cluster_admin" {
  type        = bool
  description = "Grant the maintenance role AmazonEKSClusterAdminPolicy at cluster scope. Scalar alternative to maintenance_role_eks_access_entry_policy_associations for callers that can only pass strings."
  default     = false
}

variable "deprovision_role_eks_access_entry_policy_associations" {
  type        = map(any)
  description = "EKS Cluster Access Entry Policy Associations for deprovision role."
  default = {
    cluster_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
    eks_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
  }
}

variable "break_glass_role_eks_access_entry_policy_associations" {
  type        = map(any)
  description = "EKS Cluster Access Entry Policy Associations for break glass role."
  default = {
    cluster_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
    eks_admin = {
      policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
      access_scope = {
        type = "cluster"
      }
    }
  }
}

variable "additional_access_entry" {
  type        = map(any)
  description = "A single access entry. Useful when providing access to an additional role."
  default     = {}
  # default = {
  #   "admin-access-for-org" = {
  #     principal_arn     = {{ admin_access_role }},
  #     kubernetes_groups = []
  #     policy_associations = {
  #       cluster_admin = {
  #         policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  #         access_scope = {
  #           type = "cluster"
  #         }
  #       }
  #       eks_admin = {
  #         policy_arn = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSAdminPolicy"
  #         access_scope = {
  #           type = "cluster"
  #         }
  #       }
  #     }
  #   }
  # }
}

# maintenance role RBAC
variable "maintenance_cluster_role_rules_override" {
  type = list(object({
    apiGroups     = list(string),
    resources     = list(string),
    verbs         = list(string),
    resourceNames = optional(list(string)),
  }))
  description = "A list of rules for the ClusterRole definition for the maintenance group. If this value is provided, these rules will be used instead."
  default     = []
}


# kyverno policies
variable "kyverno_policy_dir" {
  type        = string
  description = "Path to a directory with kyverno policy manifests."
  default     = "./kyverno-policies"
}

# additional IRSAs
variable "additional_irsas" {
  # name and serviceaccount are combined in oids.k8s.namespace_service_accounts as ["${var.namespace}:${serviceaccount}"]
  type = list(object({
    role_name       = string,
    namespace       = string,
    service_account = string,
  }))
  description = "List of additional IRSA accounts to create."
  default     = []
}

#
# install inputs
#

# cluster details
variable "cluster_version" {
  type        = string
  description = "The Kubernetes version to use for the EKS cluster."
  default     = "1.32"
}


variable "cluster_name" {
  type        = string
  description = "The name of the EKS cluster. If not provided, the install ID will be used by default."
  default     = ""
}

variable "cluster_endpoint_public_access" {
  type        = bool
  description = "Whether the EKS cluster API server endpoint is publicly accessible."
  default     = false
}

variable "min_size" {
  type        = number
  default     = 2
  description = "The minimum number of nodes in the managed node group."
}

variable "max_size" {
  type        = number
  default     = 5
  description = "The maximum number of nodes in the managed node group."
}

variable "desired_size" {
  type        = number
  default     = 3
  description = "The desired number of nodes in the managed node group."
}

variable "default_instance_type" {
  type        = string
  default     = "t3a.medium"
  description = "The EC2 instance type to use for the EKS cluster's default node group."
}

variable "default_ami_type" {
  type        = string
  default     = "AL2023_x86_64_STANDARD"
  description = <<-EOT
    AMI type for the default node group. Must match the architecture of
    default_instance_type: a Graviton instance type (m7g, c7g, r7g, t4g) needs
    AL2023_ARM_64_STANDARD, otherwise EKS rejects the node group with
    "[<type>] is not a valid instance type for requested amiType <ami>".
  EOT

  validation {
    condition = contains([
      "AL2023_x86_64_STANDARD",
      "AL2023_ARM_64_STANDARD",
      "BOTTLEROCKET_x86_64",
      "BOTTLEROCKET_ARM_64",
    ], var.default_ami_type)
    error_message = "default_ami_type must be one of AL2023_x86_64_STANDARD, AL2023_ARM_64_STANDARD, BOTTLEROCKET_x86_64, BOTTLEROCKET_ARM_64."
  }
}

# Root volume size for the default node group.
#
# The module previously left this unset, taking the EKS default of 20 GiB. That
# is enough for a small estate but not for large application images: a node
# holding a dozen or so images plus one ~4 GiB (compressed) image runs out
# mid-extraction and the pull fails with
#
#   failed to extract layer ... to overlayfs: ... no space left on device
#
# reported to the pod as a plain ImagePullBackOff. The image and tag are both
# fine, so it reads as a registry or permissions fault; the node's DiskPressure
# condition is the real tell. Nodes that already hold the image keep working,
# so the failure also looks intermittent -- it tracks which node the pod lands
# on rather than anything about the pod.
#
# 20 GiB keeps the previous behaviour by default. For reference, the Paradime
# SaaS clusters give their equivalent workers 50 GiB (ebs_size_worker) and use
# 75-100 GiB for scheduler and larger instance types.
variable "default_disk_size" {
  type        = number
  default     = 20
  description = "Root volume size in GiB for the default node group. Raise it when the workload pulls large container images; the 20 GiB default fails mid-extraction with 'no space left on device'."

  validation {
    condition     = var.default_disk_size >= 20 && var.default_disk_size <= 16384
    error_message = "default_disk_size must be between 20 and 16384 GiB."
  }
}


variable "additional_tags" {
  type        = map(any)
  description = "Extra tags to append to the default tags that will be added to install resources."
  default     = {}
}

variable "additional_namespaces" {
  type        = list(string)
  description = "A list of namespaces that should be created on the cluster. The `{{.nuon.install.id}}` namespace is created by default."
  default     = []
}

variable "helm_driver" {
  type        = string
  description = "One of 'configmap' or 'secret'"
  default     = "secret"
}

#
# toggle-able components
#

# Nuon DNS
variable "enable_nuon_dns" {
  type        = string
  default     = "false"
  description = "Whether or not the cluster should use a nuon-provided nuon.run domain. Controls the cert-manager-issuer and the route_53_zone."
}

#
# set by nuon
#

variable "nuon_id" {
  type        = string
  description = "The nuon id for this install. Used for naming purposes."
}

variable "region" {
  type        = string
  description = "The region to launch the cluster in."
}

# DNS
variable "public_root_domain" {
  type        = string
  description = "The public root domain."
}

# NOTE: if you would like to create an internal load balancer, with TLS, you will have to use the public domain.
variable "internal_root_domain" {
  type        = string
  description = "The internal root domain."
}

variable "tags" {
  type        = map(any)
  description = "List of custom tags to add to the install resources. Used for taxonomic purposes."
}


# Additional labelled+tainted node groups, as a JSON *string*.
#
# Why a string and not map(object): every Nuon [vars] value is rendered into a
# .tfvars file as a quoted string, and terraform does not coerce a quoted
# string into a complex type there (`-var` on the command line does, which
# makes this easy to "prove" working locally and still fail on the runner --
# test with -var-file). A scalar survives that trip intact, so the whole pool
# specification travels as one JSON scalar and is jsondecode()d here.
#
# Shape: { "<env-label>": { instance_type, ami_type, disk_size, min_size,
#                           max_size, desired_size } }
#
# Each entry becomes one managed node group carrying
#   labels = { env = "<key>" }
#   taints = { env = { key = "env", value = "<key>", effect = "NO_SCHEDULE" } }
#
# The label/taint pair mirrors the Paradime SaaS clusters, where the same
# values are set as kubelet flags (--node-labels / --register-with-taints) in
# self-managed launch templates. The mechanism differs -- managed node groups
# set them through the EKS API -- but the scheduling result is identical, and
# unlike a post-hoc `kubectl label` both survive node replacement, because EKS
# reapplies them to every instance the group launches.
#
# The app charts hardcode this affinity (values are not exposed through the
# charts), so a cluster without these pools cannot schedule the workload at
# all: deployments require env=worker-arm, cronjobs env=cronjobs-arm, and the
# scheduler DaemonSet accepts ONLY env=scheduler-arm/scheduler-arm-v2 with no
# fallback.
#
# Defaults to "" so the module is unchanged for every other caller.
variable "node_pools_json" {
  type        = string
  default     = ""
  description = "JSON object of additional node groups keyed by env label; each gets labels.env and a matching NO_SCHEDULE taint. Passed as a string because Nuon [vars] cannot express complex types."

  validation {
    condition     = var.node_pools_json == "" || can(jsondecode(var.node_pools_json))
    error_message = "node_pools_json must be empty or a valid JSON object."
  }
}
