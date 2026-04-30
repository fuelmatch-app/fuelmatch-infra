# fuelmatch-infra ☁️

Infraestrutura do FuelMatch — provisionamento AWS, configuração de CI/CD e scripts de operação.

---

## Stack

| Tecnologia | Uso |
|---|---|
| AWS EC2 | Servidor de aplicação (API) |
| AWS RDS | PostgreSQL gerenciado |
| AWS S3 + CloudFront | Assets estáticos e uploads |
| AWS ElastiCache | Redis gerenciado |
| AWS SES | Envio de e-mails transacionais |
| AWS CloudWatch | Logs e monitoramento |
| Terraform | Infraestrutura como código (IaC) |
| GitHub Actions | CI/CD automatizado |
| Docker | Containerização da API |

---

## Estrutura do repositório

```
fuelmatch-infra/
├── terraform/
│   ├── main.tf               # Provider AWS + backend S3
│   ├── variables.tf          # Variáveis configuráveis
│   ├── outputs.tf            # IPs, endpoints, ARNs gerados
│   │
│   ├── modules/
│   │   ├── ec2/              # Instância de aplicação
│   │   │   ├── main.tf
│   │   │   ├── variables.tf
│   │   │   └── outputs.tf
│   │   │
│   │   ├── rds/              # PostgreSQL gerenciado
│   │   │   ├── main.tf
│   │   │   ├── variables.tf
│   │   │   └── outputs.tf
│   │   │
│   │   ├── s3/               # Buckets + CloudFront
│   │   │   ├── main.tf
│   │   │   └── outputs.tf
│   │   │
│   │   ├── elasticache/      # Redis
│   │   │   ├── main.tf
│   │   │   └── outputs.tf
│   │   │
│   │   └── networking/       # VPC, subnets, security groups
│   │       ├── main.tf
│   │       └── outputs.tf
│   │
│   └── environments/
│       ├── staging.tfvars
│       └── production.tfvars
│
├── github-actions/           # Workflows CI/CD (espelhados dos repos)
│   ├── ci.yml                # Template de CI para todos os repos
│   └── deploy-api.yml        # Deploy da API no EC2
│
├── docker/
│   ├── Dockerfile.api        # Dockerfile de produção da API
│   └── docker-compose.prod.yml
│
├── scripts/
│   ├── setup-ec2.sh          # User data script para nova instância
│   ├── deploy.sh             # Deploy manual de emergência
│   ├── backup-db.sh          # Backup manual do RDS
│   └── rollback.sh           # Rollback para versão anterior
│
└── docs/
    ├── runbook.md            # O que fazer em cada tipo de incidente
    ├── costs.md              # Estimativa e controle de custos
    └── architecture.md       # Diagrama e decisões de arquitetura
```

---

## Arquitetura AWS

```
                        Internet
                           │
                    [Route 53 DNS]
                     fuelmatch.app
                           │
               ┌───────────┴──────────┐
               ▼                      ▼
        [CloudFront]            [CloudFront]
         assets CDN              app CDN (Vercel)
               │
               ▼
            [S3 Bucket]
         fuelmatch-prod-assets
         (fotos, uploads)


    api.fuelmatch.app
           │
    [Application Load Balancer]  ← (futura escala)
           │
    ┌──────▼──────┐
    │   EC2       │  t3.small · sa-east-1
    │  (Docker)   │  NestJS API container
    └──────┬──────┘
           │
    ┌──────┼──────────────┐
    ▼      ▼              ▼
  [RDS]  [ElastiCache]  [SES]
  PG 16   Redis 7       Email
  t3.micro cache.t3.micro
```

---

## Provisionamento com Terraform

### Pré-requisitos

```bash
# Instalar Terraform
brew install terraform   # macOS
# ou baixar em: https://developer.hashicorp.com/terraform/downloads

# Configurar AWS CLI
aws configure
# AWS Access Key ID: <sua key>
# AWS Secret Access Key: <seu secret>
# Default region: sa-east-1
# Default output format: json
```

