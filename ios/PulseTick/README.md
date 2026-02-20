# PulseTick (iOS)

## Структура
- App/ — точка входа, сцена, роутинг верхнего уровня
- DI/ — сборка зависимостей (Composition Root)
- UI/ — экраны, компоненты, тема
- Resources/ — ассеты/локализации (если нужно)
- Support/ — константы, утилиты
- Models/ — модели уровня приложения (не доменные)

## SwiftPM пакеты
Лежат в: `../Packages/PulseTickKit`

Подключение:
Xcode -> Project -> Package Dependencies -> Add Local... -> Packages/PulseTickKit
