// Jenkinsfile - Build -> Trivy scan -> Push to ECR -> Deploy to EKS (with automatic rollback)
// Runs on the Jenkins EC2 instance. AWS access comes from the LabRole instance profile (no keys).
pipeline {
  agent any

  options {
    timeout(time: 30, unit: 'MINUTES')
    disableConcurrentBuilds()
    buildDiscarder(logRotator(numToKeepStr: '10'))
  }

  triggers { githubPush() }   // fired by the GitHub webhook

  parameters {
    booleanParam(name: 'FAIL_ON_CRITICAL', defaultValue: false,
                 description: 'Block the pipeline if Trivy finds CRITICAL vulnerabilities')
  }

  environment {
    AWS_REGION         = 'us-east-1'
    AWS_DEFAULT_REGION = 'us-east-1'
    CLUSTER            = 'eks-shopops'
    NAMESPACE          = 'retail'
    DEPLOYMENT         = 'ui'
    ECR_REPO_NAME      = 'retail-ui'
  }

  stages {
    stage('Init') {
      steps {
        script {
          env.AWS_ACCOUNT = sh(script: 'aws sts get-caller-identity --query Account --output text', returnStdout: true).trim()
          env.REGISTRY    = "${env.AWS_ACCOUNT}.dkr.ecr.${env.AWS_REGION}.amazonaws.com"
          env.IMAGE       = "${env.REGISTRY}/${env.ECR_REPO_NAME}:${env.BUILD_NUMBER}"
        }
        sh 'aws sts get-caller-identity'   // proves the instance profile works
        echo "Image to build: ${env.IMAGE}"
      }
    }

    stage('Build Docker Image') {
      steps { sh 'docker build -t $IMAGE src/ui' }
    }

    stage('Trivy Security Scan') {
      steps {
        // Report only (exit code 0): the findings are archived but do not block the demo
        sh 'trivy image --no-progress --scanners vuln --severity HIGH,CRITICAL --exit-code 0 -o trivy-report.txt $IMAGE'
        sh 'cat trivy-report.txt | head -80'
        script {
          if (params.FAIL_ON_CRITICAL) {
            // Gate: non-zero exit code fails the build before anything is pushed
            sh 'trivy image --no-progress --scanners vuln --severity CRITICAL --exit-code 1 $IMAGE'
          }
        }
      }
      post { always { archiveArtifacts artifacts: 'trivy-report.txt', allowEmptyArchive: true } }
    }

    stage('Push to Amazon ECR') {
      steps {
        sh '''
          aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY
          docker push $IMAGE
        '''
      }
    }

    stage('Deploy to Amazon EKS') {
      steps {
        sh '''
          aws eks update-kubeconfig --name $CLUSTER --region $AWS_REGION
          kubectl set image deployment/$DEPLOYMENT "*=$IMAGE" -n $NAMESPACE
          kubectl rollout status deployment/$DEPLOYMENT -n $NAMESPACE --timeout=180s
        '''
      }
    }
  }

  post {
    failure {
      // If the new version never became ready, return to the previous ReplicaSet
      sh 'kubectl rollout undo deployment/$DEPLOYMENT -n $NAMESPACE || true'
    }
    always {
      sh 'docker rmi $IMAGE || true; docker image prune -f || true'
      deleteDir()
    }
  }
}