### Primeiro setup (estado remoto)

```bash
# Criar bucket S3 para armazenar o estado do Terraform
aws s3 mb s3://fuelmatch-terraform-state --region sa-east-1
aws s3api put-bucket-versioning \
  --bucket fuelmatch-terraform-state \
  --versioning-configuration Status=Enabled
```

### Provisionar produção

```bash
cd terraform/

# Inicializar
terraform init

# Revisar o que será criado
terraform plan -var-file="environments/production.tfvars"

# Aplicar (vai solicitar confirmação)
terraform apply -var-file="environments/production.tfvars"

# Outputs úteis após apply:
# ec2_public_ip = "x.x.x.x"
# rds_endpoint  = "fuelmatch-prod.xxxxx.rds.amazonaws.com"
# redis_endpoint = "fuelmatch-redis.xxxxx.cache.amazonaws.com"
# s3_bucket     = "fuelmatch-prod-assets"
```

### Destruir ambiente (cuidado!)

```bash
# NUNCA rodar em produção sem aprovação explícita
terraform destroy -var-file="environments/production.tfvars"
```

---

## CI/CD — GitHub Actions

### Workflow de CI (todos os repositórios)

```yaml
# .github/workflows/ci.yml
name: CI

on:
  pull_request:
    branches: [develop, main]

jobs:
  quality:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - uses: actions/setup-node@v4
        with:
          node-version: '20'
          cache: 'npm'
      - run: npm ci
      - run: npx prisma generate   # apenas na API
      - run: npm run lint
      - run: npm run type-check
      - run: npm run test:cov
      - run: npm run build
```

### Workflow de deploy da API

```yaml
# .github/workflows/deploy.yml
name: Deploy API

on:
  push:
    branches: [main]

jobs:
  deploy:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4

      - name: Configure AWS credentials
        uses: aws-actions/configure-aws-credentials@v4
        with:
          aws-access-key-id: ${{ secrets.AWS_ACCESS_KEY_ID }}
          aws-secret-access-key: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
          aws-region: sa-east-1

      - name: Login Amazon ECR
        id: login-ecr
        uses: aws-actions/amazon-ecr-login@v2

      - name: Build e push da imagem Docker
        env:
          ECR_REGISTRY: ${{ steps.login-ecr.outputs.registry }}
          IMAGE_TAG: ${{ github.sha }}
        run: |
          docker build -t $ECR_REGISTRY/fuelmatch-api:$IMAGE_TAG .
          docker build -t $ECR_REGISTRY/fuelmatch-api:latest .
          docker push $ECR_REGISTRY/fuelmatch-api:$IMAGE_TAG
          docker push $ECR_REGISTRY/fuelmatch-api:latest

      - name: Deploy no EC2
        uses: appleboy/ssh-action@v1
        with:
          host: ${{ secrets.EC2_HOST }}
          username: ${{ secrets.EC2_USER }}
          key: ${{ secrets.EC2_SSH_KEY }}
          script: |
            cd /app/fuelmatch
            docker pull ${{ steps.login-ecr.outputs.registry }}/fuelmatch-api:latest
            docker-compose up -d --no-deps api
            docker exec fuelmatch-api npx prisma migrate deploy
            curl -f http://localhost:3000/health || exit 1
            echo "✅ Deploy concluído com sucesso"
```

### Secrets necessários no GitHub

Configurar em cada repositório em `Settings → Secrets and variables → Actions`:

```
# AWS
AWS_ACCESS_KEY_ID
AWS_SECRET_ACCESS_KEY
AWS_REGION=sa-east-1
ECR_REGISTRY_URL

# EC2
EC2_HOST           # IP público ou domínio do EC2
EC2_USER           # ec2-user (Amazon Linux) ou ubuntu
EC2_SSH_KEY        # Conteúdo da chave privada .pem

# App (produção)
DATABASE_URL
JWT_SECRET
REDIS_URL
PAGARME_API_KEY
RESEND_API_KEY
FIREBASE_PRIVATE_KEY
```

