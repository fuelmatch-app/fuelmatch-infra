# FuelMatch — Deploy Gratuito: Render + Vercel + Supabase

## Visão geral

```
Atleta/Nutri
    │
    ├── App Mobile (Expo Go / APK)
    │       └── API → Render (free)
    │
    └── Dashboard Web → Vercel (free)
            └── API → Render (free)
                    ├── PostgreSQL → Supabase (free)
                    └── Redis → Render Redis (free)
```

---

## 1. Supabase — Banco de dados

### Criar o projeto

1. Acesse https://supabase.com e crie uma conta
2. Clique em **New project**
3. Nome: `fuelmatch`
4. Senha do banco: gere uma forte e guarde
5. Região: **South America (São Paulo)**
6. Plano: **Free**

### Rodar a migration

1. No painel do Supabase → **SQL Editor**
2. Cole o conteúdo de `supabase-migration.sql`
3. Clique em **Run**

### Pegar a connection string

1. Supabase → **Settings** → **Database**
2. Em **Connection string** → selecione **URI**
3. Copie — vai ficar assim:
   ```
   postgresql://postgres:[SUA_SENHA]@db.[SEU_PROJECT_REF].supabase.co:5432/postgres
   ```
4. **IMPORTANTE**: adicione `?sslmode=require&pgbouncer=true` no final:
   ```
   postgresql://postgres:[SENHA]@db.[REF].supabase.co:6543/postgres?pgbouncer=true&sslmode=require
   ```
   Use a porta **6543** (PgBouncer) e não a 5432 para evitar erros de connection pool.

---

## 2. Render — API NestJS + Redis

### Criar o Redis primeiro

1. Acesse https://render.com e conecte com GitHub
2. **New** → **Redis**
3. Nome: `fuelmatch-redis`
4. Plano: **Free**
5. Região: **Oregon (US West)**
6. Criar — copie a **Internal Redis URL** que vai aparecer

### Criar o Web Service (API)

1. **New** → **Web Service**
2. Conectar ao repo: `fuelmatch-app/fuelmatch-api`
3. Branch: `main`
4. Runtime: **Node**
5. Build Command:
   ```
   npm ci && npx prisma generate && npm run build
   ```
6. Start Command:
   ```
   npx prisma migrate deploy && node dist/main
   ```
7. Plano: **Free**
8. Região: **Oregon (US West)**

### Variáveis de ambiente no Render

Adicionar em **Environment** → **Environment Variables**:

```
NODE_ENV              = production
PORT                  = 3000
DATABASE_URL          = postgresql://postgres:[SENHA]@db.[REF].supabase.co:6543/postgres?pgbouncer=true&sslmode=require
REDIS_URL             = [Internal Redis URL do Redis criado acima]
JWT_SECRET            = [gerar: openssl rand -hex 32]
JWT_EXPIRATION        = 15m
JWT_REFRESH_EXPIRATION= 7d
RESEND_FROM_EMAIL     = no-reply@fuelmatch.app
```

> As demais (Firebase, Pagar.me, S3) deixar vazias por agora — o sistema funciona sem elas.

### Pegar a URL da API

Após o primeiro deploy (leva ~5 min), a URL vai ser:
```
https://fuelmatch-api.onrender.com
```

### Deploy hook para CI/CD

1. Render → Web Service → **Settings** → **Deploy Hook**
2. Copiar a URL do hook
3. Adicionar como secret no GitHub:
   - `fuelmatch-api` → Settings → Secrets → `RENDER_DEPLOY_HOOK_URL`

---

## 3. Vercel — Dashboard Next.js

### Deploy inicial

1. Acesse https://vercel.com e conecte com GitHub
2. **New Project** → importar `fuelmatch-app/fuelmatch-web`
3. Framework: **Next.js** (detectado automaticamente)
4. Root Directory: `/` (raiz do repo)

### Variáveis de ambiente no Vercel

Em **Settings** → **Environment Variables**:

```
NEXT_PUBLIC_API_URL   = https://fuelmatch-api.onrender.com
NEXTAUTH_URL          = https://fuelmatch-web.vercel.app
NEXTAUTH_SECRET       = [gerar: openssl rand -hex 32]
```

> Trocar `fuelmatch-web.vercel.app` pelo domínio real que o Vercel gerar.

### Deploy automático

O Vercel detecta push para `main` automaticamente — nenhuma configuração adicional necessária.

---

## 4. App Mobile — apontar para produção

Editar `fuelmatch-app/.env.local`:

```
EXPO_PUBLIC_API_URL=https://fuelmatch-api.onrender.com
```

Ou criar um `.env.production`:
```
EXPO_PUBLIC_API_URL=https://fuelmatch-api.onrender.com
```

Para build de produção:
```bash
eas build --platform android --profile preview
```

---

## 5. Variáveis de ambiente — resumo completo

### fuelmatch-api (Render)
| Variável | Valor |
|---|---|
| `NODE_ENV` | `production` |
| `PORT` | `3000` |
| `DATABASE_URL` | Connection string do Supabase (porta 6543) |
| `REDIS_URL` | Internal URL do Redis no Render |
| `JWT_SECRET` | `openssl rand -hex 32` |
| `JWT_EXPIRATION` | `15m` |
| `JWT_REFRESH_EXPIRATION` | `7d` |

### fuelmatch-web (Vercel)
| Variável | Valor |
|---|---|
| `NEXT_PUBLIC_API_URL` | `https://fuelmatch-api.onrender.com` |
| `NEXTAUTH_URL` | URL do Vercel |
| `NEXTAUTH_SECRET` | `openssl rand -hex 32` |

### GitHub Secrets (fuelmatch-api)
| Secret | Valor |
|---|---|
| `RENDER_DEPLOY_HOOK_URL` | URL do Deploy Hook do Render |

---

## 6. Verificar se tudo está funcionando

Após os deploys, testar:

```bash
# 1. API health check
curl https://fuelmatch-api.onrender.com/health

# Esperado:
# {"status":"ok","database":"connected","uptime":...}

# 2. Rodar os testes E2E apontando para produção
BASE_URL=https://fuelmatch-api.onrender.com node fuelmatch-e2e.js
```

---

## 7. Limitações do plano gratuito

| Serviço | Limitação | Impacto |
|---|---|---|
| Render Free | Dorme após 15min sem requests | Primeira request leva ~30s |
| Render Redis | 25MB | OK para validação (~500 tokens) |
| Supabase Free | 500MB banco, 2 projetos | OK para centenas de usuários |
| Vercel Free | 100GB bandwidth | Sem impacto no início |

**Para evitar o cold start do Render** — adicionar um cron job simples que faz ping na API a cada 10 minutos:

```bash
# Usar UptimeRobot (free): https://uptimerobot.com
# Monitor type: HTTP
# URL: https://fuelmatch-api.onrender.com/health
# Interval: 5 minutes
```

---

## 8. Migrar para plano pago (quando necessário)

Quando a base de usuários crescer:
- **Render Starter** ($7/mês) — sem cold start, mais memória
- **Supabase Pro** ($25/mês) — backups, mais storage, sem pausa
- **Vercel Pro** ($20/mês) — só se ultrapassar limites de bandwidth

Total mínimo para sair do free: **$32/mês** — bem antes de precisar da AWS.
