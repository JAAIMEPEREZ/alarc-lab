# alarc-lab

Laboratorio DevOps en alarc, mi servidor de casa: Ubuntu 24.04, 4 núcleos y 11 GiB de RAM, compartido con otros servicios en Docker. Una misma aplicación web sencilla se despliega en k3s de tres formas: con manifiestos, con un chart de Helm propio desde un pipeline de Jenkins y con Terraform. Ansible prepara el sistema que necesita el clúster.

| Pieza | Versión | Dónde |
|---|---|---|
| k3s, un nodo, sin Traefik ni ServiceLB | v1.37.3+k3s1 | `k8s/` |
| Helm | 4.3 | `helm/` |
| Jenkins en k3s, chart oficial y plugin de Kubernetes | 2.580.3 | `jenkins/`, `Jenkinsfile` |
| Ansible | core 2.21 | `ansible/` |
| Terraform con los providers kubernetes 3.6 y helm 3.3 | 1.17 | `terraform/` |

```mermaid
flowchart LR
  gh["GitHub: alarc-lab"]
  subgraph alarc["alarc · Ubuntu 24.04"]
    an["Ansible: rol base"] --> so["Paquetes, sysctl, ufw y servicios"]
    tf["Terraform"]
    ku["kubectl apply"]
    subgraph k3s["k3s"]
      jk["Jenkins · ns jenkins"]
      ag["Pod agente efímero · SA deployer"]
      lh["ns lab-helm · release estado"]
      lt["ns lab-tf · cuota, Pod Security y release estado"]
      lb["ns lab · manifiestos"]
    end
  end
  gh -->|checkout| jk
  jk --> ag
  ag -->|helm upgrade| lh
  tf --> lt
  ku --> lb
```

## k8s: manifiestos

```bash
curl -sfL https://get.k3s.io | sh -s - --disable=traefik --disable=servicelb
kubectl apply -f k8s/estado/
```

Namespace, ConfigMap con la página, Deployment de dos réplicas y Service ClusterIP. La imagen es `nginx-unprivileged`: el pod corre sin root (`runAsNonRoot`), con sondas de readiness y liveness y con requests y limits de CPU y memoria.

## helm: chart propio

El mismo despliegue empaquetado como chart. El Deployment lleva la anotación `checksum/config` con el hash del ConfigMap, así que cambiar la configuración provoca un rolling update de los pods. El release se ha actualizado con `helm upgrade` y devuelto a una revisión anterior con `helm rollback`.

```bash
helm upgrade --install estado helm/estado -n lab-helm --create-namespace
helm history estado -n lab-helm
helm rollback estado 1 -n lab-helm
```

## jenkins y Jenkinsfile: CI/CD

Jenkins se instala con su chart oficial, con limits y heap ajustados (`-Xmx1g`) porque comparte la máquina con otros servicios. No está expuesto: el Service es ClusterIP y entro con `kubectl port-forward` a través de un túnel SSH.

El pipeline es declarativo y se ejecuta en un pod agente efímero que crea el plugin de Kubernetes con la imagen `alpine/helm`. Etapas: `helm lint`, `helm template`, `helm upgrade --install --rollback-on-failure` (en Helm 4 sustituye a `--atomic`) y comprobación con `helm status` y `helm history`.

El agente usa la ServiceAccount `deployer`, cuyo Role solo da permisos en `lab-helm`. Incluye `secrets` porque Helm guarda en ellos el estado de cada release.

```bash
kubectl apply -f jenkins/rbac-deployer.yaml
kubectl auth can-i create deployments -n lab-helm --as=system:serviceaccount:jenkins:deployer   # yes
kubectl auth can-i create deployments -n default --as=system:serviceaccount:jenkins:deployer    # no
```

## ansible: configuración del servidor

El rol `base` instala paquetes, fija la zona horaria, sube los límites de inotify que pide k3s, permite en ufw las redes de pods y servicios del clúster, se asegura de que k3s, fail2ban y unattended-upgrades estén activos y arranquen con el sistema, y comprueba que el nodo esté `Ready`. Es idempotente: después de aplicarlo, la segunda ejecución termina con `changed=0`.

```bash
cd ansible
ansible-playbook site.yml --check --diff   # simulación
ansible-playbook site.yml
```

## terraform: infraestructura como código

Con los providers de Kubernetes y Helm crea el namespace `lab-tf` con etiquetas de Pod Security Admission (exige el perfil baseline y avisa de lo que no cumpliría restricted), una ResourceQuota y el release del chart en modo atómico, con los valores pasados con `yamlencode`. El estado es local y queda fuera del repositorio.

```bash
cd terraform
terraform init && terraform validate
terraform plan -out=lab.tfplan
terraform apply lab.tfplan
```

Prueba de drift: un cambio hecho a mano en la cuota aparece en el siguiente plan, y `apply` lo devuelve al valor del código.

```bash
kubectl -n lab-tf patch resourcequota cuota --type merge -p '{"spec":{"hard":{"pods":"20"}}}'
terraform plan   # ~ "pods" = "20" -> "10"
```

## Decisiones

- Sin Traefik ni ServiceLB, porque el servidor ya tiene un nginx en los puertos 80 y 443.
- El cortafuegos no abre ni la API de Kubernetes ni Jenkins.
- Mínimo privilegio en CI/CD: el pipeline no puede tocar nada fuera de `lab-helm`.
- Versiones fijadas: imagen de Helm en el pipeline, rangos de providers en Terraform y `.terraform.lock.hcl` en el repositorio.

## Siguientes pasos

- Endurecer el chart para el perfil restricted (`allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault` y sistema de ficheros de solo lectura) y pasar `lab-tf` a `enforce: restricted`.
- Estado remoto de Terraform con bloqueo.
- Etapa de `terraform plan` en el pipeline.
- Métricas con Prometheus y Grafana.
