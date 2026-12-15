import SwiftUI

struct IssueEditorSurface: View {
    @Binding var title: String
    @Binding var note: String
    let media: [MediaTile]
    @Binding var titleError: String
    @Binding var error: String
    var readonly = false
    var selecting = false
    var saving = false
    var dirty = false
    let addMedia: () -> Void
    let removeMedia: (MediaTile) -> Void
    let preview: (MediaTile) -> Void
    let cancel: () -> Void
    let save: () -> Void
    @State private var discarding = false
    @FocusState private var focused: Focus?
    private enum Focus { case title, note }
    private var busy: Bool { selecting || saving }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if readonly {
                    AppText("房源已归档，问题只读").replayPublic().font(.system(size: 13)).foregroundStyle(XJTheme.muted)
                }
                XJCard {
                    VStack(alignment: .leading, spacing: 0) {
                        HStack(spacing: 8) {
                            AppText("标题").replayPublic().font(.system(size: 15, weight: .semibold))
                            AppText("必填").replayPublic().font(.system(size: 11)).fixedSize().foregroundStyle(XJTheme.danger)
                                .padding(.vertical, 2).padding(.horizontal, 6).background(XJTheme.dangerBackground)
                                .clipShape(RoundedRectangle(cornerRadius: 4))
                        }.frame(minHeight: 22.5).padding(.bottom, 12)
                        TextField(AppCopy.text("例如：卧室窗户关不严"), text: limited($title, to: 200, isTitle: true), prompt: AppText("例如：卧室窗户关不严").foregroundStyle(Color(white: 0.5)))
                            .font(.system(size: 14)).padding(.horizontal, 12).frame(height: 48)
                            .background(.white).clipShape(RoundedRectangle(cornerRadius: 8))
                            .overlay(RoundedRectangle(cornerRadius: 8).stroke(titleError.isEmpty ? XJTheme.line : XJTheme.danger))
                            .focused($focused, equals: .title).disabled(readonly || busy)
                            .accessibilityIdentifier("issueEditor.title").replayPrivate()
                        if !titleError.isEmpty {
                            AppText(titleError).font(.system(size: 12)).foregroundStyle(XJTheme.danger)
                                .padding(.top, 6).accessibilityIdentifier("issueEditor.titleError")
                        }
                        label("备注", hint: "选填").padding(.top, 24).padding(.bottom, 12)
                        ZStack(alignment: .topLeading) {
                            if note.isEmpty {
                                AppText("补充问题详情、需要确认或跟进的事项…").replayPublic()
                                    .foregroundStyle(Color(white: 0.5)).padding(.horizontal, 12).padding(.vertical, 12)
                                    .allowsHitTesting(false)
                            }
                            TextEditor(text: limited($note, to: 10000)).scrollContentBackground(.hidden)
                                .padding(.horizontal, 7).padding(.vertical, 4).frame(minHeight: 160)
                                .focused($focused, equals: .note).disabled(readonly || busy)
                                .accessibilityIdentifier("issueEditor.note").replayPrivate()
                        }.font(.system(size: 14)).lineSpacing(4).background(XJTheme.background)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                    }
                }
                XJCard {
                    VStack(alignment: .leading, spacing: 12) {
                        label("影像", hint: "选填 · 照片或视频")
                        if media.isEmpty && readonly {
                            AppText("未添加影像").replayPublic().font(.system(size: 13)).foregroundStyle(XJTheme.muted)
                        }
                        if !media.isEmpty { VStack(spacing: 10) {
                            ForEach(IssueMediaRows.arrange(media), id: \.first!.id) { row in
                                if row.first?.kind == .video, let item = row.first {
                                    mediaCell(item)
                                } else {
                                    HStack(alignment: .top, spacing: 10) {
                                        ForEach(row) { mediaCell($0).frame(maxWidth: .infinity) }
                                        ForEach(0..<(3 - row.count), id: \.self) { _ in Color.clear.frame(maxWidth: .infinity, maxHeight: 0) }
                                    }
                                }
                            }
                        } }
                        if !readonly {
                            Button(action: addMedia) {
                                HStack { if selecting { ProgressView() }; AppText("＋ 添加照片 / 视频") }
                            }.buttonStyle(XJButtonStyle()).padding(.top, 4)
                                .disabled(busy).opacity(busy ? 0.45 : 1).accessibilityIdentifier("issueEditor.addMedia")
                        }
                    }
                }
                if !error.isEmpty {
                    AppText(error).font(.system(size: 13)).foregroundStyle(XJTheme.danger)
                        .padding(.vertical, 12).padding(.horizontal, 16).frame(maxWidth: .infinity, alignment: .leading)
                        .background(XJTheme.dangerBackground).clipShape(RoundedRectangle(cornerRadius: 10))
                        .accessibilityIdentifier("issueEditor.error")
                }
            }.padding(16)
        }.background(XJTheme.background).foregroundStyle(XJTheme.ink)
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .bottom, spacing: 0) { footer }
            .toolbar {
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer(); Button(AppCopy.text("完成")) { focused = nil }.replayPublic()
                }
            }
            .alert(AppCopy.text("放弃修改？"), isPresented: $discarding) {
                Button(AppCopy.text("放弃"), role: .destructive, action: cancel)
                Button(AppCopy.text("继续编辑"), role: .cancel) {}
            } message: { AppText("尚未保存的文字和新增影像将被放弃。") }
    }

    private func label(_ text: String, hint: String) -> some View {
        HStack(spacing: 8) {
            AppText(text).replayPublic().font(.system(size: 15, weight: .semibold))
            AppText(hint).replayPublic().font(.system(size: 12)).foregroundStyle(XJTheme.muted)
        }.frame(minHeight: 22.5)
    }
    private func limited(_ binding: Binding<String>, to count: Int, isTitle: Bool = false) -> Binding<String> {
        // Limit typing only; opening an imported record never rewrites its text.
        Binding(get: { binding.wrappedValue }, set: {
            binding.wrappedValue = String($0.prefix(count)); error = ""
            if isTitle { titleError = "" }
        })
    }
    private func mediaCell(_ item: MediaTile) -> some View {
        VStack(spacing: 0) {
            if item.kind == .video {
                InlineMediaVideo(url: item.url).accessibilityIdentifier("issueEditor.video.\(item.id)")
            } else {
                Button { preview(item) } label: { MediaThumbnail(item: item, height: 104, radius: 8, showsRelation: false) }
                    .buttonStyle(.plain).contentShape(Rectangle()).accessibilityElement(children: .ignore)
                    .accessibilityAddTraits(.isButton).accessibilityAction { preview(item) }.accessibilityLabel(AppCopy.text("预览影像"))
                    .accessibilityIdentifier("issueEditor.preview.\(item.id)")
            }
            if !readonly {
                Button(AppCopy.text("移除")) { removeMedia(item) }.replayPublic().font(.system(size: 12)).foregroundStyle(XJTheme.danger)
                    .frame(maxWidth: .infinity, minHeight: 44).background(XJTheme.background)
                    .buttonStyle(.plain).disabled(busy).accessibilityIdentifier("issueEditor.remove.\(item.id)")
            }
        }.clipShape(RoundedRectangle(cornerRadius: 8)).padding(.bottom, 12)
    }
    private var footer: some View {
        GeometryReader { geometry in
            HStack(spacing: 12) {
                Button(AppCopy.text(readonly ? "返回" : "取消")) {
                    focused = nil
                    if dirty && !readonly { discarding = true } else { cancel() }
                }.buttonStyle(MPButtonStyle()).frame(width: readonly ? geometry.size.width : (geometry.size.width - 12) / 3)
                    .accessibilityIdentifier("issueEditor.cancel")
                if !readonly {
                    Button { focused = nil; save() } label: {
                        HStack { if saving { ProgressView().tint(.white) }; AppText("保存问题") }
                    }.buttonStyle(XJButtonStyle(primary: true))
                        .accessibilityIdentifier("issueEditor.save")
                }
            }.disabled(busy).opacity(busy ? 0.45 : 1)
        }.frame(height: 44).padding(.horizontal, 16).padding(.vertical, 12)
            .background(.white).overlay(alignment: .top) { Rectangle().fill(XJTheme.line).frame(height: 1) }
    }
}
