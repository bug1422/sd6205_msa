pipeline {
    agent any

    options {
        skipDefaultCheckout()
        disableConcurrentBuilds()
        timeout(time: 45, unit: 'MINUTES')
    }

    triggers {
        githubPush()
    }

    environment {
        AWS_REGION = 'ap-southeast-1'
        PROJECT_NAME = 'sd6205-msa'
        OPS_REPOSITORY = 'https://github.com/bug1422/sd6205_aws_infrastructure.git'
        OPS_BRANCH = 'main'
    }

    stages {
        stage('Checkout') {
            steps {
                script {
                    env.CHECKED_OUT_GIT_BRANCH = checkout(scm).GIT_BRANCH ?: env.GIT_BRANCH ?: ''
                    echo "Git checkout branch: ${env.CHECKED_OUT_GIT_BRANCH ?: 'unavailable'}"
                }
                script {
                    env.IMAGE_TAG = sh(script: 'git rev-parse HEAD', returnStdout: true).trim()
                    if (!(env.IMAGE_TAG ==~ /[0-9a-f]{40}/)) {
                        error('Checkout did not resolve to a full Git commit SHA.')
                    }
                    def sourceBranch = (env.CHECKED_OUT_GIT_BRANCH.trim()
                        .replaceFirst(/^refs\/heads\//, '')
                        .replaceFirst(/^refs\/remotes\/origin\//, '')
                        .replaceFirst(/^origin\//, ''))
                    if (sourceBranch != 'main') {
                        error("Publishing is restricted to main; received '${sourceBranch ?: 'unknown'}'.")
                    }
                }
            }
        }

        stage('Test') {
            steps {
                sh '''
                    set -eu
                    cd src/frontend
                    npm ci
                    CI=true npm test -- --watchAll=false --runInBand

                    cd ../backend
                    npm ci
                    npm run lint --if-present
                '''
            }
        }

        stage('Build images') {
            steps {
                sh '''
                    set -eu
                    docker build -f src/frontend/Dockerfile.release \
                      -t "todo-frontend:$IMAGE_TAG" src/frontend
                    docker build -f src/backend/Dockerfile.release \
                      -t "todo-backend:$IMAGE_TAG" src/backend
                '''
            }
        }

        stage('Publish to ECR') {
            steps {
                // The Jenkins agent's IAM role (IRSA/Pod Identity when on EKS) is used by AWS CLI.
                sh 'bash ci/publish-ecr.sh'
            }
        }

        stage('Update GitOps repository') {
            steps {
                dir('todo-ops') {
                    deleteDir()
                    git branch: env.OPS_BRANCH,
                        credentialsId: 'sd6205-ops-github',
                        url: env.OPS_REPOSITORY

                    withCredentials([gitUsernamePassword(credentialsId: 'sd6205-ops-github', gitToolName: 'Default')]) {
                      withEnv(["IMAGE_TAG=$IMAGE_TAG", "AWS_REGION=$AWS_REGION", "PROJECT_NAME=$PROJECT_NAME"]) {
                        sh '''
                            set -eu
                            account=$(aws sts get-caller-identity --region "$AWS_REGION" --query Account --output text)
                            registry="$account.dkr.ecr.$AWS_REGION.amazonaws.com"
                            kustomization=kubernetes/eks/kustomization.yaml

                            test -s "$kustomization" || {
                              echo "Missing or empty $kustomization in the GitOps repository." >&2
                              exit 1
                            }
                            command -v kustomize >/dev/null || {
                              echo 'The Jenkins agent must have kustomize installed.' >&2
                              exit 1
                            }

                            temp_dir=$(mktemp -d)
                            trap 'rm -rf "$temp_dir"' EXIT
                            kustomize build kubernetes/eks > "$temp_dir/before.yaml"
                            grep -Eq 'kind: Deployment' "$temp_dir/before.yaml" || {
                              echo 'The GitOps Kustomize build contains no Deployment resources.' >&2
                              exit 1
                            }
                            grep -q 'image: .*sd6205-msa/frontend' "$temp_dir/before.yaml" || {
                              echo 'GitOps Deployment image sd6205-msa/frontend was not found.' >&2
                              exit 1
                            }
                            grep -q 'image: .*sd6205-msa/backend' "$temp_dir/before.yaml" || {
                              echo 'GitOps Deployment image sd6205-msa/backend was not found.' >&2
                              exit 1
                            }

                            (
                              cd kubernetes/eks
                              kustomize edit set image \
                                "sd6205-msa/frontend=$registry/$PROJECT_NAME/frontend:$IMAGE_TAG" \
                                "sd6205-msa/backend=$registry/$PROJECT_NAME/backend:$IMAGE_TAG"
                            )
                            kustomize build kubernetes/eks > "$temp_dir/after.yaml"
                            grep -q "$registry/$PROJECT_NAME/frontend:$IMAGE_TAG" "$temp_dir/after.yaml"
                            grep -q "$registry/$PROJECT_NAME/backend:$IMAGE_TAG" "$temp_dir/after.yaml"

                            if git diff --quiet -- "$kustomization"; then
                              echo "GitOps already references image tag $IMAGE_TAG; no commit needed."
                              exit 0
                            fi

                            git config user.name 'Jenkins CI'
                            git config user.email 'jenkins-ci@users.noreply.github.com'
                            git add "$kustomization"
                            git commit -m "Deploy todo app $IMAGE_TAG"
                            git push origin "HEAD:$OPS_BRANCH"
                        '''
                      }
                    }
                }
            }
        }
    }

    post {
        always {
            deleteDir()
        }
    }
}
