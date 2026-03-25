# Relatório Técnico — Mini Rede Social com MongoDB, Cassandra e Redis

**Unidade Curricular:** Big Data Technologies I
**Elementos:** Adriana Inácio, Bruno Gonçalves, Duarte Peres
**Data de entrega:** 24/03/2026

---

## Índice

1. [Introdução e Objetivos](#1-introdução-e-objetivos)
2. [Arquitetura Geral](#2-arquitetura-geral)
3. [MongoDB — Modelação Documental](#3-mongodb--modelação-documental)
4. [Cassandra — Modelação Orientada às Queries](#4-cassandra--modelação-orientada-às-queries)
5. [Redis — Cache e Baixa Latência](#5-redis--cache-e-baixa-latência)
6. [Fluxos Principais e Padrões de Acesso](#6-fluxos-principais-e-padrões-de-acesso)
7. [Testes, Métricas e Evidências](#7-testes-métricas-e-evidências)
8. [Decisões de Modelação Justificadas](#8-decisões-de-modelação-justificadas)
9. [Conclusão](#9-conclusão)

---

## 1. Introdução e Objetivos

Este relatório documenta a camada de dados de uma mini rede social desenvolvida no âmbito do projeto de grupo de Big Data Technologies I. O sistema suporta os seguintes requisitos:

- Utilizadores e perfis
- Publicações com media e tags
- Likes e comentários
- Feed temporal personalizado
- Relações de seguidor/seguido
- Notificações simples

O projeto usa obrigatoriamente três tecnologias NoSQL com papéis distintos e complementares: **MongoDB** para modelação documental rica e flexível, **Cassandra** para queries de alto volume orientadas ao tempo e **Redis** para cache de baixa latência com TTL e invalidação explícita.

---

## 2. Arquitetura Geral

```
┌─────────────────────────────────────────────────────────┐
│                     Aplicação / CLI                     │
│           (mongosh / cqlsh / redis-cli / scripts)       │
└────────────┬──────────────────┬──────────────┬──────────┘
             │                  │              │
      ┌──────▼──────┐   ┌───────▼────┐    ┌────▼──────┐
      │   MongoDB   │   │ Cassandra  │    │   Redis   │
      │  Documentos │   │  Queries   │    │   Cache   │
      │  e perfis   │   │ temporais  │    │ TTL/Inval │
      └─────────────┘   └────────────┘    └───────────┘
```

**Padrão de escrita (novo post):**
1. Guardar em MongoDB (source of truth)
2. Fanout para tabela `user_feed` do Cassandra (todos os seguidores)
3. Invalidar chave `feed:{follower_id}` no Redis

**Padrão de leitura (ver feed):**
1. Redis → verificar se `feed:{user_id}` existe (cache hit)
2. Cache miss → ler do Cassandra (`user_feed` by partition key)
3. Guardar resultado no Redis com TTL de 15 minutos

**Princípio central:** Redis é uma camada de aceleração, nunca a fonte de verdade. MongoDB é a fonte de verdade para dados de perfil e conteúdo. Cassandra é a fonte de verdade para queries de feed e notificações.

---

## 3. MongoDB — Modelação Documental

### 3.1 Justificação da escolha

MongoDB foi escolhido para os dados que têm **estrutura variável** e são acedidos por **documento individual**. Perfis de utilizadores têm campos opcionais (bio, avatar, redes sociais), publicações podem ter media ou não, e comentários têm uma estrutura hierárquica natural (comentário com respostas). O modelo documental elimina joins desnecessários para estas entidades.

### 3.2 Coleções e Schemas

#### Coleção `users`

```json
{
  "_id": ObjectId("..."),
  "username": "alice",
  "email": "alice@example.com",
  "bio": "Estudante de Big Data.",
  "avatar_url": "https://...",
  "created_at": ISODate("2025-01-10T10:00:00Z"),
  "updated_at": ISODate("2025-01-10T10:00:00Z")
}
```

#### Coleção `posts`

```json
{
  "_id": ObjectId("..."),
  "user_id": ObjectId("..."),
  "content": "Primeiro post sobre MongoDB! #nosql",
  "media_urls": [],
  "tags": ["nosql", "bigdata"],
  "likes_count": 2,
  "created_at": ISODate("2025-02-01T10:00:00Z")
}
```

**Decisão de modelação:** `likes_count` é mantido como campo desnormalizado no documento do post para leituras rápidas. A consistência exata é garantida via Redis (contador atómico) com sincronização periódica para MongoDB. A coleção `likes` separada serve para verificar se um utilizador específico já deu like (evita duplicados).

#### Coleção `comments`

```json
{
  "_id": ObjectId("..."),
  "post_id": ObjectId("..."),
  "user_id": ObjectId("..."),
  "content": "Concordo totalmente!",
  "created_at": ISODate("..."),
  "replies": [
    {
      "user_id": ObjectId("..."),
      "content": "Sim, e os índices são poderosos.",
      "created_at": ISODate("...")
    }
  ]
}
```

**Decisão de modelação:** Respostas embebidas no documento de comentário (máximo 1 nível). Evita colecções aninhadas e mantém a leitura de um post com todos os seus comentários em no máximo 2 queries (post + comentários).

### 3.3 Índices

| Coleção    | Índice                               | Tipo      | Justificação                             |
|------------|--------------------------------------|-----------|------------------------------------------|
| `users`    | `{ username: 1 }`                    | Único     | Login e perfil público                   |
| `users`    | `{ email: 1 }`                       | Único     | Autenticação                             |
| `posts`    | `{ user_id: 1, created_at: -1 }`     | Composto  | Timeline de um utilizador                |
| `posts`    | `{ tags: 1 }`                        | Multikey  | Pesquisa por hashtag                     |
| `posts`    | `{ likes_count: -1 }`                | Simples   | Posts mais populares                     |
| `comments` | `{ post_id: 1, created_at: 1 }`      | Composto  | Comentários de um post em ordem          |
| `likes`    | `{ post_id: 1, user_id: 1 }`         | Único     | Verificar like e evitar duplicados       |
| `follows`  | `{ follower_id: 1, followee_id: 1 }` | Único     | Verificar relação de follow              |

### 3.4 Queries Representativas

```javascript
// 1. Perfil de utilizador
db.users.findOne({ username: "alice" })

// 2. Posts de um utilizador (timeline pessoal)
db.posts.find({ user_id: ObjectId("...") }).sort({ created_at: -1 }).limit(20)

// 3. Pesquisa por hashtag
db.posts.find({ tags: "nosql" }).sort({ created_at: -1 })

// 4. Top posts por likes
db.posts.find({}).sort({ likes_count: -1 }).limit(10)

// 5. Comentários de um post com respostas
db.comments.find({ post_id: ObjectId("...") }).sort({ created_at: 1 })

// 6. Verificar se utilizador já deu like
db.likes.findOne({ post_id: ObjectId("..."), user_id: ObjectId("...") })
```

---

## 4. Cassandra — Modelação Orientada às Queries

### 4.1 Justificação da escolha

Cassandra foi escolhido para os padrões de acesso de **alto volume e baixa latência** que são sempre filtrados por `user_id` e ordenados por `timestamp`. O feed, as notificações e o histórico de follows têm exatamente este padrão: "dá-me os N mais recentes para este utilizador". Em Cassandra, estas queries são servidas diretamente pela partition key sem necessidade de scan.

**Regra principal de Cassandra aplicada:** cada tabela existe para servir uma query. Desnormalização intencional.

### 4.2 Tabelas

#### Tabela `user_feed`

```cql
CREATE TABLE user_feed (
  follower_id  UUID,
  created_at   TIMESTAMP,
  post_id      UUID,
  author_id    UUID,
  author_name  TEXT,
  content      TEXT,
  tags         LIST<TEXT>,
  PRIMARY KEY (follower_id, created_at, post_id)
) WITH CLUSTERING ORDER BY (created_at DESC)
  AND default_time_to_live = 2592000;  -- 30 dias
```

**Partition key:** `follower_id` — todos os posts do feed de um utilizador ficam na mesma partição, permitindo leitura sequencial eficiente.
**Clustering:** `created_at DESC` + `post_id` — ordenação temporal já na tabela, sem sort extra.
**TTL:** 30 dias — posts antigos no feed são removidos automaticamente, mantendo as partições compactas.

#### Tabela `notifications`

```cql
CREATE TABLE notifications (
  user_id         UUID,
  created_at      TIMESTAMP,
  notification_id UUID,
  type            TEXT,
  actor_name      TEXT,
  message         TEXT,
  is_read         BOOLEAN,
  PRIMARY KEY (user_id, created_at, notification_id)
) WITH CLUSTERING ORDER BY (created_at DESC)
  AND default_time_to_live = 604800;  -- 7 dias
```

**Decisão:** TTL de 7 dias para notificações — não há interesse em notificações antigas. Evita acumulação infinita.

### 4.3 Padrão de Fanout na Escrita

Quando alice publica um post, o sistema insere uma linha na tabela `user_feed` para **cada um dos seus seguidores**. Este padrão chama-se **fanout na escrita** (write-time fanout):

```
alice publica → INSERT INTO user_feed (bob's partition)
             → INSERT INTO user_feed (carol's partition)
             → INSERT INTO user_feed (dave's partition)
             → ...
```

**Trade-off:** a escrita é amplificada (O(seguidores)), mas a leitura do feed é O(1) por utilizador — sempre eficiente independentemente do número de utilizadores na plataforma.

### 4.4 Queries Principais

```cql
-- Feed dos últimos 20 posts de bob
SELECT * FROM user_feed
WHERE follower_id = b0000000-0000-0000-0000-000000000002
LIMIT 20;

-- Notificações não lidas de alice (ALLOW FILTERING apenas em dev)
SELECT * FROM notifications
WHERE user_id = a0000000-0000-0000-0000-000000000001
LIMIT 10;

-- Quem segue alice?
SELECT * FROM user_followers
WHERE user_id = a0000000-0000-0000-0000-000000000001;

-- Quem é que alice segue?
SELECT * FROM user_following
WHERE user_id = a0000000-0000-0000-0000-000000000001;
```

---

## 5. Redis — Cache e Baixa Latência

### 5.1 Justificação da escolha

Redis foi escolhido para operações que requerem **latência sub-milissegundo** e que beneficiam de estruturas de dados específicas: contadores atómicos para likes, sorted sets para rankings, lists para feeds em cache, sets para verificação de membros. O Redis não é fonte de verdade — é uma camada de aceleração com expiração controlada.

### 5.2 Estruturas de Dados e TTLs

| Chave                       | Estrutura    | TTL     | Uso                                    |
|-----------------------------|--------------|---------|----------------------------------------|
| `session:{id}`              | STRING (JSON)| 1800s   | Sessão autenticada                     |
| `user:profile:{id}`         | HASH         | 3600s   | Cache de perfil                        |
| `post:likes:{post_id}`      | STRING (int) | sem TTL | Contador atómico de likes              |
| `post:liked_by:{post_id}`   | SET          | 86400s  | Verificação O(1) se user deu like      |
| `feed:{user_id}`            | LIST         | 900s    | Feed paginado em cache                 |
| `ranking:top_posts`         | SORTED SET   | 3600s   | Top posts por likes                    |
| `notifications:{user_id}`   | LIST         | 86400s  | Notificações pendentes                 |
| `online:users`              | SET          | 300s    | Utilizadores online (heartbeat)        |

### 5.3 Padrões de Invalidação

**Invalidação por evento (event-driven):**

```
Perfil atualizado:
  → DEL user:profile:{user_id}
  → Próxima leitura vai ao MongoDB e repopula o cache

Novo post publicado:
  → DEL feed:{follower_id}  [para cada seguidor]
  → Próxima leitura vai ao Cassandra e repopula o cache

Like dado:
  → INCR post:likes:{post_id}
  → SADD post:liked_by:{post_id} {user_id}
  → ZINCRBY ranking:top_posts 1 {post_id}
  → (batch job sincroniza likes_count para MongoDB)

Sessão expirada:
  → automático via TTL EX 1800 (não requer invalidação manual)
```

### 5.4 Operações Representativas

```bash
# Like atómico (thread-safe, sem race condition)
redis-cli INCR "post:likes:post-001"

# Verificar like em O(1)
redis-cli SISMEMBER "post:liked_by:post-001" "user-alice"

# Top 5 posts
redis-cli ZREVRANGE "ranking:top_posts" 0 4 WITHSCORES

# Feed de bob com paginação
redis-cli LRANGE "feed:b0000000-0002" 0 19

# Sessão com TTL
redis-cli SET "session:xyz" '{"user":"alice"}' EX 1800
redis-cli TTL "session:xyz"
```

---

## 6. Fluxos Principais e Padrões de Acesso

### Fluxo 1: Registo de utilizador
1. **MongoDB** → `INSERT` em `users`
2. **Redis** → criar `user:profile:{id}` em cache

### Fluxo 2: Publicar post
1. **MongoDB** → `INSERT` em `posts`
2. **Cassandra** → `INSERT` em `user_feed` para cada seguidor (fanout)
3. **Redis** → `DEL feed:{follower_id}` para invalidar caches

### Fluxo 3: Ver feed
1. **Redis** → `LRANGE feed:{user_id} 0 19` (cache hit?)
2. Se miss → **Cassandra** → `SELECT * FROM user_feed WHERE follower_id = ?`
3. **Redis** → `RPUSH feed:{user_id}` + `EXPIRE 900`

### Fluxo 4: Dar like
1. **Redis** → `INCR post:likes:{id}` + `SADD post:liked_by:{id}`
2. **Redis** → `ZINCRBY ranking:top_posts 1 {id}`
3. **Cassandra** → `INSERT INTO post_likes_by_user`
4. (Async) **MongoDB** → `$inc likes_count`

### Fluxo 5: Ver notificações
1. **Redis** → `LRANGE notifications:{user_id} 0 9`
2. Se miss → **Cassandra** → `SELECT * FROM notifications WHERE user_id = ?`

### Fluxo 6: Seguir utilizador
1. **MongoDB** → `INSERT` em `follows`
2. **Cassandra** → `INSERT` em `user_followers` e `user_following`

---

## 7. Testes, Métricas e Evidências

### 7.1 Evidências de Execução

*[Inserir aqui capturas de ecrã ou outputs dos comandos após execução de `bash scripts/run_all.sh`]*

**MongoDB — explain() da query de timeline:**
```
[OUTPUT DO EXPLAIN AQUI]
Stage: IXSCAN (uso de índice confirmado)
Docs examinados: X
Docs retornados: X
```

**Redis — hit rate:**
```
keyspace_hits: X
keyspace_misses: X
Hit rate: X%
```

**Cassandra — leitura do feed:**
```
[OUTPUT DO SELECT AQUI]
Tempo de resposta: <5ms (leitura por partition key)
```

### 7.2 Comparação de Latência

| Operação                    | Tecnologia  | Latência esperada |
|-----------------------------|-------------|-------------------|
| Ver feed (cache hit)        | Redis       | < 1ms             |
| Ver feed (cache miss)       | Cassandra   | < 5ms             |
| Buscar perfil (cache hit)   | Redis       | < 1ms             |
| Buscar perfil (cache miss)  | MongoDB     | < 10ms            |
| Dar like (contador)         | Redis       | < 1ms             |
| Publicar post               | MongoDB     | < 20ms            |

---

## 8. Decisões de Modelação Justificadas

### Por que `likes_count` está desnormalizado em `posts` (MongoDB)?

Evita um `COUNT` sobre a coleção `likes` em cada leitura de post. O valor exato é mantido via Redis (atómico) e sincronizado periodicamente. Aceita-se uma ligeira inconsistência temporária em troca de latência de leitura muito menor.

### Por que o feed é armazenado no Cassandra e não consultado do MongoDB?

MongoDB não garante performance estável em queries como "dá-me os 20 posts mais recentes das pessoas que eu sigo" sem aggregation pipeline complexo. Cassandra com `(user_id, timestamp)` como chave garante latência sub-5ms independentemente do tamanho dos dados.

### Por que comentários com `replies` embebidas em vez de coleção separada?

Comentários de primeiro nível têm, na prática, poucas respostas (< 20 em contexto normal). O embedding evita um segundo round-trip para ler as respostas. Se o sistema crescesse para suportar threads infinitos, a decisão seria revista para uma coleção separada.

### Por que Redis como cache e não como base de dados principal?

Redis não oferece persistência durável por defeito e não é adequado para queries ad-hoc complexas. O TTL e a política `allkeys-lru` garantem que o Redis nunca fica sem memória, mas implicam que qualquer chave pode ser removida — daí a necessidade das bases de dados primárias.

### Por que `post:liked_by:{id}` como SET e não como campo em MongoDB?

A verificação "este utilizador já deu like?" é `SISMEMBER` em O(1) no Redis. A alternativa em MongoDB seria `db.likes.findOne(...)` que, mesmo com índice, tem overhead de I/O. Esta operação acontece a cada carregamento de post, pelo que a diferença de latência é significativa a escala.

---

## 9. Conclusão

A separação de responsabilidades entre as três tecnologias segue o princípio de usar cada ferramenta para o problema que ela resolve melhor:

- **MongoDB** para dados ricos, flexíveis, com estrutura variável e acesso por documento.
- **Cassandra** para queries de alto volume, sempre filtradas por utilizador e ordenadas por tempo.
- **Redis** para operações que precisam de latência sub-milissegundo e expiração automática.

O sistema está preparado para escalar horizontalmente em cada camada de forma independente, e os padrões de invalidação garantem que o Redis nunca serve dados gravemente desatualizados.

---
