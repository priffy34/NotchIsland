import AppKit
import SwiftUI

@main struct ActivityAudit {
    static func main() throws {
        func event(_ type:String, extra:String="")->String {
            #"{"type":"event_msg","payload":{"type":"\#(type)"\#(extra)}}"#
        }
        func state(_ lines:String...)->String? {
            CodeWatch.state(Data(lines.joined(separator:"\n").utf8))
        }
        precondition(state(event("token_count"))==nil)
        precondition(state(event("task_started"),event("request_user_input"),event("item_completed",extra:#","item":{"type":"AgentMessage"}"#),event("token_count"))=="Нужен ответ")
        precondition(state(event("task_started"),event("exec_approval_request"),event("exec_approval_response"))=="В работе")
        precondition(state(event("turn_complete"),event("token_count"))=="Готово")
        precondition(state(event("task_failed"),event("token_count"))=="Ошибка")
        precondition(state(event("task_aborted"),event("item_completed"))=="Остановлено")
        precondition(state(event("turn_complete"),event("turn_started"))=="В работе")
        precondition(state(#"{"type":"response_item","payload":{"type":"task_complete"}}"#)==nil)
        precondition(!Badge(id:"code",icon:"",title:"Codex",detail:"Неизвестно",tint:.green).running)

        let dir=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:true)
        defer {try? FileManager.default.removeItem(at:dir)}
        let watch=CodeWatch(base:dir)
        let thread=UUID(),other=UUID()
        let a=dir.appendingPathComponent("rollout-2026-12-28T11-00-00-\(thread).jsonl")
        let b=dir.appendingPathComponent("rollout-2026-12-28T11-00-00-\(other).jsonl")
        try event("task_started").write(to:a,atomically:true,encoding:.utf8)
        precondition(watch.read().first?.thread==thread)
        try event("task_started").write(to:b,atomically:true,encoding:.utf8)
        // Force initial rediscovery as real logs live within a dated directory.
        let two=CodeWatch(base:dir)
        precondition(two.read().first?.detail=="В работе · 2" && two.read().first?.thread==nil)
        try [event("task_started"),event("request_user_input")].joined(separator:"\n").write(to:b,atomically:true,encoding:.utf8)
        precondition(two.read().first?.detail=="Нужен ответ" && two.read().first?.thread==other)

        var options=Options();options[.phone]=true
        let timer=LiveActivities.entry(identifier:LiveActivities.marker+"com.example.timer",title:"Таймер",fields:["00:59"])!
        let ride=LiveActivities.entry(identifier:LiveActivities.marker+"com.example.taxi",title:"Такси",fields:["На месте"])!
        let unknown=LiveActivities.entry(identifier:LiveActivities.marker+"com.example.activity",title:"Событие",fields:[])!
        let cards=LiveActivities.cards([timer,ride,unknown],options:options)
        precondition(cards.count==3 && cards[0].priority==0 && cards[1].priority==1 && cards[2].detail.isEmpty && cards[2].displayDetail=="Нет данных" && cards[2].displayCompactText=="Нет данных")
        precondition(LiveActivities.Snapshot(denied:true).summary.contains("доступ"))
        precondition(LiveActivities.Snapshot().summary.contains("не подтверждена"))
        precondition(LiveActivities.Snapshot(connected:true).summary.contains("нет карточек"))
        precondition(LiveActivities.Snapshot(rows:[timer],connected:true).visibleCount==1)
        options[.phone]=false
        precondition(LiveActivities.cards([timer],options:options).isEmpty)
        print("PASS: explicit Codex lifecycle, pending response, terminal state, aggregate links, activity priority, missing fields and permission status")
    }
}
