# Observability

## Логи
- уровни: debug/info/warn/error
- корреляция: requestId, symbol, wsConnectionId

## Метрики (если есть)
- ws reconnect count
- message rate (ticks/sec)
- dropped frames / UI update rate
- latency history load

## Crash reports
- захват контекста: выбранный symbol, network status
