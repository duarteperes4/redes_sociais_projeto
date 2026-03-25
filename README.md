# Mini Rede Social — Big Data Technologies I

Projeto de grupo: camada de dados de uma mini rede social usando MongoDB, Cassandra e Redis.

---

## Pré-requisitos

| Ferramenta     | Versão mínima | Verificar com            |
|----------------|---------------|--------------------------|
| Docker Desktop | 24.x          | `docker --version`       |
| Docker Compose | 2.x           | `docker compose version` |
| PowerShell     | 5.x           | `$PSVersionTable`        |

---

## Estrutura do repositório

```
.
├── docker-compose.yml
├── mongodb/
│   └── init_mongodb.js         # Schema, índices e dados de teste
├── cassandra/
│   └── init_cassandra.cql      # Keyspace, tabelas e dados de teste
├── redis/
│   └── init_redis.sh           # Referência (Linux/Mac)
├── scripts/
│   └── run_all.sh              # Alternativa — Linux/Mac
└── docs/
    └── relatorio_tecnico.md    # Relatório técnico completo
```

---

## Preparar ambiente (Windows)

Abrir o **PowerShell** na pasta do projeto.

## Executar tudo de uma vez (recomendado)

```powershell
.\scripts\run_all.bat all
```

Este comando inicia os contentores, aguarda o Cassandra, inicializa as três bases de dados e executa os 7 fluxos obrigatórios.

---

## Comandos individuais

```powershell
.\scripts\run_all.bat up       # só iniciar contentores Docker
.\scripts\run_all.bat init     # só inicializar as bases de dados
.\scripts\run_all.bat test     # só executar os 7 fluxos
.\scripts\run_all.bat metrics  # só recolher métricas
.\scripts\run_all.bat down     # parar e remover tudo
```

---

## Inicialização manual (alternativa ao script)

```powershell
# 1. Iniciar contentores
docker compose up -d

# 2. Aguardar ~90 segundos e verificar
docker compose ps

# 3. MongoDB
Get-Content mongodb\init_mongodb.js | docker exec -i social_mongodb mongosh social_db

# 4. Cassandra
Get-Content cassandra\init_cassandra.cql | docker exec -i social_cassandra cqlsh

# 5. Redis (alguns exemplos)
docker exec social_redis redis-cli SET "session:sess-alice-001" '{"username":"alice"}' EX 1800
docker exec social_redis redis-cli SET "post:likes:post-001" 2
docker exec social_redis redis-cli ZADD "ranking:top_posts" 2 "post-001" 1 "post-002"
```

---

## Fluxos obrigatórios executados

| # | Fluxo | Tecnologias |
|---|-------|-------------|
| 1 | Criar utilizador | MongoDB |
| 2 | Publicar post + invalidar cache | MongoDB + Cassandra + Redis |
| 3 | Ver feed temporal | Cassandra |
| 4 | Dar like num post | Redis + MongoDB |
| 5 | Ver notificações | Cassandra |
| 6 | Seguir utilizador | MongoDB + Cassandra |
| 7 | Verificar sessão com TTL | Redis |

---

## Acesso manual às bases de dados

```powershell
# MongoDB shell
docker exec -it social_mongodb mongosh social_db

# Cassandra shell
docker exec -it social_cassandra cqlsh

# Redis CLI
docker exec -it social_redis redis-cli
```

---

## Parar os serviços

```powershell
# Parar (mantém os dados nos volumes)
docker compose stop

# Parar e apagar tudo (volumes incluídos)
docker compose down -v
```

---

## Decisões de tecnologia (resumo)

| Funcionalidade       | Tecnologia          | Justificação                                    |
|----------------------|---------------------|-------------------------------------------------|
| Perfis e publicações | MongoDB             | Documentos flexíveis, queries ad-hoc, índices   |
| Feed temporal        | Cassandra           | Partition key = user_id, clustering = timestamp |
| Follows/seguidores   | MongoDB + Cassandra | Relação em Mongo, queries por utilizador        |
| Notificações         | Cassandra           | Ordenadas por tempo, TTL automático de 7 dias   |
| Sessões              | Redis               | TTL nativo, sub-milissegundo                    |
| Contagem de likes    | Redis               | INCR atómico, thread-safe                       |
| Cache de feed        | Redis               | TTL 15 min, invalidação por evento              |
| Top posts (ranking)  | Redis               | SORTED SET com ZINCRBY e ZREVRANGE              |

---

## Big Data Technologies I, 2025/2026 - Adriana Inácio, Bruno Gonçalves, Duarte Peres
