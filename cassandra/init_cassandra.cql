-- =============================================================
-- Mini Rede Social — Cassandra
-- Script de inicialização: keyspace, tabelas e dados de teste
-- Executar: cqlsh < init_cassandra.cql
-- =============================================================
-- NOTA: Cada tabela é desenhada para uma query específica.
-- A modelação em Cassandra começa sempre pelas queries,
-- nunca pelos dados.
-- =============================================================

-- ----------------------------------------------------------
-- KEYSPACE
-- ----------------------------------------------------------
CREATE KEYSPACE IF NOT EXISTS social
  WITH replication = {
    'class': 'SimpleStrategy',
    'replication_factor': 1
  };

USE social;

-- ----------------------------------------------------------
-- TABELA 1: user_feed
-- Query: "Dar-me os N posts mais recentes para o feed de user X"
-- Partition key : follower_id  → todos os posts de um feed na mesma partição
-- Clustering key: created_at DESC → ordenação cronológica inversa
-- ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS user_feed (
  follower_id  UUID,
  created_at   TIMESTAMP,
  post_id      UUID,
  author_id    UUID,
  author_name  TEXT,
  content      TEXT,
  tags         LIST<TEXT>,
  PRIMARY KEY (follower_id, created_at, post_id)
) WITH CLUSTERING ORDER BY (created_at DESC)
  AND default_time_to_live = 2592000;  -- 30 dias de TTL
  -- A contagem de likes é gerida pelo Redis (INCR) e sincronizada periodicamente para MongoDB.

-- ----------------------------------------------------------
-- TABELA 2: user_posts
-- Query: "Dar-me todos os posts do utilizador X"
-- Partition key : user_id
-- Clustering key: created_at DESC
-- ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS user_posts (
  user_id     UUID,
  created_at  TIMESTAMP,
  post_id     UUID,
  content     TEXT,
  tags        LIST<TEXT>,
  PRIMARY KEY (user_id, created_at, post_id)
) WITH CLUSTERING ORDER BY (created_at DESC);

-- ----------------------------------------------------------
-- TABELA 3: user_followers
-- Query: "Quem segue o utilizador X?"
-- Partition key : user_id (o seguido)
-- Clustering key: follower_id
-- ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS user_followers (
  user_id     UUID,
  follower_id UUID,
  username    TEXT,
  followed_at TIMESTAMP,
  PRIMARY KEY (user_id, follower_id)
);

-- ----------------------------------------------------------
-- TABELA 4: user_following
-- Query: "Quem é que X segue?"
-- Partition key : user_id (o seguidor)
-- Clustering key: followee_id
-- ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS user_following (
  user_id     UUID,
  followee_id UUID,
  username    TEXT,
  followed_at TIMESTAMP,
  PRIMARY KEY (user_id, followee_id)
);

-- ----------------------------------------------------------
-- TABELA 5: notifications
-- Query: "Dar-me as notificações não lidas de X, mais recentes primeiro"
-- Partition key : user_id
-- Clustering key: created_at DESC, notification_id
-- ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS notifications (
  user_id         UUID,
  created_at      TIMESTAMP,
  notification_id UUID,
  type            TEXT,   -- 'like', 'comment', 'follow', 'mention'
  actor_id        UUID,
  actor_name      TEXT,
  post_id         UUID,
  message         TEXT,
  is_read         BOOLEAN,
  PRIMARY KEY (user_id, created_at, notification_id)
) WITH CLUSTERING ORDER BY (created_at DESC)
  AND default_time_to_live = 604800;  -- 7 dias de TTL

-- ----------------------------------------------------------
-- TABELA 6: post_likes_by_user
-- Query: "O utilizador X já deu like neste post?"
-- Partition key : post_id
-- Clustering key: user_id
-- ----------------------------------------------------------
CREATE TABLE IF NOT EXISTS post_likes_by_user (
  post_id    UUID,
  user_id    UUID,
  liked_at   TIMESTAMP,
  PRIMARY KEY (post_id, user_id)
);

-- ----------------------------------------------------------
-- DADOS DE TESTE
-- IDs fixos para facilitar testes cruzados com Redis/MongoDB
-- ----------------------------------------------------------

-- UUIDs de utilizadores (coincidem com os ObjectIds do MongoDB nos scripts de teste)
-- alice  : a0000000-0000-0000-0000-000000000001
-- bob    : b0000000-0000-0000-0000-000000000002
-- carol  : c0000000-0000-0000-0000-000000000003

-- Posts de alice na sua própria timeline
INSERT INTO user_posts (user_id, created_at, post_id, content, tags)
VALUES (
  a0000000-0000-0000-0000-000000000001,
  '2025-02-01 10:00:00+0000',
  11111111-0000-0000-0000-000000000001,
  'Primeiro post sobre MongoDB! #nosql #bigdata',
  ['nosql', 'bigdata']
);

INSERT INTO user_posts (user_id, created_at, post_id, content, tags)
VALUES (
  a0000000-0000-0000-0000-000000000001,
  '2025-02-02 09:00:00+0000',
  11111111-0000-0000-0000-000000000003,
  'Redis como cache muda tudo. #redis #performance',
  ['redis', 'performance']
);

-- Posts de bob
INSERT INTO user_posts (user_id, created_at, post_id, content, tags)
VALUES (
  b0000000-0000-0000-0000-000000000002,
  '2025-02-01 11:00:00+0000',
  11111111-0000-0000-0000-000000000002,
  'Cassandra é incrível para séries temporais. #cassandra',
  ['cassandra', 'timeseries']
);

