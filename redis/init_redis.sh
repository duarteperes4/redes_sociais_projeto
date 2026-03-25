#!/usr/bin/env bash
# =============================================================
# Mini Rede Social — Redis
# Script de inicialização: estruturas, TTL e invalidação
# Executar: bash init_redis.sh
# Requer: redis-cli disponível e Redis a correr em localhost:6379
# =============================================================

set -e
CLI="redis-cli"

echo ""
echo "=============================================="
echo " Mini Rede Social — Redis: inicialização"
echo "=============================================="

# Limpar dados anteriores (apenas para testes)
$CLI FLUSHDB
echo "✓ Base limpa."

# ==============================================================
# 1. SESSÕES DE UTILIZADOR
# Estrutura : STRING (JSON serializado)
# TTL       : 1800s (30 minutos)
# Chave     : session:{session_id}
# ==============================================================
echo ""
echo "--- Sessões ---"

$CLI SET "session:sess-alice-001" \
  '{"user_id":"a0000000-0001","username":"alice","email":"alice@example.com","roles":["user"]}' \
  EX 1800

$CLI SET "session:sess-bob-001" \
  '{"user_id":"b0000000-0002","username":"bob","email":"bob@example.com","roles":["user"]}' \
  EX 1800

echo "✓ Sessões criadas com TTL=1800s."
$CLI TTL "session:sess-alice-001"

# ==============================================================
# 2. CACHE DE PERFIS
# Estrutura : HASH
# TTL       : 3600s (1 hora)
# Chave     : user:profile:{user_id}
# Invalidação: na atualização do perfil → DEL user:profile:{user_id}
# ==============================================================
echo ""
echo "--- Cache de perfis ---"

$CLI HSET "user:profile:a0000000-0001" \
  username  "alice" \
  bio       "Estudante de Big Data." \
  avatar    "https://example.com/alice.jpg" \
  followers 2 \
  following 2
$CLI EXPIRE "user:profile:a0000000-0001" 3600

$CLI HSET "user:profile:b0000000-0002" \
  username  "bob" \
  bio       "Engenheiro de dados." \
  avatar    "https://example.com/bob.jpg" \
  followers 1 \
  following 1
$CLI EXPIRE "user:profile:b0000000-0002" 3600

echo "✓ Perfis em cache com TTL=3600s."
$CLI HGETALL "user:profile:a0000000-0001"

# ==============================================================
# 3. CONTAGEM DE LIKES (ATOMIC COUNTER)
# Estrutura : STRING (contador inteiro)
# TTL       : sem TTL (dado permanente no Redis como cache write-through)
# Chave     : post:likes:{post_id}
# Padrão    : INCR para like, DECR para unlike
# Sincronização: batch job de 5 em 5 min actualiza MongoDB
# ==============================================================
echo ""
echo "--- Contadores de likes ---"

$CLI SET "post:likes:post-001" 2
$CLI SET "post:likes:post-002" 1
$CLI SET "post:likes:post-003" 0

echo "✓ Contadores de likes inicializados."

# Simulação de like em tempo real
echo "  → alice dá like no post-002:"
$CLI INCR "post:likes:post-002"
echo "  → Contagem atual: $($CLI GET post:likes:post-002)"

# ==============================================================
# 4. SET DE UTILIZADORES QUE DERAM LIKE
# Estrutura : SET
# TTL       : 86400s (24 horas)
# Chave     : post:liked_by:{post_id}
# Uso       : verificar rapidamente se user já deu like (SISMEMBER O(1))
# ==============================================================
echo ""
echo "--- Sets de likes por post ---"

$CLI SADD "post:liked_by:post-001" "a0000000-0001" "b0000000-0002" "c0000000-0003"
$CLI EXPIRE "post:liked_by:post-001" 86400

$CLI SADD "post:liked_by:post-002" "a0000000-0001"
$CLI EXPIRE "post:liked_by:post-002" 86400

echo "✓ Sets de likes criados."
echo "  → bob deu like no post-001? $($CLI SISMEMBER post:liked_by:post-001 b0000000-0002)"
echo "  → carol deu like no post-002? $($CLI SISMEMBER post:liked_by:post-002 c0000000-0003)"

# ==============================================================
# 5. FEED EM CACHE (LIST)
# Estrutura : LIST (LPUSH + LTRIM para manter max 100 itens)
# TTL       : 900s (15 minutos)
# Chave     : feed:{user_id}
# Invalidação: na publicação de novo post por seguido → DEL feed:{follower_id}
# ==============================================================
echo ""
echo "--- Feed em cache ---"

