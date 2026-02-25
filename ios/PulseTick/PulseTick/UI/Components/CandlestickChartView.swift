//
//  CandlestickChartView.swift
//  PulseTick
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//

import SwiftUI
import Charts
import Domain

/// Свечной график на Swift Charts.
///
/// Цель: поведение ближе к Binance/TradingView — видимое окно свечей заполняет всю ширину.
/// Для этого используем X как *индекс свечи* (дискретная ось), а не Date напрямую.
struct CandlestickChartView: View {
    let candles: [Candle]
    /// Вызывается, когда пользователь доскроллил к левому краю (старые данные) —
    /// можно дозагрузить историю (infinite scroll).
    var onReachStart: (() -> Void)? = nil

    /// Сколько свечей показывать в видимом окне.
    /// Меняй (или привяжи к жесту zoom), чтобы получить «зум».
    @State private var visibleCount: Int = 40

    /// Позиция скролла по X (индекс в double, так требует Charts)
    @State private var scrollX: Double = 0

    /// Для pinch-zoom: храним предыдущее значение масштаба, чтобы менять visibleCount постепенно.
    @State private var lastMagnification: CGFloat = 1.0

    var body: some View {
        Chart {
            ForEach(Array(candles.enumerated()), id: \.offset) { idx, c in
                // Фитиль
                RuleMark(
                    x: .value("Index", idx),
                    yStart: .value("Low", c.low),
                    yEnd: .value("High", c.high)
                )
                .foregroundStyle(c.isBull ? .green : .red)

                // Тело: фиксированная ширина, оставляем небольшой зазор (~3pt) между свечами
                RectangleMark(
                    x: .value("Index", idx),
                    yStart: .value("BodyLow", c.bodyLow),
                    yEnd: .value("BodyHigh", c.bodyHigh),
                    width: .fixed(6)
                )
                .foregroundStyle(c.isBull ? .green : .red)
            }
        }
        // ✅ Дискретная X шкала (индекс) + скролл
        .chartScrollableAxes(.horizontal)
        .chartXVisibleDomain(length: Double(max(10, min(visibleCount, candles.count))))
        .chartScrollPosition(x: $scrollX)
        // ✅ Заполняем всю ширину плотнее (убираем лишний padding графика)
        .chartXScale(range: .plotDimension(padding: 0))
        .chartPlotStyle { plotArea in
            plotArea
                .padding(.horizontal, 3)
        }
        // ✅ Динамическая Y шкала по видимым свечам
        .chartYScale(domain: yDomain)

        .chartXAxis {
            AxisMarks(values: xAxisValues) { value in
                AxisGridLine()
                AxisTick()
                AxisValueLabel {
                    if let idx = value.as(Int.self), candles.indices.contains(idx) {
                        Text(Self.timeFormatter.string(from: candles[idx].start))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .chartYAxis {
            // Как у Binance — шкала справа. Если хочешь слева, поменяй на `.leading`.
            AxisMarks(position: .trailing)
        }
        .contentShape(Rectangle())
        .gesture(
            MagnificationGesture()
                .onChanged { value in
                    let delta = value / lastMagnification
                    lastMagnification = value

                    // pinch-in (delta < 1) => zoom-in => меньше свечей видно
                    // pinch-out (delta > 1) => zoom-out => больше свечей видно
                    let current = Double(visibleCount)
                    let proposed = Int((current / Double(delta)).rounded())

                    // Ограничения, чтобы график выглядел адекватно
                    let minCount = 10
                    let maxCount = max(10, min(300, candles.count))

                    visibleCount = max(minCount, min(maxCount, proposed))

                    // Держим «правый край» при изменении масштаба
                    if candles.count > visibleCount {
                        scrollX = Double(max(0, candles.count - visibleCount))
                    } else {
                        scrollX = 0
                    }
                }
                .onEnded { _ in
                    lastMagnification = 1.0
                }
        )
        .onAppear {
            // По умолчанию показываем «правый край» (последние свечи)
            if candles.count > visibleCount {
                scrollX = Double(max(0, candles.count - visibleCount))
            } else {
                scrollX = 0
            }
            print("🟢 Chart appeared")
        }
        .onChange(of: candles.count) { _, _ in
            // Простой follow-mode: держим правый край.
            // Если свечей стало меньше, корректируем scrollX.
            if candles.count > visibleCount {
                scrollX = Double(max(0, candles.count - visibleCount))
            } else {
                scrollX = 0
            }
        }
        .onChange(of: scrollX) { old, new in
            // Если пользователь приблизился к левому краю — триггерим дозагрузку истории.
            guard old != new else { return }
            if new <= 1, let onReachStart {
                onReachStart()
            }
        }
    }

    // MARK: - Y Domain (видимый диапазон)

    private var yDomain: ClosedRange<Double> {
        let visible = visibleSlice
        guard !visible.isEmpty else { return 0...1 }

        var minP = visible.map(\.low).min() ?? 0
        var maxP = visible.map(\.high).max() ?? 1
        if minP == maxP { maxP = minP + 1 }

        // небольшой паддинг по Y, чтобы свечи не упирались в края
        let pad = (maxP - minP) * 0.08
        return (minP - pad)...(maxP + pad)
    }

    private var visibleSlice: ArraySlice<Candle> {
        guard !candles.isEmpty else { return [] }
        let start = max(0, min(Int(scrollX.rounded(.down)), max(0, candles.count - 1)))
        let end = min(candles.count, start + max(1, min(visibleCount, candles.count)))
        return candles[start..<end]
    }

    // MARK: - X Axis values

    /// Подбираем значения оси так, чтобы подписи не налезали.
    private var xAxisValues: [Int] {
        guard candles.count > 0 else { return [] }

        let start = max(0, Int(scrollX.rounded(.down)))
        let end = min(candles.count - 1, start + max(1, visibleCount) - 1)
        let count = end - start + 1

        // Хотим примерно 4-6 подписей как в Binance
        let desired = 5
        let step = max(1, count / desired)

        return stride(from: start, through: end, by: step).map { $0 }
    }

    // MARK: - Formatters

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = .current
        f.dateFormat = "HH:mm"
        return f
    }()
}

private extension Candle {
    var isBull: Bool { close >= open }
    var bodyLow: Double { min(open, close) }
    var bodyHigh: Double { max(open, close) }
}
