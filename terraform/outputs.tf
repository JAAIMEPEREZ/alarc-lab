output "namespace" {
  description = "Namespace creado por Terraform"
  value       = kubernetes_namespace_v1.lab.metadata[0].name
}

output "estado_release" {
  description = "Estado del release de Helm"
  value       = helm_release.estado.status
}
