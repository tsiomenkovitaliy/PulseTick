//
//  ChartViewport.swift
//  PulseTick
//
//  Created by Vitalii Tsiomenko on 2/21/26.
//


import SwiftUI
import Domain

/// Состояние вьюпорта графика (что видно и как масштабировано)
struct ChartViewport: Equatable {
    /// Индекс первой видимой свечи
    var startIndex: Int = 0
    /// Сколько свечей видно (чем меньше — тем больше зум)
    var visibleCount: Int = 60

    /// Вертикальный сдвиг цены (в “ценовых” единицах)
    var yOffset: Double = 0

    /// Вертикальный зум (1 = авто, >1 = приблизили, <1 = отдалили)
    var yZoom: Double = 1.0
}