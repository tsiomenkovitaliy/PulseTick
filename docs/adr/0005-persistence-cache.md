# ADR-0005: Cache Strategy

## Status
Proposed

## Decision
In-memory cache по символам. Диск (CoreData/SQLite) опционально при росте объема.

## Why
- для трейдинга важнее latency, чем долговременное хранение
- диск добавляем только при реальной потребности
