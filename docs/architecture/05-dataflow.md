# Data Flow

## Проблема, которую предотвращаем
“После получения истории все сбрасывается” — классический конфликт:
- history приходит позже и перезаписывает уже обновленные realtime свечи
- UI получает несогласованный массив свечей из разных источников

## Решение: Single Stream + Merge Policy
1) History загружается и кладется как baseline в CandleStore
2) Realtime тики всегда инкрементально "ingest" в тот же store
3) UI подписывается только на store-стрим (а не на отдельные источники)

## Merge policy (пример)
- History: setBaseline(symbol, candles, revision)
- Realtime: ingest(tick) обновляет текущую свечу или добавляет новую
- Если history пришла позже:
  - baseline применяется, но realtime события после baseline-revision переигрываются (или baseline не затирает более новые свечи)

## Почему так
- Один источник правды упрощает reasoning и тесты
- Убирает гонки между REST и WS
