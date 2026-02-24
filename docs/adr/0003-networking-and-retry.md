# ADR-0003: Networking + 401 Retry

## Status
Accepted

## Decision
NetworkClient не делает refresh сам. RefreshCoordinator в AuthKit.
На 401: запрос → AuthKit refresh → retry один раз.

## Why
- единая точка контроля auth
- избегаем циклов и лавины refresh
