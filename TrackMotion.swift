import SwiftUI

// A single monotonic clock drives every moving part. No delayed per-view jobs.
struct TrackBeat:Equatable {
    var blend=1.0, arrival=1.0, departure=1.0, direction=1.0
    var reduced=false
    static func duration(_ options:Options)->Double {min(0.44,max(0.27,options.duration*0.88))}
    static func sample(elapsed:Double,options:Options,direction:Int,reduced:Bool)->Self {
        let duration=reduced ? 0.13:Self.duration(options)
        let t=max(0,min(1,elapsed/duration))
        func smooth(_ x:Double)->Double {let v=min(1,max(0,x));return v*v*(3-2*v)}
        let blend=smooth(t/(reduced ? 1:0.44))
        // Damped step response. Clamp the opacity separately from spring travel.
        let u=max(0,(t-0.085)/0.915)
        let a=7.6, w=6.0+options.bounce*21
        let lift=1-exp(-a*u)*(cos(w*u)+a/w*sin(w*u))
        return Self(blend:blend,arrival:t==1 ? 1:lift,departure:smooth(t/0.43),
                    direction:Double(direction),reduced:reduced)
    }
    var oldAlpha:Double {1-blend}
    var newAlpha:Double {blend}
}
final class TrackRun {
    private var firstFrame:Double?
    func elapsed(at now:Double)->Double {
        if firstFrame==nil {firstFrame=now}
        return max(0,now-(firstFrame ?? now))
    }
}
struct TrackSlot<Part:View>:View {
    enum Role {case heading,words}
    @EnvironmentObject private var clock:MotionPacer
    private var beat:TrackBeat {clock.beat}
    let frame:TrackFrame,prior:TrackFrame?,role:Role
    @ViewBuilder let part:(TrackFrame)->Part
    var body:some View {
        let outgoing=beat.reduced ? 0:beat.departure
        let incoming=beat.reduced ? 0:1-beat.arrival
        let rise:CGFloat=role == .words ? 5:6
        ZStack {
            if let prior,beat.blend<1 {
                part(prior)
                    .scaleEffect(1-0.027*outgoing,anchor:.leading)
                    .offset(y:-rise*outgoing*beat.direction)
                    .opacity(beat.oldAlpha)
                    .allowsHitTesting(false).accessibilityHidden(true).transition(.identity)
            }
            part(frame)
                .scaleEffect(1-0.042*incoming,anchor:.leading)
                .offset(y:rise*incoming*beat.direction)
                .opacity(beat.newAlpha)
        }
    }
}

// Both bitmaps share one outline. Only the new bitmap fades in; the
// fully opaque backing prevents the panel from bleeding through the cover.
struct Sleeve:View {
    @EnvironmentObject private var clock:MotionPacer
    private var beat:TrackBeat {clock.beat}
    let song:Song,prior:TrackFrame?
    var body:some View {
        let moving=prior != nil && !beat.reduced
        let travel=moving ? (1-beat.arrival)*beat.departure:0
        let edge=RoundedRectangle(cornerRadius:14,style:.continuous)
        ZStack {
            if let prior,beat.blend<1 {Artwork(song:prior.song,size:74).transition(.identity)}
            Artwork(song:song,size:74).opacity(prior==nil ? 1:beat.blend)
        }.frame(width:74,height:74).clipShape(edge)
        .overlay(edge.stroke(LinearGradient(colors:[.white.opacity(0.25),.clear,.white.opacity(0.09)],startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:0.7))
        .scaleEffect(1-min(0.04,0.062*travel))
        .rotationEffect(.degrees(-1.6*beat.direction*travel))
    }
}
