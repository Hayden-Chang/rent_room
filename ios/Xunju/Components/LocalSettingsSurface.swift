import SwiftUI

enum LocalSettingsAction: String, CaseIterable {
    case capacity, workplace, archive, templates, importFile, export, permissions, feedback, language, currency
    var title: String {
        switch self {
        case .language: "语言"
        case .currency: "货币类型"
        case .capacity: "房源会员"
        case .workplace: "上班地点"
        case .archive: "删除房源"
        case .templates: "模板"
        case .importFile: "导入房源"
        case .export: "导出房源"
        case .permissions: "权限管理"
        case .feedback: "使用反馈"
        }
    }
}

/// Presentation only. The owner supplies navigation and local persisted state.
struct LocalSettingsSurface: View {
    let remaining: Int
    var unlimited = false
    private var balance: String {
        let english = AppLanguage.shared.value == .english
        if unlimited { return english ? "Unlimited" : "无限点数" }
        return english ? "\(remaining) credits" : "\(remaining) 点"
    }
    let archived: Int
    let workplace: String
    let version: String
    var replay: ReplaySession?
    @Binding var onboarding: Bool
    let action: (LocalSettingsAction) -> Void
    let openLegal: (LegalPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            XJCard(verticalPadding: 4) { row(.capacity, detail: balance, rawDetail: true, showsDivider: false) }
            XJCard(verticalPadding: 4) {
                VStack(spacing: 0) {
                    row(.workplace, detail: workplace.isEmpty ? AppCopy.text("未设置") : workplace, rawDetail: true)
                    row(.archive, detail: "\(archived) 套")
                    row(.templates)
                    Toggle(AppCopy.text("小搭"), isOn: $onboarding)
                        .font(.system(size: 14, weight: .medium)).toggleStyle(MPSwitchStyle())
                        .frame(minHeight: 60).accessibilityIdentifier("local-settings.onboarding")
                }
            }
            AppText("数据与备份").replayPublic().font(.system(size: 16, weight: .semibold)).padding(.top, 8)
            XJCard(verticalPadding: 4) { VStack(spacing: 0) { row(.importFile); row(.export) } }
            XJCard(verticalPadding: 4) { row(.permissions, showsDivider: false) }
            if let replay, replay.isAvailable {
                XJCard(verticalPadding: 4) { SessionReplaySettingsRow(session: replay) }
            }
            XJCard(verticalPadding: 4) { VStack(spacing: 0) { row(.feedback); AppStoreReviewRow(appID: AppStoreReview.appID) } }
            XJCard(verticalPadding: 4) {
                VStack(spacing: 0) {
                    ForEach(LegalPage.allCases, id: \.self) { page in
                        Button { openLegal(page) } label: { menu(page.title) }
                            .accessibilityIdentifier("legal.\(page.rawValue)")
                    }
                }
            }
            XJCard(verticalPadding: 4) { TouchTrailSettingsRow() }
            XJCard(verticalPadding: 4) {
                HStack { AppText("版本"); Spacer(); Text(verbatim: version).foregroundStyle(XJTheme.muted) }.replayPublic()
                    .font(.system(size: 14)).frame(minHeight: 50)
            }
        }.foregroundStyle(XJTheme.ink).buttonStyle(.plain)
    }
    private func row(_ item: LocalSettingsAction, detail: String = "", rawDetail: Bool = false, showsDivider: Bool = true) -> some View {
        Button { action(item) } label: { menu(item.title, detail: detail, rawDetail: rawDetail, showsDivider: showsDivider) }
            .accessibilityIdentifier("local-settings.\(item.rawValue)")
    }
    private func menu(_ title: String, detail: String = "", rawDetail: Bool = false, showsDivider: Bool = true) -> some View {
        HStack(spacing: 16) {
            AppText(title).replayPublic().fontWeight(.medium).fixedSize()
            Spacer(minLength: 0)
            Text(verbatim: (rawDetail ? detail : AppCopy.text(detail)) + (detail.isEmpty ? "›" : " ›")).replayPublic(when: !rawDetail)
                .font(.system(size: 12, weight: .medium)).foregroundStyle(XJTheme.muted).lineLimit(1)
        }.font(.system(size: 14)).frame(minHeight: 50).contentShape(Rectangle())
            .overlay(alignment: .bottom) { if showsDivider { XJTheme.line.frame(height: 1) } }
    }
}

struct AccountFreeCapacitySurface: View {
    let remaining: Int
    let price: String?
    let activity: CapacityActivity
    let error: String
    let purchase: () -> Void
    let restore: () -> Void
    let openLegal: (LegalPage) -> Void

    var body: some View {
        VStack(spacing: 16) {
            PropertyCreditsSurface(remaining: remaining, price: price,
                activity: activity, error: error, purchase: purchase, restore: restore)
            AppText("通过 App Store 购买，无需注册或登录看房搭子。购买与恢复需要联网，房源记录保存在本机。").replayPublic()
                .font(.system(size: 13)).foregroundStyle(XJTheme.muted)
            HStack(spacing: 24) {
                ForEach([LegalPage.privacy, .terms], id: \.self) { page in
                    Button(AppCopy.text(page.title)) { openLegal(page) }.replayPublic().accessibilityIdentifier("legal.\(page.rawValue)")
                }
            }.font(.system(size: 13)).buttonStyle(.plain).foregroundStyle(XJTheme.primary)
        }
    }
}