# Feed de bob: posts dos que ele segue (alice e outros)
# Cada item é um JSON com os dados necessários para renderizar o feed
$CLI RPUSH "feed:b0000000-0002" \
  '{"post_id":"post-001","author":"alice","content":"Primeiro post sobre MongoDB!","likes":2,"created_at":"2025-02-01T10:00:00Z"}' \
  '{"post_id":"post-003","author":"alice","content":"Redis como cache muda tudo.","likes":0,"created_at":"2025-02-02T09:00:00Z"}'
$CLI LTRIM  "feed:b0000000-0002" 0 99   # max 100 itens
$CLI EXPIRE "feed:b0000000-0002" 900

# Feed de alice
$CLI RPUSH "feed:a0000000-0001" \
  '{"post_id":"post-002","author":"bob","content":"Cassandra é incrível para séries temporais.","likes":1,"created_at":"2025-02-01T11:00:00Z"}'
$CLI LTRIM  "feed:a0000000-0001" 0 99
$CLI EXPIRE "feed:a0000000-0001" 900

echo "✓ Feeds em cache (TTL=900s)."
echo "  → Feed de bob (2 itens): $($CLI LLEN feed:b0000000-0002)"

# ==============================================================
# 6. TOP POSTS (SORTED SET — RANKING)
# Estrutura : SORTED SET (score = likes_count)
# TTL       : 3600s (recalculado de hora em hora)
# Chave     : ranking:top_posts
# Uso       : ZREVRANGE para obter top N posts
# ==============================================================
echo ""
echo "--- Ranking de posts ---"

$CLI ZADD "ranking:top_posts" 2 "post-001"
$CLI ZADD "ranking:top_posts" 1 "post-002"
$CLI ZADD "ranking:top_posts" 0 "post-003"
$CLI EXPIRE "ranking:top_posts" 3600

echo "✓ Ranking criado (TTL=3600s)."
echo "  → Top 3 posts:"
$CLI ZREVRANGE "ranking:top_posts" 0 2 WITHSCORES

# ==============================================================
# 7. NOTIFICAÇÕES PENDENTES
# Estrutura : LIST (LPUSH para novas, LRANGE para ler, LREM para marcar lida)
# TTL       : 86400s (24 horas)
# Chave     : notifications:{user_id}
# ==============================================================
echo ""
echo "--- Notificações pendentes ---"

$CLI LPUSH "notifications:a0000000-0001" \
  '{"type":"like","actor":"bob","post_id":"post-001","msg":"bob deu like no teu post","read":false,"at":"2025-02-01T12:00:00Z"}' \
  '{"type":"follow","actor":"carol","msg":"carol começou a seguir-te","read":false,"at":"2025-02-01T13:00:00Z"}'
$CLI EXPIRE "notifications:a0000000-0001" 86400

echo "✓ Notificações pendentes de alice:"
$CLI LRANGE "notifications:a0000000-0001" 0 -1

# ==============================================================
# 8. ONLINE / PRESENÇA (SET com TTL curto)
# Estrutura : SET
# TTL       : 300s (5 minutos — renovado a cada heartbeat)
# Chave     : online:users
# ==============================================================
echo ""
echo "--- Utilizadores online ---"

$CLI SADD "online:users" "a0000000-0001" "b0000000-0002"
$CLI EXPIRE "online:users" 300

echo "✓ Utilizadores online (TTL=300s)."
echo "  → alice está online? $($CLI SISMEMBER online:users a0000000-0001)"

# ==============================================================
# RESUMO DE PADRÕES DE INVALIDAÇÃO
# ==============================================================
echo ""
echo "=============================================="
echo " Padrões de invalidação documentados:"
echo "  • Perfil atualizado    → DEL user:profile:{id}"
echo "  • Novo post publicado  → DEL feed:{follower_id} (todos os seguidores)"
echo "  • Like dado/removido   → INCR/DECR post:likes:{id}"
echo "                           SADD/SREM post:liked_by:{id}"
echo "                           ZINCRBY ranking:top_posts ±1 {post_id}"
echo "  • Sessão expirada      → automático via TTL EX 1800"
echo "  • Feed expirado        → automático via TTL EX 900"
echo "=============================================="

# ==============================================================
# MÉTRICAS DE LATÊNCIA (para o relatório)
# ==============================================================
echo ""
echo "--- Teste de latência (PING) ---"
$CLI --latency-history -i 1 &
PING_PID=$!
sleep 3
kill $PING_PID 2>/dev/null

echo ""
echo "--- Memória usada ---"
$CLI INFO memory | grep "used_memory_human"

echo ""
echo "--- Todas as chaves criadas ---"
$CLI KEYS "*"

echo ""
echo "✅ Redis: inicialização completa."
