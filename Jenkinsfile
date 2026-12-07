pipeline {
  agent {
    kubernetes {
      defaultContainer 'helm'
      yaml '''
apiVersion: v1
kind: Pod
spec:
  serviceAccountName: deployer
  containers:
    - name: helm
      image: alpine/helm:4.3.2
      command: ["cat"]
      tty: true
'''
    }
  }
  stages {
    stage('Lint') {
      steps {
        sh 'helm lint helm/estado'
      }
    }
    stage('Render') {
      steps {
        sh 'helm template estado helm/estado --namespace lab-helm > /dev/null'
      }
    }
    stage('Deploy') {
      steps {
        sh 'helm upgrade --install estado helm/estado --namespace lab-helm --set-string mensaje="Desplegado por Jenkins en el build $BUILD_NUMBER" --rollback-on-failure --timeout 3m'
      }
    }
    stage('Verify') {
      steps {
        sh 'helm status estado --namespace lab-helm'
        sh 'helm history estado --namespace lab-helm --max 5'
      }
    }
  }
}
