# Modularization

## Цели
- ускорить сборку
- изолировать домен от UI/инфраструктуры
- обеспечить переиспользование (например RealtimeKit)

## Предложение модулей
- App (композиция)
- UI (screens/components)
- Presentation (ViewModels/Coordinators)
- Domain (entities/usecases/protocols)
- NetworkKit (REST)
- RealtimeKit (WS)
- AuthKit (tokens/refresh)
- PersistenceKit (cache/coredata если нужно)

## Правила зависимостей
UI -> Presentation -> Domain
Data/Infra -> Domain (implements ports)
Domain ни от кого не зависит