---

## Setup inicial do EC2

Script executado automaticamente no primeiro boot da instância:

```bash
#!/bin/bash
# scripts/setup-ec2.sh

# Atualizar sistema
yum update -y

# Instalar Docker
amazon-linux-extras install docker -y
service docker start
usermod -a -G docker ec2-user
chkconfig docker on

# Instalar Docker Compose
curl -L "https://github.com/docker/compose/releases/latest/download/docker-compose-$(uname -s)-$(uname -m)" \
  -o /usr/local/bin/docker-compose
chmod +x /usr/local/bin/docker-compose

# Instalar CloudWatch Agent
yum install -y amazon-cloudwatch-agent

# Criar diretório da aplicação
mkdir -p /app/fuelmatch
chown ec2-user:ec2-user /app/fuelmatch

echo "✅ EC2 configurado com sucesso"
```

---

## Monitoramento — CloudWatch

### Métricas monitoradas e alertas

| Métrica | Threshold | Ação |
|---|---|---|
| EC2 CPU | > 80% por 5min | Email para time |
| EC2 Memory | > 85% | Email para time |
| RDS CPU | > 70% | Email para time |
| RDS Free Storage | < 5GB | Email urgente |
| API 5xx rate | > 1% | Alerta Slack |
| API response time | > 2s (p95) | Alerta Slack |
| Health check fail | qualquer falha | Alerta imediato |

### Health check endpoint
```
GET https://api.fuelmatch.app/health

Resposta esperada:
{
  "status": "ok",
  "timestamp": "2025-08-01T12:00:00Z",
  "uptime": 86400,
  "database": "connected",
  "redis": "connected",
  "version": "1.2.3"
}
```

---

## Estimativa de custos mensais (MVP)

| Serviço | Tipo | Custo estimado |
|---|---|---|
| EC2 | t3.small | ~R$ 80/mês |
| RDS PostgreSQL | db.t3.micro | ~R$ 70/mês |
| ElastiCache Redis | cache.t3.micro | ~R$ 65/mês |
| S3 + CloudFront | ~10GB | ~R$ 15/mês |
| Route 53 | 1 hosted zone | ~R$ 5/mês |
| SES | ~1000 emails | ~R$ 2/mês |
| CloudWatch | logs básicos | ~R$ 10/mês |
| **Total** | | **~R$ 247/mês** |

> AWS Budget alert configurado em R$ 320/mês (30% de margem).

---

## Runbook de incidentes

Consultar: [`docs/runbook.md`](./docs/runbook.md)

Cenários cobertos:
- API fora do ar (health check falhando)
- RDS sem espaço em disco
- EC2 com CPU > 90%
- Deploy falhou — como fazer rollback
- Vazamento de credenciais — rotação de secrets

---

## Rollback manual

```bash
# SSH no EC2
ssh -i fuelmatch.pem ec2-user@<EC2_HOST>

# Listar imagens disponíveis
docker images | grep fuelmatch-api

# Fazer rollback para a imagem anterior
cd /app/fuelmatch
docker-compose stop api
docker tag fuelmatch-api:<SHA_ANTERIOR> fuelmatch-api:latest
docker-compose up -d api

# Verificar saúde
curl http://localhost:3000/health
```

---

## Segurança

- Chaves SSH: apenas a chave do time tem acesso ao EC2
- Security Groups: porta 22 restrita ao IP do dev, 80/443 público
- RDS: acessível apenas pelo security group do EC2
- Secrets: nunca no código, sempre em GitHub Secrets ou AWS SSM
- Rotação de secrets: trimestral ou em caso de comprometimento

---

## Licença

Proprietário — FuelMatch © 2025. Todos os direitos reservados.
