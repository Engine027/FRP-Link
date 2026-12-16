import SwiftUI

/// The same pair of return paths is used at small sizes in the sidebar and on the app icon.
struct LinkMark: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 64, y: size.height / 64)
            let square = Path(roundedRect: CGRect(x: 0, y: 0, width: 64, height: 64), cornerRadius: 16, style: .continuous)
            context.fill(square, with: .linearGradient(Gradient(colors: [Color(red: 0.44, green: 0.49, blue: 1), Color(red: 0.25, green: 0.26, blue: 0.78)]), startPoint: .zero, endPoint: CGPoint(x: 56, y: 64)))
            var path = Path()
            path.move(to: CGPoint(x: 14, y: 34))
            path.addLine(to: CGPoint(x: 14, y: 29))
            path.addQuadCurve(to: CGPoint(x: 23, y: 20), control: CGPoint(x: 14, y: 20))
            path.addLine(to: CGPoint(x: 45, y: 20))
            path.move(to: CGPoint(x: 38, y: 13))
            path.addLine(to: CGPoint(x: 45, y: 20))
            path.addLine(to: CGPoint(x: 38, y: 27))
            let stroke = StrokeStyle(lineWidth: 5.5, lineCap: .round, lineJoin: .round)
            context.stroke(path, with: .color(.white), style: stroke)
            context.translateBy(x: 64, y: 64)
            context.rotate(by: .degrees(180))
            context.stroke(path, with: .color(Color(red: 0.47, green: 0.96, blue: 0.89)), style: stroke)
        }.aspectRatio(1, contentMode: .fit)
    }
}

struct LinkArtwork: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 380, y: size.height / 180)
            func polygon(_ points: [CGPoint], _ fill: Color, edge: Color? = nil) {
                var path = Path()
                path.addLines(points)
                path.closeSubpath()
                context.fill(path, with: .color(fill))
                if let edge { context.stroke(path, with: .color(edge), style: .init(lineWidth: 1.25, lineJoin: .round)) }
            }
            func dot(_ x: CGFloat, _ y: CGFloat, _ r: CGFloat, _ color: Color) {
                context.fill(Path(ellipseIn: CGRect(x: x-r, y: y-r, width: r*2, height: r*2)), with: .color(color))
            }
            func line(_ a: CGPoint, _ b: CGPoint, _ color: Color, _ width: CGFloat) {
                var path = Path()
                path.move(to: a); path.addLine(to: b)
                context.stroke(path, with: .color(color), style: .init(lineWidth: width, lineCap: .round))
            }
            let blue = Color(red: 0.36, green: 0.41, blue: 0.91)
            let deep = Color(red: 0.25, green: 0.28, blue: 0.72)
            let top = Color(red: 0.86, green: 0.89, blue: 1)
            let light = Color(red: 0.68, green: 0.74, blue: 1)
            let mint = Color(red: 0.26, green: 0.85, blue: 0.74)
            for i in 0..<23 {
                for j in 0..<10 {
                    let x = CGFloat(14+i*16), y = CGFloat(15+j*16)
                    let alpha = max(0, 0.24 - 0.20*pow((x-190)/184, 2) - 0.19*pow((y-88)/83, 2))
                    dot(x, y, 1.1, Color.link.opacity(alpha))
                }
            }
            func slab(_ x: CGFloat, _ y: CGFloat, w: CGFloat, h: CGFloat, depth: CGFloat, colors: [Color]) {
                let l = CGPoint(x: x-w,y: y), t = CGPoint(x: x,y: y-h), r = CGPoint(x: x+w,y: y), b = CGPoint(x: x,y: y+h)
                func down(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: p.y+depth) }
                polygon([l,b,down(b),down(l)], colors[1], edge: colors[1])
                polygon([b,r,down(r),down(b)], colors[2], edge: colors[2])
                polygon([l,t,r,b], colors[0], edge: colors[0])
            }
            for (x,y) in [(CGFloat(93),CGFloat(124)),(CGFloat(286),CGFloat(98))] {
                slab(x, y+10, w: 64, h: 30, depth: 1, colors: Array(repeating: Color.link.opacity(0.07), count: 3))
                slab(x, y, w: 60, h: 28, depth: 6, colors: [top.opacity(0.85), light, blue.opacity(0.7)])
            }
            var route = Path()
            route.move(to: CGPoint(x: 114, y: 109))
            route.addCurve(to: CGPoint(x: 272,y: 80), control1: CGPoint(x: 187,y: 157), control2: CGPoint(x: 194,y: 36))
            context.stroke(route, with: .color(.link.opacity(0.13)), style: .init(lineWidth: 10, lineCap: .round))
            context.stroke(route, with: .color(.link), style: .init(lineWidth: 2.4, lineCap: .round, dash: [4, 6]))
            dot(194, 95, 16, blue)
            context.draw(Text(Image(systemName: "arrow.left.arrow.right")).font(.system(size: 14, weight: .bold)).foregroundColor(.white), at: CGPoint(x: 194,y: 95))
            for k in 0...2 {
                let y = CGFloat(82 - k*20)
                slab(286, y, w: 37, h: 17, depth: 15, colors: [k == 2 ? light : top, blue, deep])
                for j in 0...2 { dot(CGFloat(255 + 5*j), y + CGFloat(9 + j*2), 1.45, j == 0 ? mint : .white.opacity(0.85)) }
                line(CGPoint(x: 296,y: y+19), CGPoint(x: 314,y: y+11), light.opacity(0.85), 2)
            }
            polygon([.init(x: 48,y: 120),.init(x: 80,y: 105),.init(x: 140,y: 131),.init(x: 107,y: 148)], blue, edge: deep)
            polygon([.init(x: 48,y: 117),.init(x: 80,y: 102),.init(x: 140,y: 128),.init(x: 107,y: 145)], light, edge: light)
            polygon([.init(x: 60,y: 116),.init(x: 82,y: 106),.init(x: 127,y: 126),.init(x: 106,y: 136)], blue.opacity(0.47))
            polygon([.init(x: 50,y: 117),.init(x: 45,y: 67),.init(x: 105,y: 93),.init(x: 110,y: 144)], deep, edge: deep)
            polygon([.init(x: 45,y: 67),.init(x: 49,y: 65),.init(x: 109,y: 91),.init(x: 105,y: 93)], light, edge: blue)
            polygon([.init(x: 105,y: 93),.init(x: 109,y: 91),.init(x: 114,y: 142),.init(x: 110,y: 144)], blue, edge: blue)
            polygon([.init(x: 54,y: 114),.init(x: 50,y: 74),.init(x: 100,y: 96),.init(x: 104,y: 136)], blue)
            line(.init(x: 67,y: 96),.init(x: 74,y: 105),.white, 3)
            line(.init(x: 74,y: 105),.init(x: 68,y: 108),.white, 3)
            line(.init(x: 80,y: 113),.init(x: 89,y: 117),mint, 3)
            for (x,y) in [(CGFloat(101),CGFloat(46)),(CGFloat(337),CGFloat(50)),(CGFloat(235),CGFloat(136))] {
                line(.init(x: x-3,y: y),.init(x: x+3,y: y),mint, 2)
                line(.init(x: x,y: y-3),.init(x: x,y: y+3),mint, 2)
            }
        }.frame(width: 380, height: 180).accessibilityHidden(true)
    }
}
