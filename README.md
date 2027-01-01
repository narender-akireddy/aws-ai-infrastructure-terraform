# AWS AI infrastructure in Terraform

This is the AWS side of a small AI portfolio I'm building. Project 1
(`ai-fastapi-docker-k8s`) is a FastAPI inference service packaged for
Kubernetes; this repo (Project 2) is the cluster it would run on, plus
the bits around it — a registry to push the image to, a bucket for model
files, and IAM wiring so pods can read that bucket without holding broad
AWS permissions. Project 3 puts an LLM on GPU nodes with vLLM, which is
why there's a GPU node group here even though it ships turned off.

What `terraform apply` builds:

- A VPC (`10.0.0.0/16`) across 3 AZs, public subnets for load balancers
  and private ones for nodes, with flow logs going to CloudWatch.
- An EKS cluster (Kubernetes 1.30 by default) with two managed node
  groups: a general CPU group (2 × t3.medium) that always runs, and a
  GPU group (g5.xlarge) that only exists if you ask for it.
- IRSA roles so individual pods get narrowly-scoped AWS access through
  their Kubernetes service account.
- An ECR repository (`ai-inference`, scan-on-push) and a versioned,
  private S3 bucket for model artifacts.

```
  kubectl / CI ──► EKS control plane (AWS-managed)
                        │
                   private subnets (3 AZs)
                     general nodes: t3.medium × 2
                     gpu nodes: g5.xlarge (off by default)
                   public subnets: load balancers land here

  pods ──IRSA──► IAM roles ──► S3 model bucket, EBS volumes
  docker push ─► ECR ai-inference
```

## How the code is split up

Three modules and one environment that wires them together.

`modules/vpc` is the network. Subnets get the `kubernetes.io/role/elb`
and cluster tags EKS expects, because load balancer placement silently
breaks without them — that cost me enough debugging time in the past
that the tags are covered by tests. Flow log retention, traffic type,
and aggregation interval are variables (`flow_log_retention_days`,
`flow_log_traffic_type`, `flow_log_max_aggregation_interval`) since
those are the knobs you actually reach for when debugging.

`modules/eks` is the cluster: KMS encryption for secrets (the key's
deletion window is `kms_deletion_window_days`, 7 by default — bump it
to 30 anywhere an accidental destroy would hurt), all five
control-plane log types to CloudWatch, the OIDC provider IRSA needs,
and the two node groups. The cluster and node IAM roles also live here
rather than in the IAM module. That looks odd at first, but the cluster
needs its role before the OIDC provider exists, and IRSA roles need the
OIDC provider — so cluster roles go in `eks`, IRSA roles go in `iam`,
and nothing depends on itself.

`modules/iam` holds the two IRSA roles: one for the EBS CSI driver
(bound to `kube-system/ebs-csi-controller-sa`), and one for the
inference app, which can `GetObject` from the model bucket and
`ListBucket` on it. That's all. If your workload runs under a different
namespace or service account, `ai_inference_namespace` and
`ai_inference_service_account` change what the trust policy accepts.

`environments/dev` is the deployable root. It instantiates the modules,
adds the ECR repo and model bucket, and creates the EBS CSI addon —
the addon lives here because it consumes an IRSA role, and the role
needs the cluster's OIDC provider first. Order ends up cluster → OIDC →
role → addon, which reads fine once you see it.

`examples/ai-inference/ai-inference.yaml` is Project 1's service as a
workload: namespace, IRSA-annotated service account, deployment, and an
NLB service. Two placeholders to fill from Terraform outputs before
applying.

## Running it

You need Terraform ≥ 1.5, AWS credentials (`aws configure`), and
kubectl. Then:

```bash
cd environments/dev
cp terraform.tfvars.example terraform.tfvars
terraform init
terraform plan
terraform apply    # cluster + node group takes roughly 15–20 minutes
```

The tfvars file only has three lines because everything has a default.
The variables you're most likely to touch:

- `region` (default `us-east-1`) and `cluster_name` (default
  `ai-platform-dev`; subnet tags derive from it, so changing it after
  the fact means recreating subnets)
- `cluster_version` (default `1.30`)
- `enable_gpu_node_group` — flip to `true` when you want GPU nodes
- `ecr_keep_image_count` (default 10) and `ecr_image_tag_mutability`
  (default `MUTABLE`; switch to `IMMUTABLE` once CI tags images by SHA)
- `model_noncurrent_version_expiration_days` (default 90) — how long
  superseded model files stay recoverable in S3 before expiring

After apply, point kubectl at the cluster and deploy the example:

```bash
$(terraform output -raw kubeconfig_command)
kubectl get nodes

# push the Project 1 image
aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $(terraform output -raw ecr_repository_url | cut -d/ -f1)
docker build -t $(terraform output -raw ecr_repository_url):latest ../ai-fastapi-docker-k8s
docker push $(terraform output -raw ecr_repository_url):latest

# fill <ECR_REPOSITORY_URL> and <AI_INFERENCE_ROLE_ARN> in the example
# from terraform outputs, then:
kubectl apply -f ../../examples/ai-inference/ai-inference.yaml
kubectl -n ai get svc ai-inference   # NLB hostname takes a minute or so
```

