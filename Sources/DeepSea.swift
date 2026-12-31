import SwiftUI

struct DeepSea: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation(minimumInterval:0.033,paused:reduced)) { clock in
            Canvas { c, size in
                let t = reduced ? 1.5 : clock.date.timeIntervalSince(start)
                draw(&c,size,t)
            }
        }.frame(width:540,height:340)
        .task {
            do { try await Task.sleep(nanoseconds:7_000_000_000); dismiss() }
            catch { return }
        }
        .overlay(alignment:.topTrailing) {
            Button { dismiss() } label: { Image(systemName:"xmark.circle.fill").font(.title2).foregroundStyle(.white) }
                .buttonStyle(.plain).keyboardShortcut(.cancelAction).padding()
        }
    }
    private func draw(_ c: inout GraphicsContext,_ size:CGSize,_ t:Double) {
        let w = size.width, h = size.height
        let blue = Color(red:0.01,green:0.14,blue:0.26)
        c.fill(Path(CGRect(origin:.zero,size:size)),with:.linearGradient(Gradient(colors:[.teal,blue,.black]),startPoint:.init(x:65,y:-70),endPoint:.init(x:185,y:h)))
        for i in 0..<7 {
            let x = Double(i)*52 + 12*sin(t*0.4+Double(i))
            var ray = Path()
            ray.move(to:.init(x:x,y:0))
            ray.addLine(to:.init(x:x+130,y:h))
            ray.addLine(to:.init(x:x+190,y:h))
            ray.closeSubpath()
            c.fill(ray,with:.linearGradient(Gradient(colors:[.cyan.opacity(0.12),.clear]),startPoint:.zero,endPoint:.init(x:0,y:h)))
        }
        for i in 1...105 {
            let n = Double(i), r = 1+n.truncatingRemainder(dividingBy:4)
            let x = (n*73).truncatingRemainder(dividingBy:w)+sin(t+n)*6
            let y = h-(n*31+t*r*4).truncatingRemainder(dividingBy:h)
            c.stroke(Path(ellipseIn:CGRect(x:x,y:y,width:r,height:r)),with:.color(.cyan.opacity(0.38)),lineWidth:0.8)
        }
        for i in 0...45 {
            let n = Double(i), x = n*13
            var weed = Path()
            weed.move(to:.init(x:x,y:h))
            weed.addQuadCurve(to:.init(x:x+12*sin(t+n),y:h-32-26*cos(n*4)),control:.init(x:x-10,y:h-19))
            c.stroke(weed,with:.color(.teal.opacity(0.26)),lineWidth:4)
        }
        let flight = min(1,max(0,(t-3.1)/3.9))
        let turn = min(1,max(0,(t-2.45)/0.9))
        let speed = flight*flight
        let x = w*0.5 + 6*sin(t*2) - w*0.62*speed
        let y = h*0.39 + 6*sin(t*3) + 175*speed
        c.translateBy(x:x,y:y)
        let scale = (0.85 + 0.65*min(t/2,1)) * (1-0.91*flight)
        c.scaleBy(x:scale,y:scale)
        c.rotate(by:.degrees(-28*turn+4*sin(t*2)))
        func oval(_ rect:CGRect,_ color:Color) {
            c.fill(Path(ellipseIn:rect),with:.color(color))
        }
        var shellContext = c
        shellContext.scaleBy(x:0.72+0.28*turn,y:1)
        let shell = Path(ellipseIn:CGRect(x:-54,y:-54,width:108,height:108))
        shellContext.fill(shell,with:.radialGradient(Gradient(colors:[.mint,.teal,blue]),center:.init(x:-20,y:-22),startRadius:0,endRadius:78))
        shellContext.stroke(shell,with:.color(.cyan),lineWidth:2)
        var spiral = Path()
        for j in 0...360 {
            let a = Double(j)*Double.pi/60, r = 3+Double(j)*0.14
            let p = CGPoint(x:r*cos(a),y:r*sin(a))
            if j == 0 { spiral.move(to:p) } else { spiral.addLine(to:p) }
            if j > 119 && j % 8 == 0 {
                var rib = Path()
                rib.move(to:p)
                rib.addQuadCurve(to:.init(x:(r-17)*cos(a),y:(r-17)*sin(a)),control:.init(x:(r-8)*cos(a+0.15),y:(r-8)*sin(a+0.15)))
                shellContext.stroke(rib,with:.color(.white.opacity(0.45)),lineWidth:1.3)
            }
        }
        shellContext.stroke(spiral,with:.color(.mint),lineWidth:2)

        c.translateBy(x:turn*49,y:33-14*turn)
        for i in 0..<13 {
            let n = Double(i)-6
            let sway = sin(t*(4+turn*6)+n*0.75)
            var arm = Path()
            arm.move(to:CGPoint(x:n*2,y:4))
            let tipX = n*5*(1-turn)+turn*(62+8*cos(n))+7*sway
            let tipY = (52-abs(n)*3)*(1-turn)+turn*(n*3+13)+6*cos(t*5+n)
            arm.addCurve(to:CGPoint(x:tipX,y:tipY),control1:CGPoint(x:n*6+18*turn,y:24),control2:CGPoint(x:tipX-10*sway,y:tipY-16))
            c.stroke(arm,with:.linearGradient(Gradient(colors:[.mint,.cyan,.teal]),startPoint:.zero,endPoint:.init(x:tipX,y:tipY)),style:StrokeStyle(lineWidth:3.1,lineCap:.round))
        }
        oval(CGRect(x:-29,y:-24,width:58,height:42),.teal)
        oval(CGRect(x:-31,y:-28,width:62,height:22),.mint)
        for side in [-1.0,1.0] {
            if side < 0 && turn > 0.65 { continue }
            let eye = 17*side
            oval(CGRect(x:eye-8,y:-9,width:16,height:18),.cyan)
            oval(CGRect(x:eye-5,y:-7,width:11,height:14),blue)
            oval(CGRect(x:eye-3,y:-5,width:4,height:4),.white)
        }
    }
}
