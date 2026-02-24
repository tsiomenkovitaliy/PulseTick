# Security & Auth

## Token storage
- Access/Refresh tokens в Keychain
- В памяти держать только access для быстрого доступа (optional)

## Refresh pipeline
- Один refresh одновременно (mutex/actor)
- Все запросы при 401 ждут refresh результата, затем retry
- Лимит ретраев, защита от бесконечного цикла

## Почему так
- Убирает “refresh storm”
- Делает поведение предсказуемым и тестируемым
