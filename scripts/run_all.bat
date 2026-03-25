@echo off
:: =============================================================
:: Mini Rede Social — Script de arranque (Windows CMD/PowerShell)
:: Uso: run_all.bat [up|init|test|metrics|down|all]
:: =============================================================

SET CMD=%1
IF "%CMD%"=="" SET CMD=all

:: ------------------------------------------------------------------
:: UP
:: ------------------------------------------------------------------
IF "%CMD%"=="up" GOTO UP
IF "%CMD%"=="all" GOTO UP
GOTO CHECK_INIT

:UP
echo [STEP] A iniciar servicos com Docker Compose...
docker compose up -d
IF ERRORLEVEL 1 (echo [ERR] Falha ao iniciar contentores. & exit /b 1)
echo [INFO] Aguarda 90 segundos pelo Cassandra...
timeout /t 90 /nobreak
echo [OK] Servicos iniciados.

:CHECK_INIT
IF "%CMD%"=="init" GOTO INIT
IF "%CMD%"=="all" GOTO INIT
GOTO CHECK_TEST

:INIT
echo.
echo [STEP] A inicializar MongoDB...
docker exec social_mongodb mongosh social_db --file /scripts/mongodb/init_mongodb.js
IF ERRORLEVEL 1 (echo [ERR] Falha no MongoDB. & exit /b 1)
echo [OK] MongoDB inicializado.

echo.
echo [STEP] A inicializar Cassandra...
docker exec -i social_cassandra cqlsh --file /scripts/cassandra/init_cassandra.cql
IF ERRORLEVEL 1 (echo [ERR] Falha no Cassandra. & exit /b 1)
echo [OK] Cassandra inicializado.

echo.
echo [STEP] A inicializar Redis...
docker exec social_redis redis-cli FLUSHDB
docker exec social_redis redis-cli SET "session:sess-alice-001" "{\"user_id\":\"a0000000-0001\",\"username\":\"alice\"}" EX 1800
docker exec social_redis redis-cli SET "session:sess-bob-001" "{\"user_id\":\"b0000000-0002\",\"username\":\"bob\"}" EX 1800
docker exec social_redis redis-cli HSET "user:profile:a0000000-0001" username alice bio "Estudante de Big Data." followers 2 following 2
docker exec social_redis redis-cli EXPIRE "user:profile:a0000000-0001" 3600
docker exec social_redis redis-cli HSET "user:profile:b0000000-0002" username bob bio "Engenheiro de dados." followers 1 following 1
docker exec social_redis redis-cli EXPIRE "user:profile:b0000000-0002" 3600
docker exec social_redis redis-cli SET "post:likes:post-001" 2
docker exec social_redis redis-cli SET "post:likes:post-002" 1
docker exec social_redis redis-cli SET "post:likes:post-003" 0
docker exec social_redis redis-cli SADD "post:liked_by:post-001" "a0000000-0001" "b0000000-0002" "c0000000-0003"
docker exec social_redis redis-cli EXPIRE "post:liked_by:post-001" 86400
docker exec social_redis redis-cli SADD "post:liked_by:post-002" "a0000000-0001"
docker exec social_redis redis-cli EXPIRE "post:liked_by:post-002" 86400
docker exec social_redis redis-cli RPUSH "feed:b0000000-0002" "{\"post_id\":\"post-001\",\"author\":\"alice\",\"content\":\"Primeiro post sobre MongoDB!\",\"likes\":2}"
docker exec social_redis redis-cli RPUSH "feed:b0000000-0002" "{\"post_id\":\"post-003\",\"author\":\"alice\",\"content\":\"Redis como cache muda tudo.\",\"likes\":0}"
docker exec social_redis redis-cli LTRIM "feed:b0000000-0002" 0 99
docker exec social_redis redis-cli EXPIRE "feed:b0000000-0002" 900
docker exec social_redis redis-cli RPUSH "feed:a0000000-0001" "{\"post_id\":\"post-002\",\"author\":\"bob\",\"content\":\"Cassandra e incrivel.\",\"likes\":1}"
docker exec social_redis redis-cli LTRIM "feed:a0000000-0001" 0 99
docker exec social_redis redis-cli EXPIRE "feed:a0000000-0001" 900
docker exec social_redis redis-cli ZADD "ranking:top_posts" 2 "post-001" 1 "post-002" 0 "post-003"
docker exec social_redis redis-cli EXPIRE "ranking:top_posts" 3600
docker exec social_redis redis-cli LPUSH "notifications:a0000000-0001" "{\"type\":\"like\",\"actor\":\"bob\",\"msg\":\"bob deu like no teu post\",\"read\":false}"
docker exec social_redis redis-cli LPUSH "notifications:a0000000-0001" "{\"type\":\"follow\",\"actor\":\"carol\",\"msg\":\"carol comecou a seguir-te\",\"read\":false}"
docker exec social_redis redis-cli EXPIRE "notifications:a0000000-0001" 86400
docker exec social_redis redis-cli SADD "online:users" "a0000000-0001" "b0000000-0002"
docker exec social_redis redis-cli EXPIRE "online:users" 300
echo [OK] Redis inicializado.

:CHECK_TEST
IF "%CMD%"=="test" GOTO TEST
IF "%CMD%"=="all" GOTO TEST
GOTO CHECK_METRICS

