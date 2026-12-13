# Todo app: Jenkins CI and GitOps CD on AWS

This repository contains a React frontend, a Node.js/Express backend, and Kubernetes manifests. The AWS workflow in this guide uses Jenkins for continuous integration and image publishing, then a GitOps controller to deploy changes from a separate configuration repository.

## Repository map

- `src/frontend/` — React app. `Dockerfile.release` builds the static site and serves it with unprivileged NGINX on container port `8080`.
- `src/backend/` — Express API. `Dockerfile.release` builds the production image; the API listens on port `3000` and exposes Prometheus metrics at `/metrics`.
- `Jenkinsfile` — checks out this repository, builds both release images, and invokes the ECR publishing script.
- `ci/publish-ecr.sh` — logs in to ECR and publishes the images tagged with the full Git commit SHA. It skips a tag that already exists.
- `backend.yaml`, `frontend.yaml`, `mongodb.yaml`, `ingress.yml` — Kubernetes resources currently in this repository.
- `azure-pipelines.yml` — Azure DevOps pipeline; it is separate from the AWS steps below.

## AWS deployment shape

Use an AWS Kubernetes cluster such as EKS, two ECR repositories, and a GitOps controller ()Argo CD). Jenkins builds and pushes immutable, commit-tagged images. A GitOps configuration repository records the image versions and Kubernetes resources; its controller applies changes to EKS.

```text
App repository ──webhook──> Jenkins ──build/push──> ECR
                                  │                   │
                                  └─ publish commit SHA┘
GitOps repository ──watched by GitOps controller──> EKS
```

## One-time AWS and cluster setup

1. Create or select an AWS account and region. The Jenkins job defaults to `ap-southeast-1` and project name `sd6205-msa`; keep these aligned with your AWS resources.
2. Create ECR repositories named `sd6205-msa/backend` and `sd6205-msa/frontend` in that region. The publishing script expects these exact names based on `PROJECT_NAME`.
3. Provision an EKS cluster and configure `kubectl` access for the GitOps controller. Install a GitOps controller and connect it to the configuration repository that will hold the deployment manifests or Helm/Kustomize configuration.
4. Give EKS worker nodes (or the configured image-pull identity) permission to pull from both ECR repositories. Jenkins publishing permission does not grant image-pull access to the cluster.
5. Set up ingress for the cluster. The checked-in `ingress.yml` expects an NGINX ingress controller and currently routes `/` to the frontend.
6. Prepare MongoDB storage for the cluster. `mongodb.yaml` requests persistent EBS storage using a StorageClass named `mongo-sc`; confirm its provisioner and EBS CSI setup match your EKS version and cluster. Replace the sample MongoDB credentials with managed secrets before deploying.

## Jenkins setup

1. Run Jenkins on a Linux agent with Git, Bash, Docker Engine, AWS CLI v2, and permission to build Docker images. The `Jenkinsfile` uses `sh` steps and Docker CLI, so a Windows-only agent is not suitable.
2. Configure the agent with AWS credentials using an attached IAM role where possible. The role needs to call `sts:GetCallerIdentity`, authenticate to ECR (`ecr:GetAuthorizationToken`), check images (`ecr:BatchGetImage`), and upload image layers/manifests (`ecr:BatchCheckLayerAvailability`, `ecr:InitiateLayerUpload`, `ecr:UploadLayerPart`, `ecr:CompleteLayerUpload`, `ecr:PutImage`) for the two project repositories.
3. Ensure the role's account and the job's `AWS_REGION` match the ECR repositories. The script derives the account ID from the active AWS identity, so no registry URL or AWS access key is committed to the repository.
4. In Jenkins, create a regular Pipeline job using **Pipeline script from SCM**. Select Git, set the repository URL and branch specifier to `*/main`, and set the script path to `Jenkinsfile`. Configure the GitHub webhook (or polling) to start builds. The Jenkinsfile checks `GIT_BRANCH` after checkout and only publishes builds from `main`.
5. Run the job with `AWS_REGION` and `PROJECT_NAME` set to the repository values. A successful build pushes `backend:<full-40-character-commit-SHA>` and `frontend:<full-40-character-commit-SHA>` to ECR. Re-running the same commit safely skips images already present.

## GitOps release flow

After Jenkins publishes both images, update the GitOps repository to use the same commit SHA for both image tags, then let the configured controller reconcile that commit to EKS. This can be a reviewed GitOps change or an automated image-update process. Keep deployment changes in the GitOps repository so the cluster's desired state is auditable and repeatable.

The manifests currently checked into this app repository are not yet wired to the Jenkins ECR output: `backend.yaml` and `frontend.yaml` use `sd6205-msa/<component>:latest`. Before using them for AWS, make the GitOps deployment configuration use the full ECR image URI, for example:

```text
<AWS_ACCOUNT_ID>.dkr.ecr.<AWS_REGION>.amazonaws.com/sd6205-msa/backend:<GIT_COMMIT_SHA>
<AWS_ACCOUNT_ID>.dkr.ecr.<AWS_REGION>.amazonaws.com/sd6205-msa/frontend:<GIT_COMMIT_SHA>
```

Also align the frontend Service `targetPort` with the NGINX container port `8080`; the current `frontend.yaml` targets `3000`. Configure Prometheus in the cluster to scrape the backend service at `/metrics` on port `3000`; the current backend manifest does not include scrape annotations or a `ServiceMonitor`.

## Verify a release

- In Jenkins, confirm the Build and Publish stages succeed and record the commit SHA.
- In ECR, confirm both repositories contain that SHA tag.
- In the GitOps controller, confirm the configuration commit is reconciled and healthy.
- In EKS, check the frontend and backend rollout and pod logs. Confirm ingress serves the frontend, the API can reach MongoDB, and Prometheus can fetch the backend `/metrics` endpoint.

## Local development

See [`src/README.md`](src/README.md), [`src/backend/README.md`](src/backend/README.md), and [`src/frontend/README.md`](src/frontend/README.md) for the app's existing development notes and compose configuration.
