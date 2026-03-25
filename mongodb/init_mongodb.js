// =============================================================
// Mini Rede Social — MongoDB
// Script de inicialização: coleções, índices e dados de teste
// Executar: mongosh < init_mongodb.js
// =============================================================

use("social_db");

// ----------------------------------------------------------
// 1. COLEÇÃO: users
// ----------------------------------------------------------
db.createCollection("users", {
  validator: {
    $jsonSchema: {
      bsonType: "object",
      required: ["username", "email", "created_at"],
      properties: {
        username:    { bsonType: "string" },
        email:       { bsonType: "string" },
        bio:         { bsonType: "string" },
        avatar_url:  { bsonType: "string" },
        created_at:  { bsonType: "date" },
        updated_at:  { bsonType: "date" }
      }
    }
  }
});

db.users.createIndex({ username: 1 }, { unique: true });
db.users.createIndex({ email: 1 },    { unique: true });
db.users.createIndex({ created_at: -1 });

print("✓ Coleção 'users' criada com índices.");

// ----------------------------------------------------------
// 2. COLEÇÃO: posts
// ----------------------------------------------------------
db.createCollection("posts", {
  validator: {
    $jsonSchema: {
      bsonType: "object",
      required: ["user_id", "content", "created_at"],
      properties: {
        user_id:    { bsonType: "objectId" },
        content:    { bsonType: "string" },
        media_urls: { bsonType: "array" },
        tags:       { bsonType: "array" },
        likes_count:{ bsonType: "int" },
        created_at: { bsonType: "date" }
      }
    }
  }
});

db.posts.createIndex({ user_id: 1, created_at: -1 });
db.posts.createIndex({ tags: 1 });
db.posts.createIndex({ created_at: -1 });
db.posts.createIndex({ likes_count: -1 });

print("✓ Coleção 'posts' criada com índices.");

// ----------------------------------------------------------
// 3. COLEÇÃO: comments
// Comentários aninhados (1 nível) embebidos por post
// ----------------------------------------------------------
db.createCollection("comments", {
  validator: {
    $jsonSchema: {
      bsonType: "object",
      required: ["post_id", "user_id", "content", "created_at"],
      properties: {
        post_id:    { bsonType: "objectId" },
        user_id:    { bsonType: "objectId" },
        content:    { bsonType: "string" },
        created_at: { bsonType: "date" },
        replies: {
          bsonType: "array",
          items: {
            bsonType: "object",
            required: ["user_id", "content", "created_at"],
            properties: {
              user_id:    { bsonType: "objectId" },
              content:    { bsonType: "string" },
              created_at: { bsonType: "date" }
            }
          }
        }
      }
    }
  }
});

db.comments.createIndex({ post_id: 1, created_at: 1 });
db.comments.createIndex({ user_id: 1 });

print("✓ Coleção 'comments' criada com índices.");

// ----------------------------------------------------------
// 4. COLEÇÃO: likes
// Separada de posts para evitar conflitos de escrita concorrente
// ----------------------------------------------------------
db.createCollection("likes");
db.likes.createIndex({ post_id: 1, user_id: 1 }, { unique: true });
db.likes.createIndex({ user_id: 1 });
db.likes.createIndex({ created_at: -1 });

print("✓ Coleção 'likes' criada com índices.");

// ----------------------------------------------------------
// 5. COLEÇÃO: follows
// ----------------------------------------------------------
db.createCollection("follows");
db.follows.createIndex({ follower_id: 1, followee_id: 1 }, { unique: true });
db.follows.createIndex({ followee_id: 1 });
db.follows.createIndex({ created_at: -1 });

print("✓ Coleção 'follows' criada com índices.");

// ----------------------------------------------------------
// DADOS DE TESTE
// ----------------------------------------------------------

// Utilizadores
const user1 = db.users.insertOne({
  username:   "alice",
  email:      "alice@example.com",
  bio:        "Estudante de Big Data.",
  avatar_url: "https://example.com/alice.jpg",
  created_at: new Date("2025-01-10T10:00:00Z"),
  updated_at: new Date("2025-01-10T10:00:00Z")
});
const user2 = db.users.insertOne({
  username:   "bob",
  email:      "bob@example.com",
  bio:        "Engenheiro de dados.",
  avatar_url: "https://example.com/bob.jpg",
  created_at: new Date("2025-01-11T09:00:00Z"),
  updated_at: new Date("2025-01-11T09:00:00Z")
});
const user3 = db.users.insertOne({
  username:   "carol",
  email:      "carol@example.com",
  bio:        "Entusiasta de NoSQL.",
  avatar_url: "https://example.com/carol.jpg",
  created_at: new Date("2025-01-12T08:30:00Z"),
  updated_at: new Date("2025-01-12T08:30:00Z")
});

