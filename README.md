# alarc-lab

[![CI](https://github.com/JAAIMEPEREZ/alarc-lab/actions/workflows/ci.yml/badge.svg)](https://github.com/JAAIMEPEREZ/alarc-lab/actions/workflows/ci.yml)

DevOps lab on alarc, my home server (Ubuntu 24.04, 4 cores, 11 GiB of RAM), which also runs other services in Docker. A small web app is deployed on k3s in three ways: plain manifests, my own Helm chart through a Jenkins pipeline, and Terraform. Ansible prepares the host the cluster runs on.

| Component | Version | Where |
|---|---|---|
| k3s, single node, Traefik and ServiceLB disabled | v1.37.3+k3s1 | `k8s/` |
| Helm | 4.3 | `helm/` |
| Jenkins in k3s, official chart and Kubernetes plugin | 2.580.3 | `jenkins/`, `Jenkinsfile` |
| Ansible | core 2.21 | `ansible/` |
| Terraform with the kubernetes 3.6 and helm 3.3 providers | 1.17 | `terraform/` |
| CI: GitHub Actions on throwaway kind clusters | kind 0.33 | `.github/workflows/`, `ci/` |

```mermaid
flowchart LR
  gh["GitHub: alarc-lab"]
  subgraph alarc["alarc · Ubuntu 24.04"]
    an["Ansible: base role"] --> so["Packages, sysctl, ufw, services"]
    tf["Terraform"]
    ku["kubectl apply"]
    subgraph k3s["k3s"]
      jk["Jenkins · ns jenkins"]
      ag["Ephemeral agent pod · SA deployer"]
      lh["ns lab-helm · release estado"]
      lt["ns lab-tf · quota, Pod Security, release estado"]
      lb["ns lab · manifests"]
    end
  end
  gh -->|checkout| jk
  jk --> ag
  ag -->|helm upgrade| lh
  tf --> lt
  ku --> lb
```

## k8s: manifests

```bash
curl -sfL https://get.k3s.io | sh -s - --disable=traefik --disable=servicelb
kubectl apply -f k8s/estado/
```

Namespace, a ConfigMap with the page, a two-replica Deployment and a ClusterIP Service. The image is `nginx-unprivileged`: the pod runs as non-root (`runAsNonRoot`), with readiness and liveness probes and CPU and memory requests and limits.

## helm: chart

The same deployment packaged as a chart. The Deployment carries a `checksum/config` annotation with the hash of the ConfigMap, so a configuration change triggers a rolling update. The release has been upgraded with `helm upgrade` and taken back to an earlier revision with `helm rollback`.

```bash
helm upgrade --install estado helm/estado -n lab-helm --create-namespace
helm history estado -n lab-helm
helm rollback estado 1 -n lab-helm
```

## jenkins and Jenkinsfile: CI/CD

Jenkins is installed from its official chart, with limits and a heap size (`-Xmx1g`) sized for a machine it shares with other services. It is not exposed: the Service is ClusterIP and I reach it with `kubectl port-forward` over an SSH tunnel.

The pipeline is declarative and runs on an ephemeral agent pod that the Kubernetes plugin creates from the `alpine/helm` image. Stages: `helm lint`, `helm template`, `helm upgrade --install --rollback-on-failure` (the Helm 4 replacement for `--atomic`), and a check with `helm status` and `helm history`.

The agent uses the `deployer` ServiceAccount, whose Role only grants permissions in `lab-helm`. It includes `secrets` because Helm stores each release's state in them.

```bash
kubectl apply -f jenkins/rbac-deployer.yaml
kubectl auth can-i create deployments -n lab-helm --as=system:serviceaccount:jenkins:deployer   # yes
kubectl auth can-i create deployments -n default --as=system:serviceaccount:jenkins:deployer    # no
```

## ansible: host configuration

The `base` role installs packages, sets the time zone, raises the inotify limits k3s needs, allows the cluster's pod and service networks through ufw, and makes sure fail2ban and unattended-upgrades are running and enabled at boot. k3s only starts with the server when `base_k3s_encendido` is true, and the node is then checked to be `Ready` (see [Running on demand](#running-on-demand)). It is idempotent: after it has been applied, a second run ends with `changed=0`.

```bash
cd ansible
ansible-playbook site.yml --check --diff   # dry run
ansible-playbook site.yml
```

## terraform: infrastructure as code

With the Kubernetes and Helm providers it creates the `lab-tf` namespace with Pod Security Admission labels (it enforces the baseline profile and warns about anything that would fail restricted), a ResourceQuota, and the chart's release in atomic mode, with values passed through `yamlencode`. State is local and kept out of the repository.

```bash
cd terraform
terraform init && terraform validate
terraform plan -out=lab.tfplan
terraform apply lab.tfplan
```

Drift test: a manual change to the quota appears in the next plan, and `apply` puts back the value from the code.

```bash
kubectl -n lab-tf patch resourcequota cuota --type merge -p '{"spec":{"hard":{"pods":"20"}}}'
terraform plan   # ~ "pods" = "20" -> "10"
```

## CI: every push, on a throwaway cluster

[`.github/workflows/ci.yml`](.github/workflows/ci.yml) proves the repository works without alarc being up. Three jobs run on GitHub-hosted runners:

- **Lint and validate:** `helm lint` and `helm template`, every manifest validated by kubeconform against the Kubernetes schemas, `terraform fmt -check` and `terraform validate`, `ansible-lint` with the production profile, and `shellcheck`.
- **Deploy on kind:** the plain manifests, then a Helm install, upgrade and rollback with a smoke test on the served page after each step (the `checksum/config` annotation must change with the ConfigMap and come back on rollback), the `deployer` RBAC checks, and Terraform apply followed by a drift test: a manual change to the quota must make `terraform plan -detailed-exitcode` exit 2, and `apply` must undo it.
- **Jenkins end to end:** Jenkins 2.580.3 from the official chart with [`jenkins/values.yaml`](jenkins/values.yaml). The job is created as code ([JCasC and Job DSL](ci/jenkins-ci-values.yaml)) and builds the exact commit under test from the `Jenkinsfile`, on an ephemeral agent pod with the `deployer` ServiceAccount. Screenshots of the build and of the deployed page are kept as an artifact.

Tool versions are pinned in the workflow and match the ones on alarc.

### From the CI run

The Jenkins job created as code runs the `Jenkinsfile` on an ephemeral agent pod, deploys the chart and verifies it (screenshots taken by CI on the kind cluster):

![Jenkins stage graph: Checkout SCM, Lint, Render, Deploy and Verify, all passed, with the helm history output of the Verify stage](docs/img/jenkins-stages.png)

| End of the console log | Page deployed by the build |
|---|---|
| ![Console log ending with the two estado pods Running and Finished: SUCCESS](docs/img/jenkins-console.png) | ![The deployed page: alarc · k3s, Desplegado por Jenkins en el build 1, Chart 0.1.0 · revisión 1](docs/img/estado-page.png) |

The deploy job on the same run (columns trimmed):

```text
$ helm history estado -n lab-helm
REVISION  STATUS      DESCRIPTION
1         superseded  Install complete
2         superseded  Upgrade complete
3         deployed    Rollback to 1

$ kubectl -n lab-tf patch resourcequota cuota --type merge -p '{"spec":{"hard":{"pods":"20"}}}'
$ terraform plan -detailed-exitcode     # exit code 2: drift
              ~ "pods"            = "20" -> "10"
Plan: 0 to add, 1 to change, 0 to destroy.
$ terraform apply -auto-approve && terraform plan -detailed-exitcode
No changes. Your infrastructure matches the configuration.
```

## Running on demand

alarc also runs production services in 11 GiB of RAM, so k3s and Jenkins are only up for a working or demo session. [`scripts/lab.sh`](scripts/lab.sh) wraps it:

```bash
sudo scripts/lab.sh start     # k3s, node Ready, Jenkins rolled out
sudo scripts/lab.sh status    # pods and memory used by the lab
sudo scripts/lab.sh jenkins   # port-forward to 127.0.0.1:8080
sudo scripts/lab.sh stop      # stops k3s and every container it runs
```

`systemctl stop k3s` alone leaves the containers running (on purpose, for upgrades), so `stop` also runs `k3s-killall.sh`, which keeps the cluster data. The walkthrough I use for a live demo is in [docs/demo.md](docs/demo.md).

## Design decisions

- No Traefik or ServiceLB, because the server already has Nginx on ports 80 and 443.
- The firewall exposes neither the Kubernetes API nor Jenkins.
- Least privilege in CI/CD: the pipeline cannot touch anything outside `lab-helm`.
- Pinned versions: the Helm image in the pipeline, provider ranges in Terraform, `.terraform.lock.hcl` committed, and every tool and action in CI.
- The lab is not left running on a host it shares with production: it starts on demand, and CI is what proves it works on every push.

## Next steps

- Harden the chart for the restricted profile (`allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `seccompProfile: RuntimeDefault` and a read-only root filesystem) and switch `lab-tf` to `enforce: restricted`.
- Remote Terraform state with locking.
- A `terraform plan` stage in the pipeline.
- Metrics with Prometheus and Grafana.

Names and messages inside the manifests, the chart and the Ansible role are in Spanish; CI and scripts are in English.
