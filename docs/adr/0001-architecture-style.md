# ADR-0001: Architecture Style (MVVM + Ports/Adapters)

## Status
Accepted

## Context
Нужно разделить UI, домен и инфраструктуру, снизить связанность.

## Decision
Используем MVVM в Presentation + Ports/Adapters (Domain protocols).

## Consequences
+ тестируемость
+ замена инфраструктуры без переписывания домена
- чуть больше кода/абстракций
