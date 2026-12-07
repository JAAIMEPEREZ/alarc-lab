variable "kubeconfig" {
  description = "Ruta al kubeconfig del clúster k3s"
  type        = string
  default     = "/etc/rancher/k3s/k3s.yaml"
}

variable "namespace" {
  description = "Namespace que gestiona Terraform"
  type        = string
  default     = "lab-tf"
}

variable "replicas" {
  description = "Réplicas de la aplicación"
  type        = number
  default     = 2

  validation {
    condition     = var.replicas >= 1 && var.replicas <= 4
    error_message = "replicas tiene que estar entre 1 y 4."
  }
}

variable "mensaje" {
  description = "Texto que muestra la página"
  type        = string
  default     = "Desplegado con Terraform"
}
