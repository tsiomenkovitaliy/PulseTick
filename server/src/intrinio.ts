import EventEmitter from "events";
import { promises as dns } from "dns";

const INTRINIO_KEY = process.env.INTRINIO_ACCESS_KEY;
const INTRINIO_PROVIDER = process.env.INTRINIO_PROVIDER ?? "iex";
const INTRINIO_MAX_RETRY = Number(process.env.INTRINIO_MAX_RETRY ?? "10");

console.log("🔑 INTRINIO_KEY:", INTRINIO_KEY || "NOT SET (using mock)");

export type Tick = { symbol: string; price: number; ts: number };

class RealtimeService extends EventEmitter {
  private subscribed = new Set<string>();
  private mockInterval?: NodeJS.Timeout;
  private client: any | null = null;

  constructor() {
    super();
    // if (INTRINIO_KEY) {
      this.initClient();
    // } else {
    //   this.startMock();
    // }
  }

  private async initClient() {
    // quick DNS check: if realtime.intrinio.com doesn't resolve, skip attempting real client
    // try {
    //   await dns.lookup("realtime.intrinio.com");
    // } catch (dnsErr) {
    //   console.error("Intrinio host not resolvable, using mock service:", dnsErr && (dnsErr.message || dnsErr));
    //   this.startMock();
    //   return;
    // }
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
        this.emit("tick", tick);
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
        this.emit("tick", tick);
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

    this.mockInterval = setInterval(() => {
      const now = Date.now();
      const symbolsToEmit = this.subscribed.size > 0 ? Array.from(this.subscribed) : defaultSymbols;
      for (const sym of symbolsToEmit) {
        const tick: Tick = { symbol: sym, price: mockPrice(sym), ts: now };
        this.emit("tick", tick);
      }
    }, 1000);
    
    console.log("🚀 Mock service started with default symbols:", defaultSymbols);
  }

  stopMock() {
    if (this.mockInterval) clearInterval(this.mockInterval);
  }
}

export default new RealtimeService();
