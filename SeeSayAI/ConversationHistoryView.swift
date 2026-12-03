import SwiftUI

struct ConversationHistoryView: View {
    var canOpen=true
    var quote:((ArchivedConversation,String)->Void)?=nil
    var explain:((ArchivedConversation,String)->Void)?=nil
    var open:(ArchivedConversation)->Void
    @State private var search=""
    @State private var store=ConversationHistory.shared
    @Environment(\.colorScheme) private var scheme
    private var query:String { search.trimmingCharacters(in:.whitespacesAndNewlines) }
    private func visibleTurns(_ item:ArchivedConversation) -> [ArchivedTurn] {
        item.turns.filter { query.isEmpty || $0.question.localizedCaseInsensitiveContains(query) || $0.answer.localizedCaseInsensitiveContains(query) }
    }
    private var matches:[ArchivedConversation] { store.conversations.filter { !visibleTurns($0).isEmpty } }
    var body:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack {
                Label("历史问答",systemImage:"clock.arrow.circlepath").font(.system(size:18,weight:.semibold))
                Spacer()
                if !store.conversations.isEmpty { Button("清空",role:.destructive) { store.clear() }.buttonStyle(.borderless) }
            }
            TextField("搜索每一条问题或回答",text:$search).textFieldStyle(.roundedBorder)
            Text("每个已保存的问题完整列出，展开可看回答。本机最多保留 50 组，达到容量上限时清理最旧记录。")
                .font(.system(size:11)).foregroundStyle(SeeSayTheme.readableMuted(scheme))
            if matches.isEmpty { ContentUnavailableView("暂无匹配的问答",systemImage:"clock",description:Text(query.isEmpty ? "完成回答后会保存在这里。":"试试其他关键词。")) }
            else {
                ScrollView {
                    LazyVStack(alignment:.leading,spacing:20) {
                        ForEach(matches) { item in
                            VStack(alignment:.leading,spacing:12) {
                                HStack {
                                    Text(item.updatedAt,format:.dateTime.month().day().hour().minute()).font(.system(size:11,weight:.medium))
                                    Text("\(item.turns.count) 个问题").font(.system(size:11)).foregroundStyle(SeeSayTheme.readableMuted(scheme))
                                    Spacer()
                                    Button("继续这次对话") { open(item) }.disabled(!canOpen).controlSize(.small)
                                    Button { store.remove(item.id) } label: { Image(systemName:"trash").frame(width:28,height:28) }.buttonStyle(.borderless).help("删除这组问答")
                                }
                                ForEach(visibleTurns(item)) { turn in
                                    VStack(alignment:.leading,spacing:8) {
                                        let number=(item.turns.firstIndex(where:{$0.id==turn.id}) ?? 0)+1
                                        Text("问题 \(number)").font(.system(size:10,weight:.semibold)).foregroundStyle(SeeSayTheme.readableMuted(scheme))
                                        Text(turn.question).font(.system(size:14,weight:.medium))
                                            .frame(maxWidth:.infinity,alignment:.leading).fixedSize(horizontal:false,vertical:true).textSelection(.enabled)
                                        DisclosureGroup("查看回答") {
                                            RichAnswerView(text:turn.answer,selectable:canOpen,onExplain:explain.map { callback in { excerpt in callback(item,excerpt) } }) { excerpt in
                                                if let quote { quote(item,excerpt) } else { open(item) }
                                            }.padding(.top,8)
                                        }.font(.system(size:12))
                                    }.padding(12).background(SeeSayTheme.cardSurface(scheme),in:RoundedRectangle(cornerRadius:12))
                                }
                            }
                            Divider()
                        }
                    }
                }
            }
            if let error=store.error { Text(error).font(.system(size:11)).foregroundStyle(SeeSayTheme.readableMuted(scheme)) }
        }.padding(20).frame(width:620,height:560)
            .foregroundStyle(SeeSayTheme.readableInk(scheme)).background(SeeSayTheme.popoverSurface(scheme))
    }
}
