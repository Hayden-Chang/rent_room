import SwiftUI

enum MembershipPlan: String, CaseIterable {
    case week, year, lifetime

    func name(english: Bool) -> String {
        switch self {
        case .week: english ? "Weekly" : "周会员"
        case .year: english ? "Yearly" : "年会员"
        case .lifetime: english ? "Lifetime" : "永久买断"
        }
    }
}

enum MembershipStatus: Equatable {
    case free(Int), expired, active(MembershipPlan, Date), lifetime(legacy: Bool)

    var unlimited: Bool {
        switch self {
        case .active, .lifetime: true
        case .free, .expired: false
        }
    }
}

struct MembershipSurface: View {
    let status: MembershipStatus
    let prices: [MembershipPlan: String]
    var activity = CapacityActivity.idle
    var error = ""
    var fromCreation = false
    let purchase: (MembershipPlan) -> Void
    let restore: () -> Void
    let manage: () -> Void
    @State private var selected = MembershipPlan.year

    private var english: Bool { AppLanguage.shared.value == .english }
    private func copy(_ chinese: String, _ en: String) -> String { english ? en : chinese }
    private var locked: Bool { activity.busy || activity == .pending }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if fromCreation && (status == .free(0) || status == .expired) {
                XiaodaMessage(text: copy("你的房源点数不够啦～", "You’re out of property credits~"), pose: "think") { EmptyView() }
            }
            balance
            if !status.unlimited {
                VStack(alignment: .leading, spacing: 10) {
                    Text(copy("开通会员，不限新增房源数量", "Add unlimited properties"))
                        .font(.headline).padding(.bottom, 2)
                    ForEach(MembershipPlan.allCases, id: \.self) { plan in
                        option(plan)
                    }
                }
                VStack(spacing: 10) {
                    Button {
                        guard !locked, prices[selected] != nil else { return }
                        purchase(selected)
                    } label: {
                        Text(purchaseTitle).font(.headline).multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .foregroundStyle(.white).background(XJTheme.primary, in: .rect(cornerRadius: 15))
                    }
                    .buttonStyle(.plain).disabled(locked || prices[selected] == nil)
                    .opacity(locked || prices[selected] == nil ? 0.5 : 1)
                    .accessibilityIdentifier("membership.purchase")
                    Text(disclosure).font(.footnote).foregroundStyle(XJTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true).accessibilityIdentifier("membership.terms")
                }
            } else if case .active = status {
                Button(copy("管理订阅", "Manage subscription"), action: manage)
                    .buttonStyle(XJButtonStyle()).disabled(activity.busy)
                    .accessibilityIdentifier("membership.manage")
            }
            if activity == .pending {
                Text(copy("正在确认付款，请勿重复购买。", "Payment pending. Please don’t buy again."))
                    .font(.subheadline).foregroundStyle(XJTheme.primary).accessibilityIdentifier("membership.pending")
            }
            if !error.isEmpty {
                Text(verbatim: error).font(.subheadline).foregroundStyle(XJTheme.danger).accessibilityIdentifier("membership.error")
            }
            HStack(spacing: 16) {
                Button(activity == .restoring ? copy("恢复中…", "Restoring…") : copy("恢复购买", "Restore purchases"), action: restore)
                    .disabled(activity.busy).accessibilityIdentifier("membership.restore")
                Link(copy("使用条款", "Terms"), destination: LegalPage.terms.url)
                Link(copy("隐私政策", "Privacy"), destination: LegalPage.privacy.url)
            }
            .font(.footnote).frame(maxWidth: .infinity, minHeight: 44).tint(XJTheme.primary)
        }
        .frame(maxWidth: 480).foregroundStyle(XJTheme.ink)
    }

    private var balance: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(statusTitle, systemImage: "house.fill").font(.subheadline.bold()).foregroundStyle(XJTheme.primary)
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(balanceTitle).font(.system(size: 36, weight: .bold, design: .rounded))
                if !status.unlimited { Text(copy("点", "credits")).font(.headline) }
            }.accessibilityElement(children: .combine).accessibilityIdentifier("membership.balance")
            Text(summary).font(.subheadline).foregroundStyle(XJTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Image(systemName: "infinity").font(.system(size: 78, weight: .bold, design: .rounded))
                .foregroundStyle(XJTheme.primary.opacity(0.10)).rotationEffect(.degrees(-15))
                .offset(x: 10, y: 12).accessibilityHidden(true)
        }
        .background(LinearGradient(colors: [XJTheme.soft, XJTheme.background], startPoint: .topLeading, endPoint: .bottomTrailing))
        .clipShape(.rect(cornerRadius: 20))
    }

    private func option(_ plan: MembershipPlan) -> some View {
        let chosen = selected == plan
        return Button {
            selected = plan
        } label: {
            HStack(spacing: 12) {
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle")
                    .font(.title3).foregroundStyle(chosen ? XJTheme.primary : XJTheme.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.name(english: english)).font(.body.bold())
                    Text(detail(plan)).font(.caption).foregroundStyle(XJTheme.muted)
                }
                Spacer(minLength: 0)
                Text(verbatim: prices[plan] ?? "—").font(.title3.bold().monospacedDigit())
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(chosen ? XJTheme.soft : .white, in: .rect(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(chosen ? XJTheme.primary : XJTheme.line, lineWidth: chosen ? 1.5 : 1))
        }
        .buttonStyle(.plain).disabled(locked || prices[plan] == nil)
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("membership." + plan.rawValue)
    }

    private var balanceTitle: String {
        if case .free(let points) = status { return String(points) }
        return status.unlimited ? copy("无限点数", "Unlimited") : "0"
    }

    private var statusTitle: String {
        switch status {
        case .free: copy("剩余免费房源点数", "Free property credits left")
        case .expired: copy("会员已到期", "Membership expired")
        case .active(let plan, _): plan.name(english: english)
        case .lifetime: copy("永久会员", "Lifetime member")
        }
    }

    private var summary: String {
        switch status {
        case .free: return copy("每新增 1 套房源消耗 1 点", "Each new property costs 1 credit.")
        case .expired: return copy("已有房源仍可查看和编辑", "You can still view and edit saved properties.")
        case .active(_, let date):
            let formatted = date.formatted(.dateTime.year().month().day().locale(Locale(identifier: english ? "en_US" : "zh_CN")))
            return copy("当前有效期至 \(formatted)", "Current term through \(formatted)")
        case .lifetime(let legacy):
            return legacy ? copy("感谢早期支持，已为你永久开通", "Thanks for your early support. Lifetime access is yours.")
                : copy("不限新增房源数量，无需续费", "Unlimited properties. No renewal needed.")
        }
    }

    private func detail(_ plan: MembershipPlan) -> String {
        switch plan {
        case .week: copy("每周自动续费", "Renews weekly")
        case .year: copy("每年自动续费", "Renews yearly")
        case .lifetime: copy("一次付费，永久有效", "Pay once, keep forever")
        }
    }

    private var purchaseTitle: String {
        switch activity {
        case .loading: return copy("正在加载…", "Loading…")
        case .purchasing: return copy("正在确认购买…", "Confirming purchase…")
        case .pending: return copy("等待付款结果", "Payment pending")
        default: break
        }
        guard let price = prices[selected] else { return copy("此方案暂不可用", "Plan unavailable") }
        switch selected {
        case .week: return copy("订阅周会员 · \(price)/周", "Subscribe · \(price)/week")
        case .year: return copy("订阅年会员 · \(price)/年", "Subscribe · \(price)/year")
        case .lifetime: return copy("永久买断 · \(price)", "Buy lifetime · \(price)")
        }
    }

    private var disclosure: String {
        if selected == .lifetime {
            return copy("一次付费，永久享有无限房源点数，不自动续费。", "One payment for unlimited credits. No renewal.")
        }
        return copy("订阅自动续费，可在 App Store 管理或取消。会员到期后点数为 0，未使用的免费点数不再保留，已有房源不受影响。",
                    "Renews automatically. Manage or cancel in the App Store. When membership expires, credits drop to 0, including unused free credits. Saved properties are unaffected.")
    }
}
