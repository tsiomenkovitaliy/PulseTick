# Testing Strategy

## Unit
- CandleAggregator: ingest + boundary cases (смена минуты, пропуски)
- Auth refresh coordinator: один refresh, очередь ожидания
- Merge policy: history + realtime

## Integration
- Repository: history + ws stream на моках
- ViewModel: получает candles stream и обновляет state

## UI
- snapshot/visual regression для Chart
