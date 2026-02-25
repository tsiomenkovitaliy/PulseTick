import "dotenv/config";
import Fastify from "fastify";
import jwt from "@fastify/jwt";
import { WebSocketServer } from "ws";
import { randomUUID } from "node:crypto";
import Redis from "ioredis";
const app = Fastify({ logger: true });
// ====== Конфиг ======
const JWT_SECRET = "dev-secret-change-me";
const ACCESS_TTL_SECONDS = 30; // маленький TTL чтобы быстро тестить refresh
const WS_UNAUTHORIZED_CLOSE_CODE = 4401;
const HOST = process.env.HOST ?? "0.0.0.0";
const PORT = Number(process.env.PORT ?? "8080");
// ====== In-memory “БД” (для демо) ======
const users = {
    emilys: { password: "emilyspass", user: { id: "u1", username: "emilys" } }
};
// ====== Redis (refresh tokens) ======
const REDIS_HOST = process.env.REDIS_HOST ?? "127.0.0.1";
const REDIS_PORT = Number(process.env.REDIS_PORT ?? "6379");
const REFRESH_TTL_SECONDS = Number(process.env.REFRESH_TTL_SECONDS ?? String(3 * 24 * 3600)); // default 3 days
const redis = new Redis({ host: REDIS_HOST, port: REDIS_PORT });
let isRedisReady = false;
redis.on("error", (err) => {
    isRedisReady = false;
    if (app && typeof app.log !== "undefined")
        app.log.error("Redis error:", err);
    else
        console.error("Redis error:", err);
});
redis.on("connect", () => {
    if (app && typeof app.log !== "undefined")
        app.log.info("Redis connecting...");
    else
        console.log("Redis connecting...");
});
redis.on("ready", () => {
    isRedisReady = true;
    if (app && typeof app.log !== "undefined")
        app.log.info("Redis ready");
    else
        console.log("Redis ready");
});
redis.on("end", () => {
    isRedisReady = false;
    if (app && typeof app.log !== "undefined")
        app.log.warn("Redis connection closed");
    else
        console.warn("Redis connection closed");
});
try {
    await redis.ping();
    console.log("Connected to Redis at", REDIS_HOST + ":" + REDIS_PORT);
}
catch (err) {
    console.error("Failed to connect to Redis:", err);
}
// In-memory fallback when Redis is not available (keeps behavior in dev)
const inMemoryRefresh = new Map();
const TokenRepository = {
    async setRefreshToken(userId, token) {
        if (isRedisReady) {
            try {
                await redis.set(`refresh:${token}`, userId, "EX", REFRESH_TTL_SECONDS);
                return;
            }
            catch (err) {
                app.log.error("Redis set failed, falling back to memory:", err);
            }
        }
        // fallback
        const expiresAt = Date.now() + REFRESH_TTL_SECONDS * 1000;
        inMemoryRefresh.set(token, { userId, expiresAt });
    },
    async deleteRefreshToken(token) {
        if (isRedisReady) {
            try {
                await redis.del(`refresh:${token}`);
            }
            catch (err) {
                app.log.error("Redis del failed, deleting from memory too:", err);
            }
        }
        inMemoryRefresh.delete(token);
    },
    async verifyRefreshToken(token) {
        if (isRedisReady) {
            try {
                const userId = await redis.get(`refresh:${token}`);
                if (!userId)
                    return null;
                return { userId };
            }
            catch (err) {
                app.log.error("Redis get failed, trying memory fallback:", err);
            }
        }
        const rec = inMemoryRefresh.get(token);
        if (!rec)
            return null;
        if (Date.now() > rec.expiresAt) {
            inMemoryRefresh.delete(token);
            return null;
        }
        return { userId: rec.userId };
    }
};
// ====== JWT ======
await app.register(jwt, { secret: JWT_SECRET });
function issueAccessToken(user) {
    const token = app.jwt.sign({ sub: user.id, username: user.username }, { expiresIn: ACCESS_TTL_SECONDS });
    return { token, expiresInSeconds: ACCESS_TTL_SECONDS };
}
async function issueRefreshToken(user) {
    const token = randomUUID();
    await TokenRepository.setRefreshToken(user.id, token);
    return token;
}
async function verifyRefreshToken(token) {
    return await TokenRepository.verifyRefreshToken(token);
}
// ====== REST: login ======
app.post("/auth/login", async (req, reply) => {
    const body = req.body;
    const row = users[body.username];
    if (!row || row.password !== body.password) {
        return reply.code(401).send({ error: "invalid_credentials" });
    }
    const { token: accessToken, expiresInSeconds } = issueAccessToken(row.user);
    const refreshToken = await issueRefreshToken(row.user);
    return {
        accessToken,
        refreshToken,
        expiresInSeconds,
        user: row.user
    };
});
// ====== REST: refresh ======
app.post("/auth/refresh", async (req, reply) => {
    const body = req.body;
    const rec = await verifyRefreshToken(body.refreshToken);
    if (!rec)
        return reply.code(401).send({ error: "invalid_refresh" });
    const user = Object.values(users).find(x => x.user.id === rec.userId)?.user;
    if (!user)
        return reply.code(401).send({ error: "invalid_refresh" });
    // Ротация refresh токена
    await TokenRepository.deleteRefreshToken(body.refreshToken);
    const newRefreshToken = await issueRefreshToken(user);
    const { token: accessToken, expiresInSeconds } = issueAccessToken(user);
    return { accessToken, refreshToken: newRefreshToken, expiresInSeconds };
});
// ====== REST: me ======
app.get("/auth/me", async (req, reply) => {
    try {
        const auth = req.headers.authorization ?? "";
        const token = auth.startsWith("Bearer ") ? auth.slice(7) : "";
        const payload = app.jwt.verify(token);
        return { id: payload.sub, username: payload.username };
    }
    catch {
        return reply.code(401).send({ error: "unauthorized" });
    }
});
// ====== REST: history ======
app.get("/history", async (req, reply) => {
    // Require auth
    try {
        const auth = req.headers.authorization ?? "";
        const token = auth.startsWith("Bearer ") ? auth.slice(7) : "";
        app.jwt.verify(token);
    }
    catch {
        return reply.code(401).send({ error: "unauthorized" });
    }
    const symbol = req.query?.symbol;
    const limit = Number(req.query?.limit ?? 100);
    if (!symbol || typeof symbol !== "string")
        return reply.code(400).send({ error: "missing_symbol" });
    const arr = candlesHistory.get(symbol) ?? [];
    const start = Math.max(0, arr.length - limit);
    const slice = arr.slice(start);
    return { points: slice };
});
// ====== Запуск HTTP сервера ======
await app.listen({ port: PORT, host: HOST });
import RealtimeService from "./intrinio";
// ====== WebSocket ======
const wss = new WebSocketServer({ server: app.server, path: "/realtime" });
// Track connected clients to broadcast ticks
const clients = new Set();
// In-memory history store for ticks (per-symbol)
const MAX_HISTORY = Number(process.env.MAX_HISTORY ?? "1000");
const history = new Map();
// Candles
const CANDLE_BUCKET_SECONDS = Number(process.env.CANDLE_BUCKET_SECONDS ?? "60");
const CANDLE_BUCKET_MS = CANDLE_BUCKET_SECONDS * 1000;
const currentCandle = new Map();
const candlesHistory = new Map();
function send(ws, obj) {
    ws.send(JSON.stringify(obj));
}
function mockPrice(sym) {
    const base = sym === "BTCUSD" ? 43000 : 1.08;
    const noise = (Math.random() - 0.5) * (sym === "BTCUSD" ? 200 : 0.002);
    return +(base + noise).toFixed(sym === "BTCUSD" ? 2 : 5);
}
wss.on("connection", (ws, request) => {
    const auth = request.headers["authorization"] ?? "";
    const token = typeof auth === "string" && auth.startsWith("Bearer ") ? auth.slice(7) : "";
    let payload;
    try {
        payload = app.jwt.verify(token);
    }
    catch {
        ws.close(WS_UNAUTHORIZED_CLOSE_CODE, "unauthorized");
        return;
    }
    const state = { userId: payload.sub, symbols: new Set(["EURUSD", "BTCUSD"]) };
    // add to clients set
    clients.add({ ws, state });
    // ensure RealtimeService subscribed to initial symbols
    Array.from(state.symbols).forEach(sym => RealtimeService.join(sym));
    ws.on("message", (raw) => {
        try {
            const msg = JSON.parse(raw.toString());
            if (msg.type === "subscribe" && Array.isArray(msg.symbols)) {
                msg.symbols.forEach((s) => {
                    if (!state.symbols.has(s)) {
                        state.symbols.add(s);
                        RealtimeService.join(s);
                    }
                });
                send(ws, { type: "subscribed", symbols: Array.from(state.symbols) });
            }
            if (msg.type === "unsubscribe" && Array.isArray(msg.symbols)) {
                msg.symbols.forEach((s) => {
                    if (state.symbols.has(s)) {
                        state.symbols.delete(s);
                        RealtimeService.leave(s);
                    }
                });
                send(ws, { type: "subscribed", symbols: Array.from(state.symbols) });
            }
        }
        catch {
            // игнор
        }
    });
    ws.on("close", () => {
        clients.forEach(c => { if (c.ws === ws)
            clients.delete(c); });
    });
    send(ws, { type: "hello", userId: state.userId, symbols: Array.from(state.symbols) });
});
// Broadcast ticks from RealtimeService to subscribed clients (batched per flush)
RealtimeService.on("ticks", (batch) => {
    if (!batch || batch.length === 0)
        return;
    const updatesByClient = new Map();
    for (const tick of batch) {
        // store in per-symbol history
        const arr = history.get(tick.symbol) ?? [];
        arr.push(tick);
        if (arr.length > MAX_HISTORY)
            arr.shift();
        history.set(tick.symbol, arr);
        console.log("📊 Tick received:", tick, "History size:", arr.length);
        // --- Candle aggregation ---
        try {
            const bucketStart = Math.floor(tick.ts / CANDLE_BUCKET_MS) * CANDLE_BUCKET_MS;
            const existing = currentCandle.get(tick.symbol);
            if (!existing || existing.startMs !== bucketStart) {
                // finalize previous candle if exists
                if (existing) {
                    const candle = {
                        id: new Date(existing.startMs).toISOString(),
                        start: new Date(existing.startMs).toISOString(),
                        open: existing.open,
                        high: existing.high,
                        low: existing.low,
                        close: existing.close
                    };
                    const ch = candlesHistory.get(tick.symbol) ?? [];
                    ch.push(candle);
                    if (ch.length > MAX_HISTORY)
                        ch.shift();
                    candlesHistory.set(tick.symbol, ch);
                    console.log("🕯️ Candle created:", candle, "Candles history size:", ch.length);
                    // broadcast candle to clients subscribed to the symbol
                    for (const c of clients) {
                        if (c.state.symbols.has(tick.symbol)) {
                            try {
                                c.ws.send(JSON.stringify({ type: "candle", candle }));
                            }
                            catch { }
                        }
                    }
                }
                // start new candle with this tick price
                currentCandle.set(tick.symbol, {
                    startMs: bucketStart,
                    open: tick.price,
                    high: tick.price,
                    low: tick.price,
                    close: tick.price
                });
            }
            else {
                // update current candle
                existing.high = Math.max(existing.high, tick.price);
                existing.low = Math.min(existing.low, tick.price);
                existing.close = tick.price;
                currentCandle.set(tick.symbol, existing);
            }
        }
        catch {
            // ignore candle errors
        }
        // group updates per client
        for (const c of clients) {
            if (c.state.symbols.has(tick.symbol)) {
                if (!updatesByClient.has(c.ws))
                    updatesByClient.set(c.ws, []);
                updatesByClient.get(c.ws).push(tick);
            }
        }
    }
    // send a single ticks message per client, containing updates по нескольким символам
    for (const [ws, updates] of updatesByClient) {
        if (updates.length === 0)
            continue;
        try {
            ws.send(JSON.stringify({ type: "ticks", updates }));
        }
        catch { }
    }
});
app.log.info(`PulseTick server listening on http://localhost:${PORT} and ws://localhost:${PORT}/realtime`);