:TEST
echo.
echo =================================================
echo  FLUXO 1: Criar utilizador (MongoDB)
echo =================================================
docker exec social_mongodb mongosh social_db --eval "db.users.insertOne({username:'dave',email:'dave@example.com',bio:'Novo utilizador.',avatar_url:'',created_at:new Date(),updated_at:new Date()}); printjson(db.users.findOne({username:'dave'}));"

echo.
echo =================================================
echo  FLUXO 2: Publicar post (MongoDB + Redis)
echo =================================================
docker exec social_mongodb mongosh social_db --eval "const u=db.users.findOne({username:'alice'}); const r=db.posts.insertOne({user_id:u._id,content:'Post de teste! #test',media_urls:[],tags:['test'],likes_count:NumberInt(0),created_at:new Date()}); print('Post criado: '+r.insertedId);"
docker exec social_redis redis-cli DEL "feed:b0000000-0002"
echo [INFO] Cache do feed de bob invalidada.

echo.
echo =================================================
echo  FLUXO 3: Ver feed temporal (Cassandra)
echo =================================================
docker exec social_cassandra cqlsh -e "USE social; SELECT follower_id, created_at, author_name, content FROM user_feed WHERE follower_id = b0000000-0000-0000-0000-000000000002 LIMIT 10;"

echo.
echo =================================================
echo  FLUXO 4: Like num post (Redis + MongoDB)
echo =================================================
docker exec social_redis redis-cli INCR "post:likes:post-001"
docker exec social_redis redis-cli SADD "post:liked_by:post-001" "d0000000-0004"
docker exec social_redis redis-cli ZINCRBY "ranking:top_posts" 1 "post-001"
docker exec social_mongodb mongosh social_db --eval "const r=db.posts.findOneAndUpdate({tags:'nosql'},{$inc:{likes_count:1}},{returnDocument:'after'}); print('likes_count: '+r.likes_count);"

echo.
echo =================================================
echo  FLUXO 5: Ver notificacoes (Cassandra)
echo =================================================
docker exec social_cassandra cqlsh -e "USE social; SELECT user_id, created_at, type, actor_name, message, is_read FROM notifications WHERE user_id = a0000000-0000-0000-0000-000000000001 LIMIT 10;"

echo.
echo =================================================
echo  FLUXO 6: Seguir utilizador (MongoDB + Cassandra)
echo =================================================
docker exec social_mongodb mongosh social_db --eval "const a=db.users.findOne({username:'alice'})._id; const c=db.users.findOne({username:'carol'})._id; const ex=db.follows.findOne({follower_id:a,followee_id:c}); if(!ex){db.follows.insertOne({follower_id:a,followee_id:c,created_at:new Date()}); print('alice segue carol.');} else {print('alice ja segue carol.');}"
docker exec social_cassandra cqlsh -e "USE social; INSERT INTO user_following (user_id, followee_id, username, followed_at) VALUES (a0000000-0000-0000-0000-000000000001, c0000000-0000-0000-0000-000000000003, 'carol', toTimestamp(now()));"

echo.
echo =================================================
echo  FLUXO 7: Verificar sessao com TTL (Redis)
echo =================================================
docker exec social_redis redis-cli GET "session:sess-alice-001"
docker exec social_redis redis-cli TTL "session:sess-alice-001"

echo.
echo [OK] Todos os fluxos executados.

:CHECK_METRICS
IF "%CMD%"=="metrics" GOTO METRICS
IF "%CMD%"=="all" GOTO METRICS
GOTO CHECK_DOWN

:METRICS
echo.
echo =================================================
echo  METRICAS MONGODB
echo =================================================
docker exec social_mongodb mongosh social_db --eval "print('users: '+db.users.countDocuments()); print('posts: '+db.posts.countDocuments()); print('comments: '+db.comments.countDocuments()); print('likes: '+db.likes.countDocuments()); print('follows: '+db.follows.countDocuments());"
docker exec social_mongodb mongosh social_db --eval "printjson(db.posts.getIndexes());"
docker exec social_mongodb mongosh social_db --eval "const a=db.users.findOne({username:'alice'})._id; const exp=db.posts.find({user_id:a}).sort({created_at:-1}).explain('executionStats'); print('Stage: '+exp.queryPlanner.winningPlan.stage); print('Docs examinados: '+exp.executionStats.totalDocsExamined); print('Docs retornados: '+exp.executionStats.totalDocsReturned);"

echo.
echo =================================================
echo  METRICAS REDIS
echo =================================================
docker exec social_redis redis-cli INFO memory
docker exec social_redis redis-cli INFO stats
docker exec social_redis redis-cli INFO keyspace
docker exec social_redis redis-cli ZREVRANGE "ranking:top_posts" 0 2 WITHSCORES
docker exec social_redis redis-cli KEYS *

echo.
echo =================================================
echo  METRICAS CASSANDRA
echo =================================================
docker exec social_cassandra cqlsh -e "USE social; DESCRIBE TABLES;"
docker exec social_cassandra cqlsh -e "USE social; SELECT COUNT(*) FROM user_feed;"
docker exec social_cassandra cqlsh -e "USE social; SELECT COUNT(*) FROM notifications;"
docker exec social_cassandra cqlsh -e "USE social; SELECT COUNT(*) FROM user_posts;"

:CHECK_DOWN
IF "%CMD%"=="down" GOTO DOWN
GOTO END

:DOWN
echo [STEP] A parar e remover containers...
docker compose down -v
echo [OK] Servicos parados.

:END
echo.
echo [OK] Script concluido.
