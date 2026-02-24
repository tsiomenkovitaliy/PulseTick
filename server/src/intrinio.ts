import EventEmitter from "events";
import { promises as dns } from "dns";

const INTRINIO_KEY = process.env.INTRINIO_ACCESS_KEY;
const INTRINIO_PROVIDER = process.env.INTRINIO_PROVIDER ?? "iex";
const INTRINIO_MAX_RETRY = Number(process.env.INTRINIO_MAX_RETRY ?? "10");

console.log("🔑 INTRINIO_KEY:", INTRINIO_KEY || "NOT SET (using mock)");


export type Tick = { symbol: string; price: number; ts: number };

export type CandlePoint = {
  id: string;      // ISO start
  start: string;   // ISO start
  open: number;
  high: number;
  low: number;
  close: number;
};

const TF_MS = Number(process.env.HISTORY_TIMEFRAME_MS ?? "60000"); // 1m
const HISTORY_LIMIT = Number(process.env.HISTORY_LIMIT ?? "300");

function floorToTf(ts: number, tfMs: number) {
  return Math.floor(ts / tfMs) * tfMs;
}

function iso(ts: number) {
  return new Date(ts).toISOString();
}

class RealtimeService extends EventEmitter {
  private subscribed = new Set<string>();
  private mockInterval?: NodeJS.Timeout;
  private client: any | null = null;

  // История свечей по символу (всегда доступна)
  private history = new Map<string, CandlePoint[]>();

  // Буфер тиков для батчинга (для WS сообщений типа {type:"ticks", updates:[...]})
  private tickBuffer = new Map<string, Tick>();
  private flushTimer?: NodeJS.Timeout;

  constructor() {
    super();
    if (INTRINIO_KEY) {
      this.initClient();
    } else {
      console.warn("No INTRINIO_KEY provided. Starting mock realtime service.");
      this.startMock();
    }
  }

  private async initClient() {
    // quick DNS check: if realtime.intrinio.com doesn't resolve, skip attempting real client
    try {
      await dns.lookup("realtime.intrinio.com");
    } catch (dnsErr: any) {
      console.error(
        "Intrinio host not resolvable, using mock service:",
        dnsErr?.message || dnsErr
      );
      this.startMock();
      return;
    }
    try {
      const mod = await import("intrinio-realtime");
      const RealtimeClient = mod.default || mod.RealtimeClient;
      if (!RealtimeClient) throw new Error("RealtimeClient not found in intrinio-realtime module");

      // Try the common accessKey constructor first: (accessKey, onTrade, onQuote, config)
      try {
        this.client = new RealtimeClient(
          INTRINIO_KEY,
          this.handleTrade.bind(this),
          this.handleQuote.bind(this),
          {
            provider: INTRINIO_PROVIDER,
            tradesOnly: false,
            delayed: false
          }
        );
        console.log("✅ Intrinio client initialized (accessKey constructor)");
      } catch (err1) {
        console.warn("Intrinio accessKey constructor failed:", err1 && (err1.message || err1));

        // Fallback: try options-object constructor (some versions expect an options object)
        try {
          this.client = new RealtimeClient({
            username: INTRINIO_KEY,
            password: INTRINIO_KEY,
            accessKey: INTRINIO_KEY,
            provider: INTRINIO_PROVIDER,
            on_trade: this.handleTrade.bind(this),
            on_quote: this.handleQuote.bind(this),
            tradesOnly: false,
            delayed: false
          });
          console.log("✅ Intrinio client initialized (options-object constructor)");
        } catch (err2) {
          console.warn("Intrinio options-object constructor failed:", err2 && (err2.message || err2));
          throw err2 || err1;
        }
      }

      // re-subscribe any existing symbols
      for (const s of this.subscribed) {
        try { this.client.join(s); } catch {}
      }
    } catch (err) {
      console.error("Failed to init Intrinio client, falling back to mock:", err);
      this.startMock();
    }
  }

  async join(symbol: string) {
    this.subscribed.add(symbol);
    // чтобы /history всегда был доступен сразу после подписки
    this.ensureHistory(symbol);
    if (this.client && typeof this.client.join === "function") {
      try {
        this.client.join(symbol);
        return;
      } catch (err) {
        this.emit("error", err);
      }
    }
  }