-- Feed de bob (bob segue alice → posts de alice vão para o feed de bob)
INSERT INTO user_feed (follower_id, created_at, post_id, author_id, author_name, content, tags)
VALUES (
  b0000000-0000-0000-0000-000000000002,
  '2025-02-01 10:00:00+0000',
  11111111-0000-0000-0000-000000000001,
  a0000000-0000-0000-0000-000000000001,
  'alice',
  'Primeiro post sobre MongoDB! #nosql #bigdata',
  ['nosql', 'bigdata']
);

INSERT INTO user_feed (follower_id, created_at, post_id, author_id, author_name, content, tags)
VALUES (
  b0000000-0000-0000-0000-000000000002,
  '2025-02-02 09:00:00+0000',
  11111111-0000-0000-0000-000000000003,
  a0000000-0000-0000-0000-000000000001,
  'alice',
  'Redis como cache muda tudo. #redis #performance',
  ['redis', 'performance']
);

-- Feed de alice (alice segue bob e carol)
INSERT INTO user_feed (follower_id, created_at, post_id, author_id, author_name, content, tags)
VALUES (
  a0000000-0000-0000-0000-000000000001,
  '2025-02-01 11:00:00+0000',
  11111111-0000-0000-0000-000000000002,
  b0000000-0000-0000-0000-000000000002,
  'bob',
  'Cassandra é incrível para séries temporais. #cassandra',
  ['cassandra', 'timeseries']
);

-- Relações de follow
INSERT INTO user_followers (user_id, follower_id, username, followed_at)
VALUES (a0000000-0000-0000-0000-000000000001, b0000000-0000-0000-0000-000000000002, 'bob',   '2025-01-15 10:00:00+0000');
INSERT INTO user_followers (user_id, follower_id, username, followed_at)
VALUES (b0000000-0000-0000-0000-000000000002, a0000000-0000-0000-0000-000000000001, 'alice', '2025-01-16 10:00:00+0000');
INSERT INTO user_followers (user_id, follower_id, username, followed_at)
VALUES (c0000000-0000-0000-0000-000000000003, a0000000-0000-0000-0000-000000000001, 'alice', '2025-01-17 10:00:00+0000');

INSERT INTO user_following (user_id, followee_id, username, followed_at)
VALUES (b0000000-0000-0000-0000-000000000002, a0000000-0000-0000-0000-000000000001, 'alice', '2025-01-15 10:00:00+0000');
INSERT INTO user_following (user_id, followee_id, username, followed_at)
VALUES (a0000000-0000-0000-0000-000000000001, b0000000-0000-0000-0000-000000000002, 'bob',   '2025-01-16 10:00:00+0000');
INSERT INTO user_following (user_id, followee_id, username, followed_at)
VALUES (a0000000-0000-0000-0000-000000000001, c0000000-0000-0000-0000-000000000003, 'carol', '2025-01-17 10:00:00+0000');

-- Notificações para alice (bob deu like e carol começou a segui-la)
INSERT INTO notifications (user_id, created_at, notification_id, type, actor_id, actor_name, post_id, message, is_read)
VALUES (
  a0000000-0000-0000-0000-000000000001,
  '2025-02-01 12:00:00+0000',
  uuid(),
  'like',
  b0000000-0000-0000-0000-000000000002,
  'bob',
  11111111-0000-0000-0000-000000000001,
  'bob deu like no teu post',
  false
);
INSERT INTO notifications (user_id, created_at, notification_id, type, actor_id, actor_name, post_id, message, is_read)
VALUES (
  a0000000-0000-0000-0000-000000000001,
  '2025-02-01 13:00:00+0000',
  uuid(),
  'follow',
  c0000000-0000-0000-0000-000000000003,
  'carol',
  null,
  'carol começou a seguir-te',
  false
);

-- Like registado
INSERT INTO post_likes_by_user (post_id, user_id, liked_at)
VALUES (11111111-0000-0000-0000-000000000001, b0000000-0000-0000-0000-000000000002, '2025-02-01 12:00:00+0000');
INSERT INTO post_likes_by_user (post_id, user_id, liked_at)
VALUES (11111111-0000-0000-0000-000000000001, c0000000-0000-0000-0000-000000000003, '2025-02-01 12:30:00+0000');

-- =============================================================
-- QUERIES REPRESENTATIVAS (executar manualmente no cqlsh)
-- =============================================================

-- QUERY 1: Feed de bob (mais recentes primeiro — já garantido pelo CLUSTERING ORDER)
-- SELECT * FROM user_feed WHERE follower_id = b0000000-0000-0000-0000-000000000002 LIMIT 20;

-- QUERY 2: Posts de alice
-- SELECT * FROM user_posts WHERE user_id = a0000000-0000-0000-0000-000000000001;

-- QUERY 3: Notificações não lidas de alice
-- SELECT * FROM notifications WHERE user_id = a0000000-0000-0000-0000-000000000001 AND is_read = false ALLOW FILTERING;

-- QUERY 4: Seguidores de alice
-- SELECT * FROM user_followers WHERE user_id = a0000000-0000-0000-0000-000000000001;

-- QUERY 5: Bob já deu like no post 1?
-- SELECT * FROM post_likes_by_user WHERE post_id = 11111111-0000-0000-0000-000000000001 AND user_id = b0000000-0000-0000-0000-000000000002;

-- QUERY 6: Feed de bob com paginação (usando paging state no driver ou LIMIT+PAGING)
-- SELECT * FROM user_feed WHERE follower_id = b0000000-0000-0000-0000-000000000002 LIMIT 10;
