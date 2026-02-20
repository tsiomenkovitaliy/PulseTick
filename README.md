# PulseTick (iOS) — Real-time Trading Education App

iOS-приложение для обучения трейдингу криптовалютами: real-time котировки, свечной/линейный график, ордер-флоу (demo), история сделок.  
Проект демонстрирует **архитектуру уровня Senior iOS**, работу с **WebSocket real-time потоками**, устойчивую авторизацию (access/refresh) и оптимизацию UI под высокую частоту обновлений.

> Backend в репозитории используется как **dev/mock** для локального запуска и отладки. Фокус проекта — **iOS**.

---

## Highlights (что важно как Senior)
- **Real-time WebSocket feed** с подписками/отписками на инструменты
- **REST snapshot + WS deltas** (история графика + живые обновления)
- **Reconnect & resubscribe** (устойчивость к потере сети)
- **Performance-first рендер графика**: batch/coalescing обновлений, минимизация перерисовок
- **Reliable auth**: refresh token rotation, retry на 401, Keychain storage
- **Архитектура**: MVVM (+ UseCases/Repositories), модульность, тестируемость

---

## Tech Stack (iOS)
- **Swift:** 5.9+ (Swift Concurrency: `async/await`, `actors`, `AsyncStream`)
- **UI:** SwiftUI / UIKit (укажи фактическое)
- **Networking:** URLSession (REST) + WebSocket (Socket.IO или ws — укажи)
- **Storage:** (Core Data/Cache/RingBuffer — укажи)
- **CI:** (Codemagic/GitHub Actions — укажи)
- **Tests:** XCTest (Domain/Repository/State machine)

---

## App Architecture (Senior level)

### High-level layers
- **UI Layer** — отображение состояния + user intents (максимально «тонкий» слой)
- **Presentation (ViewModel)** — владеет `State`, обрабатывает intents, оркестрирует use cases
- **Domain (UseCases)** — бизнес-операции (чистая логика, тестируемая)
- **Data (Repositories)** — единая точка доступа к данным (REST/WS/cache)
- **Infra** — клиенты REST/WS, парсинг, backoff, reachability

---

## Modularity (как масштабировать проект)
Рекомендуемая декомпозиция (SPM packages или группы модулей):

### `Core`
- общие типы (Symbol/Timeframe), утилиты, логирование, environment

### `Networking`
- REST client, WebSocket client, DTO, политики retry/backoff

### `Auth`
- Keychain storage
- AuthRepository: login/refresh
- Auth pipeline: `401 -> refresh -> retry`

### `PriceFeed`
- PriceFeedRepository: единый интерфейс для real-time
- reconnect state machine
- coalescing/batching в `AsyncStream<ChartBatch>`

### `Chart`
- преобразования данных под график
- ring buffer для видимого окна
- адаптеры: candles/line

### `Features/Trading`
- TradingViewModel / TradingState
- UseCases: initial snapshot, connect+subscribe, place/close order

### `Features/History`
- история сделок, детали, синк

> Ключ: **Feature-модули** не знают деталей WebSocket/REST — только абстракции репозиториев.

---

## Data Flow (REST snapshot + WS deltas)
1) Экран запрашивает **initial snapshot** через REST (история свечей/точек)  
2) Подключается к WS, выполняет **handshake** (symbols/timeframe/depth)  
3) Получает **delta updates** (ticks/candles)  
4) Обновления агрегируются и применяются к UI батчами

---

## Real-time Performance Strategy (критично для графиков)
Чтобы UI не лагал при высокой частоте обновлений:

- Репозиторий выдаёт не “каждый тик”, а **`ChartBatch`** (например, 100–250мс окно)
- ViewModel применяет **`apply(batch)`** один раз на батч
- Хранится **ring buffer** только для нужного окна (видимый диапазон)
- По возможности обновляем только:
  - текущую свечу
  - и закрытую свечу при смене бакета

---

## Reliability Strategy (reconnect)
State machine (идеология):
- Disconnected → Connecting → Subscribed → Recovering → (Subscribed | Degraded)
- При reconnect:
  - resubscribe на текущие символы
  - восстановление контекста экрана (выбранный символ/таймфрейм)
- При деградации (если нужно):
  - fallback на REST polling (опционально)

---

## Security / Auth
- Access token живёт мало → refresh rotation
- Хранение токенов: **Keychain**
- На 401:
  - refresh
  - повтор запроса
  - при ошибке — logout и очистка токенов

---

## Getting Started (iOS)

### Requirements
- Xcode: (укажи)
- iOS: (укажи)
- Swift: 5.9+

### Setup
1) Открыть проект в Xcode
2) Указать `BASE_URL` и `WS_URL` (Debug конфиг)
3) Run

> Секреты не коммитим: `.xcconfig` / `Secrets.plist` в `.gitignore`.

---

## Local dev backend (optional)
Backend нужен только для локальной проверки real-time.
- Запуск: `cd server && npm i && npm run dev`
- REST: `http://localhost:8080`
- WS: `ws://localhost:8080/realtime`

---

## Testing (что показывает senior-уровень)
Рекомендуемый набор тестов:
- UseCases: snapshot merge / delta apply
- PriceFeedRepository: batching/coalescing
- reconnect state machine: сценарии потери сети
- Auth refresh flow: 401 -> refresh -> retry
- дедуп/порядок событий (если есть seqId)

---

## Project Notes / Future Improvements
- `seqId/resumeToken` для борьбы с пропусками/дубликатами WS событий
- DevHUD: FPS/latency/dropped updates
- расширение модульности через SPM (per-feature packages)

---

## Author
Vitalii Tsiomenko  
GitHub: https://github.com/tsiomenkovitaliy
