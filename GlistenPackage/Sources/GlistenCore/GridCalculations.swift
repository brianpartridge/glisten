//
//  GridCalculations.swift
//  Glisten
//

import Foundation

public enum GridCalculations {
    public static func gridDimensions(totalTiles: Int, aspectRatio: Double) -> (columns: Int, rows: Int) {
        let idealRows = sqrt(Double(totalTiles) / aspectRatio)
        let rows = max(1, Int(round(idealRows)))
        let columns = max(1, Int(round(Double(totalTiles) / Double(rows))))
        return (columns, rows)
    }
}
