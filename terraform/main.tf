provider "kubernetes" {
  config_path = var.kubeconfig
}

provider "helm" {
  kubernetes = {
    config_path = var.kubeconfig
  }
}

resource "kubernetes_namespace_v1" "lab" {
  metadata {
    name = var.namespace
    labels = {
      "app.kubernetes.io/managed-by"       = "terraform"
      "pod-security.kubernetes.io/enforce" = "baseline"
      "pod-security.kubernetes.io/warn"    = "restricted"
    }
  }
}

resource "kubernetes_resource_quota_v1" "lab" {
  metadata {
    name      = "cuota"
    namespace = kubernetes_namespace_v1.lab.metadata[0].name
  }

  spec {
    hard = {
      "pods"            = "10"
      "requests.cpu"    = "200m"
      "requests.memory" = "256Mi"
      "limits.cpu"      = "1"
      "limits.memory"   = "512Mi"
    }
  }
}

resource "helm_release" "estado" {
  name      = "estado"
  chart     = "${path.module}/../helm/estado"
  namespace = kubernetes_namespace_v1.lab.metadata[0].name

  values = [yamlencode({
    replicaCount = var.replicas
    mensaje      = var.mensaje
  })]

  atomic          = true
  cleanup_on_fail = true
  timeout         = 180

  depends_on = [kubernetes_resource_quota_v1.lab]
}
