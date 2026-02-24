# ADR-0004: WebSocket Aggregation with Actor

## Status
Accepted

## Decision
CandleAggregator actor принимает Tick и обновляет CandleStore, UI слушает store.

## Why
- сериализация мутаций
- стабильный UI без гонок