  async leave(symbol: string) {
    this.subscribed.delete(symbol);
    if (this.client && typeof this.client.leave === "function") {
      try {
        this.client.leave(symbol);
      } catch (err) {
        this.emit("error", err);
      }
    }
  }

  private handleTrade(trade: any) {
    try {
      const sym = trade && (trade.ticker || trade.symbol || trade.t);
      const price = trade && (trade.price || trade.p || (trade.last && trade.last.price));
      const ts = trade && (trade.timestamp || Date.now());
      if (sym && price != null) {
        const tick: Tick = { symbol: String(sym), price: Number(price), ts: Number(ts) };
        this.ingestTickToHistory(tick);
        this.bufferTick(tick);
      }
    } catch (err) {
      this.emit("error", err);
    }
  }

  private handleQuote(q: any) {
    try {
      const sym = q && (q.ticker || q.symbol || q.s);
      // derive price: use last price, else midpoint of bid/ask
      let price: number | null = null;
      if (q) {
        if (q.last && q.last.price) price = q.last.price;
        else if (q.price) price = q.price;
        else if (q.p) price = q.p;
        else if (q.best_bid && q.best_ask) price = (Number(q.best_bid) + Number(q.best_ask)) / 2;
        else if (q.bid && q.ask) price = (Number(q.bid) + Number(q.ask)) / 2;
      }
      const ts = q && (q.timestamp || Date.now());
      if (sym && price != null) {
        const tick: Tick = { symbol: String(sym), price: Number(price), ts: Number(ts) };
        this.ingestTickToHistory(tick);
        this.bufferTick(tick);
      }
    } catch (err) {
      this.emit("error", err);
    }
  }

  private startMock() {
    const mockPrice = (sym: string) => {
      const base = sym === "BTCUSD" ? 43000 : 1.08;
      const noise = (Math.random() - 0.5) * (sym === "BTCUSD" ? 200 : 0.002);
      return +(base + noise).toFixed(sym === "BTCUSD" ? 2 : 5);
    };

    // Default to these symbols if none subscribed yet
    const defaultSymbols = ["EURUSD", "BTCUSD"];
    // Подготовим историю заранее, чтобы /history работал сразу
    for (const s of defaultSymbols) this.ensureHistory(s);

    this.mockInterval = setInterval(() => {
      const now = Date.now();
      const symbolsToEmit = this.subscribed.size > 0 ? Array.from(this.subscribed) : defaultSymbols;
      for (const sym of symbolsToEmit) {
        const tick: Tick = { symbol: sym, price: mockPrice(sym), ts: now };
        this.ingestTickToHistory(tick);
        this.bufferTick(tick);
      }
    }, 1000);
    
    console.log("🚀 Mock service started with default symbols:", defaultSymbols);
  }

  stopMock() {
    if (this.mockInterval) clearInterval(this.mockInterval);
    if (this.flushTimer) {
      clearInterval(this.flushTimer);
      this.flushTimer = undefined;
    }
  }

  /**
   * Гарантирует, что по символу уже есть история свечей.
   * Если символ новый — генерируем стартовую историю как random-walk.
   */
  private ensureHistory(symbol: string) {
    if (this.history.has(symbol)) return;

    const now = Date.now();
    const end = floorToTf(now, TF_MS);
    const points: CandlePoint[] = [];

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
  private ingestTickToHistory(tick: Tick) {
    this.ensureHistory(tick.symbol);
    const arr = this.history.get(tick.symbol)!;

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
    const point: CandlePoint = {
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
  private bufferTick(tick: Tick) {
    this.tickBuffer.set(tick.symbol, tick);
    if (!this.flushTimer) {
      const flushEveryMs = Number(process.env.WS_BATCH_MS ?? "200");
      this.flushTimer = setInterval(() => this.flushTicks(), flushEveryMs);
    }
  }

  private flushTicks() {
    if (this.tickBuffer.size === 0) return;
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
  public getHistory(symbol: string, limit = HISTORY_LIMIT): CandlePoint[] {
    this.ensureHistory(symbol);
    const arr = this.history.get(symbol) ?? [];
    return arr.slice(Math.max(0, arr.length - limit));
  }
}

export default new RealtimeService();
