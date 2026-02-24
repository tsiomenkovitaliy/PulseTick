//
//  CandlesChartView.swift
//  PulseTick
//
//  Created by Vitalii Tsiomenko on 1/3/26.
//


import SwiftUI
import Charts
import Domain

struct CandlestickChartView: View {
    let candles: [Candle]

    var body: some View {
        Chart(candles) { c in
            // фитиль
            RuleMark(
                x: .value("Time", c.start),
                yStart: .value("Low", c.low),
                yEnd: .value("High", c.high)
            )

            // тело
            RectangleMark(
                x: .value("Time", c.start),
                yStart: .value("BodyLow", c.bodyLow),
                yEnd: .value("BodyHigh", c.bodyHigh),
                width: .fixed(6)
            )
            .foregroundStyle(c.isBull ? .green : .red)
        }
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 4))
        }
        .chartYAxis {
            AxisMarks(position: .leading)
        }
    }
}
