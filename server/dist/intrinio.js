import EventEmitter from "events";
const INTRINIO_KEY = process.env.INTRINIO_ACCESS_KEY;
const INTRINIO_PROVIDER = process.env.INTRINIO_PROVIDER ?? "iex";
const INTRINIO_MAX_RETRY = Number(process.env.INTRINIO_MAX_RETRY ?? "10");
console.log("🔑 INTRINIO_KEY:", INTRINIO_KEY || "NOT SET (using mock)");
const TF_MS = Number(process.env.HISTORY_TIMEFRAME_MS ?? "60000"); // 1m
const HISTORY_LIMIT = Number(process.env.HISTORY_LIMIT ?? "300");
function floorToTf(ts, tfMs) {
    return Math.floor(ts / tfMs) * tfMs;
}
function iso(ts) {
    return new Date(ts).toISOString();
}
function normalizeProvider(providerRaw) {
    const v = providerRaw.trim().toUpperCase();
    if (v === "IEX")
        return "IEX";
    if (v === "REALTIME")
        return "REALTIME";
    if (v === "DELAYED_SIP")
        return "DELAYED_SIP";
    if (v === "NASDAQ_BASIC")
        return "NASDAQ_BASIC";
    if (v === "CBOE_ONE")
        return "CBOE_ONE";
    if (v === "EQUITIES_EDGE")
        return "EQUITIES_EDGE";
    return "IEX";
}
function normalizeTimestampToMs(value) {
    const n = Number(value);
    if (!Number.isFinite(n) || n <= 0)
        return Date.now();
    // Intrinio может присылать timestamp в наносекундах.
    if (n > 1e15)
        return Math.floor(n / 1e6);
    // Иногда встречаются микросекунды.
    if (n > 1e12)
        return Math.floor(n / 1e3);
    // Миллисекунды.
    return Math.floor(n);
}
class RealtimeService extends EventEmitter {
    subscribed = new Set();
    mockInterval;
    client = null;
    // История свечей по символу (всегда доступна)
    history = new Map();
    // Буфер тиков для батчинга (для WS сообщений типа {type:"ticks", updates:[...]})
    tickBuffer = new Map();
    flushTimer;
    constructor() {
        super();
        if (INTRINIO_KEY) {
            this.initClient();
        }
        else {
            console.warn("No INTRINIO_KEY provided. Starting mock realtime service.");
            this.startMock();
        }
    }
    async initClient() {
        try {
            const mod = await import("intrinio-realtime");
            const RealtimeClient = mod.default || mod.RealtimeClient;
            if (!RealtimeClient)
                throw new Error("RealtimeClient not found in intrinio-realtime module");
            // Актуальная схема из новой документации Intrinio Node SDK:
            // new RealtimeClient(accessKey, onTrade, onQuote, config)
            this.client = new RealtimeClient(INTRINIO_KEY, this.handleTrade.bind(this), this.handleQuote.bind(this), {
                provider: normalizeProvider(INTRINIO_PROVIDER),
                tradesOnly: false,
                isPublicKey: false,
                delayed: false
            });
            console.log("✅ Intrinio client initialized (node sdk)");
            // re-subscribe any existing symbols
            for (const s of this.subscribed) {
                try {
                    this.client.join(s);
                }
                catch { }
            }
        }
        catch (err) {
            console.error("Failed to init Intrinio client, falling back to mock:", err);
            this.startMock();
        }
    }
    async join(symbol) {
        this.subscribed.add(symbol);
        // чтобы /history всегда был доступен сразу после подписки
        this.ensureHistory(symbol);
        if (this.client && typeof this.client.join === "function") {
            try {
                this.client.join(symbol);
                return;
            }
            catch (err) {
                this.emit("error", err);
            }
        }
    }
    async leave(symbol) {
        this.subscribed.delete(symbol);
        if (this.client && typeof this.client.leave === "function") {
            try {
                this.client.leave(symbol);
            }
            catch (err) {
                this.emit("error", err);
            }
        }
    }
    handleTrade(trade) {
        try {
            const sym = trade && (trade.Symbol || trade.symbol || trade.ticker || trade.t);
            const price = trade && (trade.Price || trade.price || trade.p || (trade.last && trade.last.price));
            const ts = normalizeTimestampToMs(trade && (trade.Timestamp || trade.timestamp));
            if (sym && price != null) {
                const tick = { symbol: String(sym), price: Number(price), ts };
                this.ingestTickToHistory(tick);
                this.bufferTick(tick);
            }
        }
        catch (err) {
            this.emit("error", err);
        }
    }
    handleQuote(q) {
        try {
            const sym = q && (q.Symbol || q.symbol || q.ticker || q.s);
            // derive price: use last price, else midpoint of bid/ask
            let price = null;
            if (q) {
                if (q.last && q.last.price)
                    price = q.last.price;
                else if (q.Price != null)
                    price = Number(q.Price);
                else if (q.price != null)
                    price = Number(q.price);
                else if (q.p != null)
                    price = Number(q.p);
                else if (q.best_bid && q.best_ask)
                    price = (Number(q.best_bid) + Number(q.best_ask)) / 2;
                else if (q.bid && q.ask)
                    price = (Number(q.bid) + Number(q.ask)) / 2;
            }
            const ts = normalizeTimestampToMs(q && (q.Timestamp || q.timestamp));
            if (sym && price != null) {
                const tick = { symbol: String(sym), price: Number(price), ts };
                this.ingestTickToHistory(tick);
                this.bufferTick(tick);
            }
        }
        catch (err) {
            this.emit("error", err);
        }
    }
    startMock() {
        const mockPrice = (sym) => {
            const base = sym === "BTCUSD" ? 43000 : 1.08;
            const noise = (Math.random() - 0.5) * (sym === "BTCUSD" ? 200 : 0.002);
            return +(base + noise).toFixed(sym === "BTCUSD" ? 2 : 5);
        };
        // Default to these symbols if none subscribed yet
        const defaultSymbols = ["EURUSD", "BTCUSD"];
        // Подготовим историю заранее, чтобы /history работал сразу
        for (const s of defaultSymbols)
            this.ensureHistory(s);
        this.mockInterval = setInterval(() => {
            const now = Date.now();
            const symbolsToEmit = this.subscribed.size > 0 ? Array.from(this.subscribed) : defaultSymbols;
            for (const sym of symbolsToEmit) {
                const tick = { symbol: sym, price: mockPrice(sym), ts: now };
                this.ingestTickToHistory(tick);
                this.bufferTick(tick);
            }
        }, 1000);
        console.log("🚀 Mock service started with default symbols:", defaultSymbols);
    }
    stopMock() {
        if (this.mockInterval)
            clearInterval(this.mockInterval);
        if (this.flushTimer) {
            clearInterval(this.flushTimer);
            this.flushTimer = undefined;
        }
    }
    /**
     * Гарантирует, что по символу уже есть история свечей.
     * Если символ новый — генерируем стартовую историю как random-walk.
     */
    ensureHistory(symbol) {
        if (this.history.has(symbol))
            return;
        const now = Date.now();
        const end = floorToTf(now, TF_MS);
        const points = [];
        // База для разных инструментов
        const base = symbol === "BTCUSD" ? 43000 : 1.08;
        const noiseAmp = symbol === "BTCUSD" ? 120 : 0.0015;
        // Генерим HISTORY_LIMIT свечей назад
        let lastClose = base;
        for (let i = HISTORY_LIMIT - 1; i >= 0; i--) {
            const startTs = end - i * TF_MS;
            const open = lastClose;
            const delta = (Math.random() - 0.5) * noiseAmp;
            const close = +(open + delta);
            const high = +Math.max(open, close) + Math.abs((Math.random() - 0.5) * noiseAmp * 0.6);
            const low = +Math.min(open, close) - Math.abs((Math.random() - 0.5) * noiseAmp * 0.6);
            const startISO = iso(startTs);
            points.push({
                id: startISO,
                start: startISO,
                open: +open.toFixed(symbol === "BTCUSD" ? 2 : 5),
                high: +high.toFixed(symbol === "BTCUSD" ? 2 : 5),
                low: +low.toFixed(symbol === "BTCUSD" ? 2 : 5),
                close: +close.toFixed(symbol === "BTCUSD" ? 2 : 5)
            });
            lastClose = close;
        }
        this.history.set(symbol, points);
    }
    /**
     * Обновляет in-memory свечи на основе тика.
     */
    ingestTickToHistory(tick) {
        this.ensureHistory(tick.symbol);
        const arr = this.history.get(tick.symbol);
        const bucketStart = floorToTf(tick.ts, TF_MS);
        const bucketISO = iso(bucketStart);
        const last = arr[arr.length - 1];
        // Если тик попал в ту же минуту — обновляем последнюю свечу
        if (last && last.start === bucketISO) {
            last.high = Math.max(last.high, tick.price);
            last.low = Math.min(last.low, tick.price);
            last.close = tick.price;
            return;
        }
        // Если тик в новой минуте — добавляем новую свечу
        const prevClose = last ? last.close : tick.price;
        const point = {
            id: bucketISO,
            start: bucketISO,
            open: prevClose,
            high: tick.price,
            low: tick.price,
            close: tick.price
        };
        arr.push(point);
        // Обрезаем историю
        if (arr.length > HISTORY_LIMIT) {
            this.history.set(tick.symbol, arr.slice(arr.length - HISTORY_LIMIT));
        }
    }
    /**
     * Батчинг: складываем последний тик по символу и периодически флашим одним событием.
     */
    bufferTick(tick) {
        this.tickBuffer.set(tick.symbol, tick);
        if (!this.flushTimer) {
            const flushEveryMs = Number(process.env.WS_BATCH_MS ?? "200");
            this.flushTimer = setInterval(() => this.flushTicks(), flushEveryMs);
        }
    }
    flushTicks() {
        if (this.tickBuffer.size === 0)
            return;
        const updates = Array.from(this.tickBuffer.values());
        this.tickBuffer.clear();
        // Совместимость: оставляем старое событие tick (по одному) если кто-то слушает.
        for (const t of updates) {
            this.emit("tick", t);
        }
        // Новое: батч-событие, чтобы сервер мог отправлять всем клиентам сразу массив updates.
        this.emit("ticks", updates);
    }
    /**
     * Возвращает историю свечей для REST /history.
     */
    getHistory(symbol, limit = HISTORY_LIMIT) {
        this.ensureHistory(symbol);
        const arr = this.history.get(symbol) ?? [];
        return arr.slice(Math.max(0, arr.length - limit));
    }
}
export default new RealtimeService();