print("✓ Utilizadores inseridos.");

// Publicações
const post1 = db.posts.insertOne({
  user_id:     user1.insertedId,
  content:     "Primeiro post sobre MongoDB! #nosql #bigdata",
  media_urls:  [],
  tags:        ["nosql", "bigdata"],
  likes_count: NumberInt(0),
  created_at:  new Date("2025-02-01T10:00:00Z")
});
const post2 = db.posts.insertOne({
  user_id:     user2.insertedId,
  content:     "Cassandra é incrível para séries temporais. #cassandra",
  media_urls:  [],
  tags:        ["cassandra", "timeseries"],
  likes_count: NumberInt(0),
  created_at:  new Date("2025-02-01T11:00:00Z")
});
const post3 = db.posts.insertOne({
  user_id:     user1.insertedId,
  content:     "Redis como cache muda tudo. #redis #performance",
  media_urls:  [],
  tags:        ["redis", "performance"],
  likes_count: NumberInt(0),
  created_at:  new Date("2025-02-02T09:00:00Z")
});

print("✓ Posts inseridos.");

// Comentários
db.comments.insertOne({
  post_id:    post1.insertedId,
  user_id:    user2.insertedId,
  content:    "Concordo totalmente! MongoDB é muito flexível.",
  created_at: new Date("2025-02-01T10:30:00Z"),
  replies: [
    {
      user_id:    user1.insertedId,
      content:    "Sim! E os índices são poderosos.",
      created_at: new Date("2025-02-01T10:45:00Z")
    }
  ]
});
db.comments.insertOne({
  post_id:    post2.insertedId,
  user_id:    user3.insertedId,
  content:    "Especialmente com partition keys bem definidas!",
  created_at: new Date("2025-02-01T11:20:00Z"),
  replies:    []
});

print("✓ Comentários inseridos.");

// Likes
db.likes.insertMany([
  { post_id: post1.insertedId, user_id: user2.insertedId, created_at: new Date() },
  { post_id: post1.insertedId, user_id: user3.insertedId, created_at: new Date() },
  { post_id: post2.insertedId, user_id: user1.insertedId, created_at: new Date() }
]);
db.posts.updateOne({ _id: post1.insertedId }, { $set: { likes_count: NumberInt(2) } });
db.posts.updateOne({ _id: post2.insertedId }, { $set: { likes_count: NumberInt(1) } });

print("✓ Likes inseridos.");

// Follows
db.follows.insertMany([
  { follower_id: user1.insertedId, followee_id: user2.insertedId, created_at: new Date() },
  { follower_id: user1.insertedId, followee_id: user3.insertedId, created_at: new Date() },
  { follower_id: user2.insertedId, followee_id: user1.insertedId, created_at: new Date() }
]);

print("✓ Follows inseridos.");

// ----------------------------------------------------------
// QUERIES REPRESENTATIVAS (evidências)
// ----------------------------------------------------------
print("\n=== QUERY 1: Perfil do utilizador ===");
printjson(db.users.findOne({ username: "alice" }));

print("\n=== QUERY 2: Posts de alice ordenados por data ===");
const aliceId = db.users.findOne({ username: "alice" })._id;
db.posts.find({ user_id: aliceId }).sort({ created_at: -1 }).forEach(printjson);

print("\n=== QUERY 3: Posts com tag nosql ===");
db.posts.find({ tags: "nosql" }).forEach(printjson);

print("\n=== QUERY 4: Posts mais populares ===");
db.posts.find({}).sort({ likes_count: -1 }).limit(5).forEach(printjson);

print("\n=== QUERY 5: Comentários de um post ===");
db.comments.find({ post_id: post1.insertedId }).forEach(printjson);

print("\n=== QUERY 6: Seguidores de alice ===");
db.follows.find({ followee_id: aliceId }).count();

print("\n=== QUERY 7: explain() — uso do índice em posts ===");
printjson(db.posts.find({ user_id: aliceId }).sort({ created_at: -1 }).explain("executionStats").queryPlanner);

print("\n✅ MongoDB: inicialização completa.");
