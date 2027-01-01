/// The cheapest way to pair rows with columns (the Hungarian algorithm): the column
/// for each row, or nil for a row left over. Every row of `costs` is as long as the
/// others. As many pairs are made as fit, so mark a pair that mustn't be made with a
/// huge cost, and drop it afterwards.
func cheapestPairs(_ costs: [[Double]]) -> [Int?] {
    let rows = costs.count, columns = costs.first?.count ?? 0
    guard rows > 0, columns > 0 else { return Array(repeating: nil, count: rows) }
    if rows > columns {
        // It needs no more rows than columns, so turn it on its side.
        let turned = cheapestPairs((0..<columns).map { c in costs.map { $0[c] } })
        var result = [Int?](repeating: nil, count: rows)
        for (column, row) in turned.enumerated() { if let row { result[row] = column } }
        return result
    }
    // Rows and columns count from 1 here; 0 stands for none.
    var rowPrice = [Double](repeating: 0, count: rows + 1)
    var columnPrice = [Double](repeating: 0, count: columns + 1)
    var rowFor = [Int](repeating: 0, count: columns + 1)
    for row in 1...rows {
        rowFor[0] = row
        var column = 0
        var least = [Double](repeating: .infinity, count: columns + 1)
        var cameFrom = [Int](repeating: 0, count: columns + 1)
        var done = [Bool](repeating: false, count: columns + 1)
        repeat {
            done[column] = true
            let current = rowFor[column]
            var step = Double.infinity
            var next = 0
            for c in 1...columns where !done[c] {
                let cost = costs[current - 1][c - 1] - rowPrice[current] - columnPrice[c]
                if cost < least[c] { least[c] = cost; cameFrom[c] = column }
                if least[c] < step { step = least[c]; next = c }
            }
            for c in 0...columns {
                if done[c] { rowPrice[rowFor[c]] += step; columnPrice[c] -= step } else { least[c] -= step }
            }
            column = next
        } while rowFor[column] != 0
        while column != 0 {
            rowFor[column] = rowFor[cameFrom[column]]
            column = cameFrom[column]
        }
    }
    var result = [Int?](repeating: nil, count: rows)
    for c in 1...columns where rowFor[c] != 0 { result[rowFor[c] - 1] = c - 1 }
    return result
}
