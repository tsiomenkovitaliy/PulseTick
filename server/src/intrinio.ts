import EventEmitter from "events";
import WebSocket from "ws";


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
const WS_BATCH_MS = Number(process.env.WS_BATCH_MS ?? "200");
const BINANCE_WS_URL = process.env.BINANCE_WS_URL ?? "wss://stream.binance.com:9443/ws";
const BINANCE_REST_URL = process.env.BINANCE_REST_URL ?? "https://api.binance.com";
const DEFAULT_SYMBOLS = ["EURUSD", "BTCUSD"];

function floorToTf(ts: number, tfMs: number) {
  return Math.floor(ts / tfMs) * tfMs;
}

function iso(ts: number) {
  return new Date(ts).toISOString();
}

function timeframeToBinanceInterval(tfMs: number): string {
  const sec = Math.floor(tfMs / 1000);
  if (sec <= 60) return "1m";
  if (sec <= 180) return "3m";
  if (sec <= 300) return "5m";
  if (sec <= 900) return "15m";
  if (sec <= 1800) return "30m";
  if (sec <= 3600) return "1h";
  if (sec <= 7200) return "2h";
  if (sec <= 14400) return "4h";
  return "1d";
}

// Маппинг app symbol -> Binance spot symbol.
// UI продолжает жить в терминах EURUSD/BTCUSD.
const APP_TO_BINANCE: Record<string, string> = {
  BTCUSD: "BTCUSDT",
  EURUSD: "EURUSDT"
};

function toBinanceSymbol(appSymbol: string): string {
  const upper = appSymbol.toUpperCase();
  if (APP_TO_BINANCE[upper]) return APP_TO_BINANCE[upper];
  return upper;
}

function toAppSymbol(binanceSymbol: string): string {
  const upper = binanceSymbol.toUpperCase();
  for (const [app, bn] of Object.entries(APP_TO_BINANCE)) {
    if (bn === upper) return app;
  }
  return upper;
}

class RealtimeService extends EventEmitter {
  private subscribed = new Set<string>();
  private ws: WebSocket | null = null;
  private reconnectTimer?: NodeJS.Timeout;
  private isShuttingDown = false;

  // История свечей по символу (всегда доступна)
  private history = new Map<string, CandlePoint[]>();

  // Буфер тиков для батчинга (для WS сообщений типа {type:"ticks", updates:[...]})
  private tickBuffer = new Map<string, Tick>();
  private flushTimer?: NodeJS.Timeout;
  private isLoadingHistory = new Set<string>();

  constructor() {
    super();
    // Базовые пары сразу активны, чтобы сервер стримил данные
    // теми же символами, что и в iOS-приложении.
    for (const sym of DEFAULT_SYMBOLS) {
      this.subscribed.add(sym);
      void this.ensureHistory(sym);
    }
    this.connectWS();
  }

  private connectWS() {
    if (this.isShuttingDown) return;
    if (this.ws && (this.ws.readyState === WebSocket.OPEN || this.ws.readyState === WebSocket.CONNECTING)) return;

    console.log("🔌 Connecting to Binance WS...");
    const ws = new WebSocket(BINANCE_WS_URL);
    this.ws = ws;

    ws.on("open", () => {
      console.log("✅ Binance WS connected");
      this.resubscribeAll();
    });

    ws.on("message", (raw: WebSocket.RawData) => {
      try {
        const text = typeof raw === "string" ? raw : raw.toString();
        const parsed = JSON.parse(text);
        this.handleWSMessage(parsed);
      } catch (err) {
        this.emit("error", err);
      }
    });

    ws.on("error", (err) => {
      console.error("❌ Binance WS error:", err);
    });

    ws.on("close", () => {
      console.warn("⚠️ Binance WS disconnected");
      this.ws = null;
      if (!this.isShuttingDown) {
        this.scheduleReconnect();
      }
    });
  }

  private scheduleReconnect() {
    if (this.reconnectTimer) return;
    this.reconnectTimer = setTimeout(() => {
      this.reconnectTimer = undefined;
      this.connectWS();
    }, 1500);
  }

  private resubscribeAll() {
    if (!this.ws || this.ws.readyState !== WebSocket.OPEN) return;
    const params = Array.from(this.subscribed).map((s) => `${toBinanceSymbol(s).toLowerCase()}@trade`);
    if (params.length === 0) return;
    this.ws.send(JSON.stringify({ method: "SUBSCRIBE", params, id: Date.now() }));
  }

