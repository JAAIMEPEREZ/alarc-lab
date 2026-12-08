# Live demo (about 10 minutes)

The lab runs on demand, so it is started before the session and stopped afterwards. Every command below runs on alarc unless it says otherwise.

## Before the session

```bash
sudo scripts/lab.sh start     # k3s, node Ready, Jenkins rolled out
sudo scripts/lab.sh status    # pods and memory used by the lab
```

From the laptop, open a tunnel and forward Jenkins:

```bash
ssh -L 8080:127.0.0.1:8080 <user>@<host>   # on the laptop
sudo scripts/lab.sh jenkins                # on alarc, keeps the port-forward open
```

Jenkins is then on http://127.0.0.1:8080.

## 1. The pipeline (3 minutes)

- Open the job and run it. Show the stages: lint, render, deploy with `--rollback-on-failure`, verify.
- Open the console log: the agent is an ephemeral pod from `alpine/helm`, running with the `deployer` ServiceAccount.
- Show what it left behind:

```bash
helm history estado -n lab-helm
kubectl -n lab-helm get pods
```

## 2. Least privilege (1 minute)

```bash
kubectl auth can-i create deployments -n lab-helm --as=system:serviceaccount:jenkins:deployer   # yes
kubectl auth can-i create deployments -n default --as=system:serviceaccount:jenkins:deployer    # no
```

The pipeline can only deploy to its own namespace, and it needs `secrets` there because Helm keeps each release's state in them.

## 3. Rollback (1 minute)

```bash
helm rollback estado <revision> -n lab-helm --wait
kubectl -n lab-helm get deployment estado -o jsonpath='{.spec.template.metadata.annotations.checksum\/config}'
```

The `checksum/config` annotation ties the pods to the ConfigMap, so a change in the page rolls the pods and a rollback brings the previous content back.

## 4. Drift with Terraform (2 minutes)

```bash
cd terraform
kubectl -n lab-tf patch resourcequota cuota --type merge -p '{"spec":{"hard":{"pods":"20"}}}'
terraform plan     # ~ "pods" = "20" -> "10"
terraform apply    # back to what the code says
```

## 5. Host configuration with Ansible (1 minute)

```bash
cd ansible
ansible-playbook site.yml --check --diff   # changed=0 on a host that is already configured
```

## 6. The same flow in CI (2 minutes)

Open the latest run of the CI workflow on GitHub: the same deploys, the Terraform drift check and the Jenkins pipeline run on a throwaway kind cluster for every push, so the repository proves itself without alarc.

## After the session

```bash
sudo scripts/lab.sh stop
```

## Questions worth having an answer for

- **Why no Traefik or ServiceLB?** alarc already runs Nginx on 80 and 443; nothing in the lab is published.
- **Why is Jenkins capped at 1 GB of heap?** It shares 11 GiB of RAM with production services. For the same reason the lab is not left running.
- **What would change in production?** Remote Terraform state with locking, the chart hardened for the restricted Pod Security profile, images pinned by digest, and Jenkins agents with their own node pool.
