import Foundation

enum MinesLevel: String, CaseIterable {
    case easy, normal, hard

    var title: String { rawValue.uppercased() }

    var columns: Int { [.easy: 9, .normal: 16, .hard: 30][self]! }
    var rows: Int { self == .easy ? 9 : 16 }
    var mines: Int { [.easy: 10, .normal: 40, .hard: 99][self]! }
}

/// The rules of Minesweeper, without a board to look at.
struct Minefield {
    enum State {
        case ready, playing, won, lost
    }

    struct Cell {
        var mine = false
        var open = false
        var flagged = false
        var near = 0
    }

    let columns: Int, rows: Int, mines: Int
    private(set) var cells: [Cell]
    private(set) var state = State.ready
    /// The mine that was stepped on.
    private(set) var hit: Int?

    init(columns: Int, rows: Int, mines: Int) {
        self.columns = columns
        self.rows = rows
        // The first click opens nine cells that can't have one.
        self.mines = min(mines, columns * rows - 9)
        cells = [Cell](repeating: Cell(), count: columns * rows)
    }

    init(_ level: MinesLevel) {
        self.init(columns: level.columns, rows: level.rows, mines: level.mines)
    }

    var flags: Int { cells.reduce(0) { $0 + ($1.flagged ? 1 : 0) } }
    var over: Bool { state == .won || state == .lost }

    func neighbours(of i: Int) -> [Int] {
        let x = i % columns, y = i / columns
        var found: [Int] = []
        for dy in -1...1 {
            for dx in -1...1 where dx != 0 || dy != 0 {
                let nx = x + dx, ny = y + dy
                if nx >= 0, nx < columns, ny >= 0, ny < rows {
                    found.append(ny * columns + nx)
                }
            }
        }
        return found
    }

    /// Mines go down after the first click, so it never hits one and always opens up some room.
    private mutating func lay(awayFrom i: Int) {
        let safe = Set(neighbours(of: i) + [i])
        for m in cells.indices.filter({ !safe.contains($0) }).shuffled().prefix(mines) {
            cells[m].mine = true
        }
        for c in cells.indices {
            cells[c].near = neighbours(of: c).filter { cells[$0].mine }.count
        }
        state = .playing
    }

    /// Opens a cell and, if nothing is near it, everything around it. Returns what opened, and how many steps
    /// from the click each one was.
    mutating func open(_ i: Int) -> [(cell: Int, steps: Int)] {
        guard !over, !cells[i].open, !cells[i].flagged else {
            return []
        }
        if state == .ready {
            lay(awayFrom: i)
        }
        return spread(from: [i])
    }

    /// A click on an open number with that many flags around it opens the rest of its neighbours.
    mutating func chord(_ i: Int) -> [(cell: Int, steps: Int)] {
        let around = neighbours(of: i)
        guard state == .playing, cells[i].open, cells[i].near > 0,
              around.filter({ cells[$0].flagged }).count == cells[i].near else {
            return []
        }
        return spread(from: around.filter { !cells[$0].open && !cells[$0].flagged })
    }

    private mutating func spread(from start: [Int]) -> [(cell: Int, steps: Int)] {
        if let mine = start.first(where: { cells[$0].mine }) {
            hit = mine
            state = .lost
            cells[mine].open = true
            return [(mine, 0)]
        }
        var opened: [(cell: Int, steps: Int)] = []
        var queue = start.map { ($0, 0) }, next = 0
        while next < queue.count {
            let (c, steps) = queue[next]
            next += 1
            guard !cells[c].open, !cells[c].flagged else {
                continue
            }
            cells[c].open = true
            opened.append((c, steps))
            if cells[c].near == 0 {
                queue += neighbours(of: c).filter { !cells[$0].open }.map { ($0, steps + 1) }
            }
        }
        if cells.allSatisfy({ $0.open || $0.mine }) {
            state = .won
            for c in cells.indices where cells[c].mine {
                cells[c].flagged = true
            }
        }
        return opened
    }

    /// Returns whether anything changed.
    mutating func flag(_ i: Int) -> Bool {
        guard !over, !cells[i].open else {
            return false
        }
        cells[i].flagged.toggle()
        return true
    }
}
