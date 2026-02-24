# C4: Components (iOS)

## UI
- Screens: Auth, Market, Chart, Settings
- Navigation: Coordinator / Router

## Presentation
- ChartViewModel: подписки на candle stream выбранного символа
- MarketViewModel: список символов + last price

## Domain
- UseCase: ObserveCandles(symbol)
- UseCase: LoadHistory(symbol, range)
- UseCase: ManageSubscriptions(symbols)
- Entities: Tick, Candle, Symbol

## Data
- CandleRepository (protocol)
- NetworkClient (REST)
- WebSocketClient (realtime)
- CandleStore (in-memory cache by symbol)
- TokenStore (Keychain)