State is local by default. There's a commented-out S3 backend stub in
`environments/dev/versions.tf` — create the bucket and DynamoDB lock
table, uncomment, `terraform init -migrate-state` — worth doing before
anyone else touches this.

## Decisions worth knowing

**GPU nodes are opt-in and tainted.** A g5.xlarge running around the
clock is roughly $730/month, which would be most of the bill for a
cluster that mostly serves CPU traffic. So `enable_gpu_node_group`
defaults to false, its `gpu_min_size` defaults to 0 so it can scale
back to zero between jobs (set 1 in the module call to keep a warm
node), and when the group is on it carries a
`nvidia.com/gpu=true:NoSchedule` taint. Only pods that tolerate the
taint and request a GPU land there. GPU nodes also get a 100 GiB disk
instead of 20, because serving images and model caches are not small.

**Pods don't share node permissions.** The old shortcut is giving the
node role S3 access and letting every pod inherit it. Here the
inference pods assume their own role via IRSA and can read the model
bucket, nothing else. If a pod gets compromised, the blast radius is
one bucket's read access.

**One NAT gateway.** The dev environment hardcodes
`single_nat_gateway = true`. One gateway is ~$33/month; one per AZ
triples that for resilience a dev cluster doesn't need. For anything
real, set it to false in `environments/dev/main.tf` — a single NAT is
also a single point of failure for image pulls and AWS API calls from
private subnets.

**The API endpoint is public by default.** `endpoint_public_access`
defaults to true with `0.0.0.0/0` allowed, which is convenient when
you're running kubectl from a laptop and wrong for anything serious.
Restrict `public_access_cidrs` or turn public access off before this
holds real workloads.

## Cost, roughly

In us-east-1 with the GPU group off: EKS control plane ~$73/month, two
t3.medium nodes ~$60, one NAT gateway ~$33 plus traffic, and a few
dollars for KMS, logs, ECR, and S3. Call it ~$170/month while it's up.
Turn the GPU group on and add ~$730/month per g5.xlarge — remember to
turn it back off. `terraform destroy` when you're done experimenting;
there's no reason to pay for an idle cluster.

## Tests

The module tests run against mocked providers, so no AWS account
needed:

```bash
make test       # 52 tests: VPC (15), EKS (19), IAM (8), dev env (10)
make validate   # init -backend=false + validate
make fmt        # terraform fmt -recursive
```

They pin the things that are easy to break quietly: subnet counts and
CIDR layout, the EKS discovery tags, the GPU taint and disk sizes, the
IRSA trust subjects, the S3 policy staying read-only, the ECR lifecycle
count. The variable validations get the same treatment — a VPC CIDR
that leaves no room for subnets, node-group sizes out of order
(min > desired), or an OIDC issuer URL with a trailing slash (which
would quietly break every IRSA trust condition) fail at plan time
instead of halfway through an apply, and the tests keep it that way. CI (`.github/workflows/terraform.yml`) runs fmt-check, validate,
and the tests on every push.

## Where it stands

Honest status: I've validated this locally and the mocked-provider
tests pass, but I have not applied it against a real AWS account yet.
The first real `terraform apply` is still the true test — expect the
usual first-run friction (instance-type quotas in your region are the
classic one). If you run it and hit something, that's genuinely useful
to know.

A few things I'd change before calling any of this production: remote
state with locking (stub is there, not switched on), per-AZ NAT
gateways, a restricted API endpoint, and probably splitting the single
dev environment into dev/prod roots once the defaults start diverging.

## If something breaks

- **Node group creation fails** — usually a service quota for the
  instance type in that region. Request an increase or pick another
  type.
- **Nodes never join** — check the node role policy attachments, then
  whether private subnets actually have a NAT route. Flow logs are the
  fastest way to see dropped traffic.
- **LoadBalancer service stuck `<pending>`** — subnet tags. Public
  subnets need `kubernetes.io/role/elb=1` and the cluster tag has to
  match the cluster name exactly.
- **Pods can't read the model bucket** — the service account annotation
  `eks.amazonaws.com/role-arn` must equal
  `terraform output ai_inference_role_arn`, and the namespace/SA pair
  must match what the IRSA trust expects (`ai/ai-inference` by
  default).
- **GPU pods stuck `Pending`** — the GPU group is off, or the pod is
  missing the `nvidia.com/gpu` toleration and resource request.

## Next

Project 3 (`gpu-llm-inference-vllm`) serves an LLM on the GPU node
group with vLLM. That's what the taint, the bigger disk, and the
`enable_gpu_node_group` switch are there for.
