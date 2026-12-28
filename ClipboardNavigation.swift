/// Stable selection by identity, not row index: filter changes and live
/// clipboard updates cannot silently select an unrelated item at the same row.
enum ClipboardNavigation {
    static func current<ID:Equatable>(_ selected:ID?,in ids:[ID])->ID? {
        if let selected,ids.contains(selected){return selected}
        return ids.first
    }

    static func move<ID:Equatable>(_ selected:ID?,in ids:[ID],by step:Int)->ID? {
        guard let current=current(selected,in:ids),let index=ids.firstIndex(of:current) else{return nil}
        if step>0,index<ids.count-1 {return ids[index+1]}
        if step<0,index>0 {return ids[index-1]}
        return current
    }
}
