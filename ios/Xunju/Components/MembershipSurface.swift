import SwiftUI

private extension MembershipPlan {
    func name(english: Bool) -> String {
        switch self {
        case .week: english ? "Weekly" : "周会员"
        case .year: english ? "Yearly" : "年会员"
        case .lifetime: english ? "Lifetime" : "永久买断"
        }
    }
}

struct MembershipSurface: View {
    let status: MembershipStatus
    let prices: [MembershipPlan: String]
    var activity = CapacityActivity.idle
    var error = ""
    var fromCreation = false
    var hasCreditPack = false
    var expiredCredits = 0
    var subscriptionAlongsideLifetime = false
    let purchase: (MembershipPlan) -> Void
    let restore: () -> Void
    let manage: () -> Void
    @State private var selected = MembershipPlan.year

    private var english: Bool { AppLanguage.shared.value == .english }
    private func copy(_ chinese: String, _ en: String) -> String { english ? en : chinese }
    private var locked: Bool { activity.busy || activity == .pending }
    private var currentPlan: MembershipPlan? {
        if case .active(let plan, _) = status { return plan }
        return nil
    }
    private var permanent: Bool {
        if case .lifetime = status { return true }
        return false
    }
    private var managingCurrent: Bool { currentPlan == selected }
    private var unavailable: Bool { locked || (!managingCurrent && prices[selected] == nil) }

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            if fromCreation && (status == .free(0) || (status == .expired && expiredCredits == 0)) {
                XiaodaMessage(text: copy("你的房源点数不够啦～", "You’re out of property credits~"), pose: "think") { EmptyView() }
            }
            balance
            if !permanent {
                VStack(alignment: .leading, spacing: 10) {
                    Text(currentPlan == nil ? copy("开通会员，无限房源数量", "Unlimited properties with membership")
                         : copy("续订或更换方案", "Renew or change plan")).replayPublic()
                        .font(.headline).padding(.bottom, 2)
                    ForEach(MembershipPlan.allCases, id: \.self) { plan in
                        option(plan)
                    }
                }
                Button {
                    guard !unavailable else { return }
                    if managingCurrent { manage() } else { purchase(selected) }
                } label: {
                    Text(purchaseTitle).replayPublic().font(.headline).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .foregroundStyle(.white).background(XJTheme.primary, in: .rect(cornerRadius: 15))
                }
                .buttonStyle(.plain).disabled(unavailable)
                .opacity(unavailable ? 0.5 : 1)
                .accessibilityIdentifier("membership.purchase")
            }
            if activity == .pending {
                Text(copy("正在确认付款，请勿重复购买。", "Payment pending. Please don’t buy again.")).replayPublic()
                    .font(.subheadline).foregroundStyle(XJTheme.primary).accessibilityIdentifier("membership.pending")
            }
            if !error.isEmpty {
                Text(verbatim: error).font(.subheadline).foregroundStyle(XJTheme.danger).accessibilityIdentifier("membership.error")
            }
            HStack(spacing: 16) {
                if (currentPlan != nil && !managingCurrent) || (permanent && subscriptionAlongsideLifetime) {
                    Button(copy("管理订阅", "Manage subscription"), action: manage)
                        .disabled(activity.busy).accessibilityIdentifier("membership.manage")
                }
                Button(activity == .restoring ? copy("恢复中…", "Restoring…") : copy("恢复购买", "Restore purchases"), action: restore).replayPublic()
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
                if !status.unlimited { Text(copy("点", "credits")).replayPublic().font(.headline) }
            }.accessibilityElement(children: .combine).accessibilityIdentifier("membership.balance")
            Text(summary).font(.subheadline).foregroundStyle(XJTheme.muted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topTrailing) {
            Image(systemName: "infinity").replayPublic().font(.system(size: 78, weight: .bold, design: .rounded))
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
                Image(systemName: chosen ? "checkmark.circle.fill" : "circle").replayPublic()
                    .font(.title3).foregroundStyle(chosen ? XJTheme.primary : XJTheme.muted)
                VStack(alignment: .leading, spacing: 4) {
                    Text(plan.name(english: english)).replayPublic().font(.body.bold())
                    Text(detail(plan)).replayPublic().font(.caption).foregroundStyle(XJTheme.muted)
                }
                Spacer(minLength: 0)
                Text(verbatim: prices[plan] ?? "—").replayPublic().font(.title3.bold().monospacedDigit())
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
            .background(chosen ? XJTheme.soft : .white, in: .rect(cornerRadius: 15))
            .overlay(RoundedRectangle(cornerRadius: 15).strokeBorder(chosen ? XJTheme.primary : XJTheme.line, lineWidth: chosen ? 1.5 : 1))
        }
        .buttonStyle(.plain).disabled(locked || (prices[plan] == nil && plan != currentPlan))
        .accessibilityAddTraits(chosen ? .isSelected : [])
        .accessibilityIdentifier("membership." + plan.rawValue)
    }

    private var balanceTitle: String {
        if case .free(let points) = status { return String(points) }
        if status == .expired { return String(expiredCredits) }
        return status.unlimited ? copy("无限点数", "Unlimited") : "0"
    }

    private var statusTitle: String {
        switch status {
        case .free: hasCreditPack ? copy("剩余房源点数", "Property credits left") : copy("剩余免费房源点数", "Free property credits left")
        case .expired: copy("会员已到期", "Membership expired")
        case .active(let plan, _): plan.name(english: english)
        case .lifetime: copy("永久会员", "Lifetime member")
        }
    }

    private var summary: String {
        switch status {
        case .free: return copy("每新增 1 套房源消耗 1 点", "Each new property costs 1 credit.")
        case .expired: return expiredCredits > 0 ? copy("剩余付费点数可继续使用", "Your paid credits are still available.")
                : copy("已有房源仍可查看和编辑", "You can still view and edit saved properties.")
        case .active(_, let date):
            let formatted = date.formatted(.dateTime.year().month().day().locale(Locale(identifier: english ? "en_US" : "zh_CN")))
            return copy("当前有效期至 \(formatted)", "Current term through \(formatted)")
        case .lifetime:
            return subscriptionAlongsideLifetime ? copy("如仍在自动续费，请取消原订阅", "Cancel your prior subscription if it still renews.")
                : copy("不限新增房源数量，无需续费", "Unlimited properties. No renewal needed.")
        }
    }

    private func detail(_ plan: MembershipPlan) -> String {
        if plan == currentPlan { return copy("当前方案", "Current plan") }
        if plan == .lifetime && currentPlan != nil {
            return copy("买断后请取消原订阅，避免续费", "Cancel your subscription after buying lifetime.")
        }
        return switch plan {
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
        if managingCurrent { return copy("管理当前订阅", "Manage current subscription") }
        guard let price = prices[selected] else { return copy("此方案暂不可用", "Plan unavailable") }
        if currentPlan != nil {
            if selected == .week { return copy("切换为周会员 · \(price)/周", "Switch · \(price)/week") }
            if selected == .year { return copy("切换为年会员 · \(price)/年", "Switch · \(price)/year") }
        }
        switch selected {
        case .week: return copy("订阅周会员 · \(price)/周", "Subscribe · \(price)/week")
        case .year: return copy("订阅年会员 · \(price)/年", "Subscribe · \(price)/year")
        case .lifetime: return copy("永久买断 · \(price)", "Buy lifetime · \(price)")
        }
    }

}
