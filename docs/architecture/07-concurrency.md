# Concurrency Model (Swift 5.9+)

## Основное правило
- UI state мутабелен только на MainActor
- ingest/aggregation выполняется в actor (не на MainActor)

## Компоненты
- CandleAggregator: actor
- CandleStore: actor (или внутри агрегатора)
- WebSocket stream: AsyncStream<Tick>
- ViewModel: получает AsyncSequence и публикует state

## Почему так
- Actor дает сериализацию мутаций (нет data races)
- AsyncSequence упрощает отмену (Task cancellation) при смене символа/таба