  private handleWSMessage(parsed: any) {
    // Binance subscription ack
    if (parsed && parsed.result === null) return;

    const data = parsed?.data ?? parsed;
    if (!data) return;

    // Trade payload example:
    // { e: 'trade', s: 'BTCUSDT', p: '43000.12', T: 1712345678901, ... }
    if (data.e === "trade" && data.s && data.p != null) {
      const tick: Tick = {
        symbol: toAppSymbol(String(data.s)),
        price: Number(data.p),
        ts: Number(data.T ?? Date.now())
      };
      this.ingestTickToHistory(tick);
      this.bufferTick(tick);
    }
  }

  async join(symbol: string) {
    const appSymbol = symbol.toUpperCase();
    this.subscribed.add(appSymbol);

    // Подтягиваем baseline history с Binance REST.
    await this.ensureHistory(appSymbol);

    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      const bnSymbol = toBinanceSymbol(appSymbol).toLowerCase();
      this.ws.send(JSON.stringify({
        method: "SUBSCRIBE",
        params: [`${bnSymbol}@trade`],
        id: Date.now()
      }));
    }
  }

  async leave(symbol: string) {
    const appSymbol = symbol.toUpperCase();
    this.subscribed.delete(appSymbol);

    if (this.ws && this.ws.readyState === WebSocket.OPEN) {
      const bnSymbol = toBinanceSymbol(appSymbol).toLowerCase();
      this.ws.send(JSON.stringify({
        method: "UNSUBSCRIBE",
        params: [`${bnSymbol}@trade`],
        id: Date.now()
      }));
    }
  }

  private async fetchHistoryFromBinance(symbol: string, limit = HISTORY_LIMIT): Promise<CandlePoint[]> {
    const interval = timeframeToBinanceInterval(TF_MS);
    const bnSymbol = toBinanceSymbol(symbol);
    const url = `${BINANCE_REST_URL}/api/v3/klines?symbol=${bnSymbol}&interval=${interval}&limit=${limit}`;
    const response = await fetch(url);
    if (!response.ok) {
      throw new Error(`Binance history failed for ${bnSymbol}: ${response.status}`);
    }
    const rows = await response.json() as Array<Array<any>>;
    return rows.map((row) => {
      const startTs = Number(row[0]);
      return {
        id: iso(startTs),
        start: iso(startTs),
        open: Number(row[1]),
        high: Number(row[2]),
        low: Number(row[3]),
        close: Number(row[4])
      };
    });
  }

  private async ensureHistory(symbol: string) {
    if (this.history.has(symbol)) return;
    if (this.isLoadingHistory.has(symbol)) return;
    this.isLoadingHistory.add(symbol);
    try {
      const points = await this.fetchHistoryFromBinance(symbol, HISTORY_LIMIT);
      this.history.set(symbol, points);
    } catch (err) {
      this.emit("error", err);
      // fallback пустой истории, чтобы REST /history не падал
      if (!this.history.has(symbol)) {
        this.history.set(symbol, []);
      }
    } finally {
      this.isLoadingHistory.delete(symbol);
    }
  }

  stopMock() {
    this.isShuttingDown = true;
    if (this.reconnectTimer) {
      clearTimeout(this.reconnectTimer);
      this.reconnectTimer = undefined;
    }
    if (this.ws) {
      try { this.ws.close(); } catch {}
      this.ws = null;
    }
    if (this.flushTimer) {
      clearInterval(this.flushTimer);
      this.flushTimer = undefined;
    }
  }

  /**
   * Гарантирует, что по символу уже есть история свечей.
   * Если символ новый — генерируем стартовую историю как random-walk.
   */
  private ingestTickToHistory(tick: Tick) {
    const arr = this.history.get(tick.symbol) ?? [];
    if (!this.history.has(tick.symbol)) {
      this.history.set(tick.symbol, arr);
    }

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
      this.flushTimer = setInterval(() => this.flushTicks(), WS_BATCH_MS);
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
    const appSymbol = symbol.toUpperCase();
    void this.ensureHistory(appSymbol);
    const arr = this.history.get(appSymbol) ?? [];
    return arr.slice(Math.max(0, arr.length - limit));
  }
}

export default new RealtimeService();
