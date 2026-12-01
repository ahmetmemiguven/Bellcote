import CoreGraphics

enum AvatarStackLayout {
    static func step(size: CGFloat) -> CGFloat { (size / 2).rounded() }

    static func width(count: Int, size: CGFloat) -> CGFloat {
        size + step(size: size) * CGFloat(max(0, count - 1))
    }

    static func index(forX x: CGFloat, count: Int, size: CGFloat) -> Int? {
        guard count > 0, x >= 0, x < width(count: count, size: size) else { return nil }
        return min(count - 1, Int(x / step(size: size)))
    }

    static func drawOrder(count: Int, focus: Int?) -> [Int] {
        let all = Array(0..<max(0, count))
        guard let focus, all.contains(focus) else { return all }
        return all.filter { $0 != focus } + [focus]
    }

    static func moved(focus: Int?, by delta: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let base = focus ?? (count - 1)
        return min(max(base + delta, 0), count - 1)
    }
}
