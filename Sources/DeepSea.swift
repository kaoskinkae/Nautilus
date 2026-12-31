import SwiftUI

struct DeepSea: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduced
    @State private var start = Date()
    var body: some View {
        TimelineView(.animation(minimumInterval:0.033,paused:reduced)) { clock in
            Canvas { c, size in
                let t = reduced ? 3.2 : clock.date.timeIntervalSince(start)
                draw(&c,size,t)
            }
        }.frame(width:540,height:340)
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
        let phase = t.truncatingRemainder(dividingBy:8)
        let x = w*0.74 - phase*31 - 1.8*phase*phase + 6*sin(phase*5)
        let y = 93 + phase*15 + 13*sin(t*2)
        c.translateBy(x:x,y:y)
        let scale = 1.13-0.085*phase
        c.scaleBy(x:scale,y:scale)
        c.rotate(by:.degrees(-12+6*sin(t*2)))
        for i in 0...8 {
            let n = Double(i)
            var arm = Path()
            arm.move(to:.init(x:46,y:20))
            arm.addCurve(to:.init(x:112+14*cos(n),y:10+n*6+10*sin(t*5+n)),control1:.init(x:70,y:12+n*7),control2:.init(x:90,y:40+16*cos(t*5+n)))
            c.stroke(arm,with:.color(.mint.opacity(0.7)),lineWidth:2.6)
        }
        func oval(_ rect:CGRect,_ color:Color) {
            c.fill(Path(ellipseIn:rect),with:.color(color))
        }
        oval(CGRect(x:10,y:-8,width:58,height:48),.teal)
        oval(CGRect(x:46,y:5,width:14,height:14),.white)
        oval(CGRect(x:49,y:8,width:8,height:9),blue)
        let shell = Path(ellipseIn:CGRect(x:-54,y:-54,width:108,height:108))
        c.fill(shell,with:.radialGradient(Gradient(colors:[.mint,.teal,blue]),center:.init(x:-20,y:-22),startRadius:0,endRadius:78))
        c.stroke(shell,with:.color(.cyan),lineWidth:2)
        var spiral = Path()
        for j in 0...360 {
            let a = Double(j)*Double.pi/60, r = 3+Double(j)*0.14
            let p = CGPoint(x:r*cos(a),y:r*sin(a))
            if j == 0 { spiral.move(to:p) } else { spiral.addLine(to:p) }
            if j > 119 && j % 8 == 0 {
                var rib = Path()
                rib.move(to:p)
                rib.addQuadCurve(to:.init(x:(r-17)*cos(a),y:(r-17)*sin(a)),control:.init(x:(r-8)*cos(a+0.15),y:(r-8)*sin(a+0.15)))
                c.stroke(rib,with:.color(.white.opacity(0.45)),lineWidth:1.3)
            }
        }
        c.stroke(spiral,with:.color(.mint),lineWidth:2)
    }
}
