import SwiftUI
import MapKit
import PostHog

// Native MapKit / Core Location coordinates are WGS84. The canonical bridge
// converts at the stored GCJ02 boundary; views never perform coordinate math.
struct GeographicPoint: Equatable, Sendable {
    let latitude: Double, longitude: Double
    var coordinate: CLLocationCoordinate2D { .init(latitude: latitude, longitude: longitude) }
}

struct PlaceChoice: Identifiable, Equatable, Sendable {
    let id: String, name: String, address: String, distance: String
    let point: GeographicPoint
}

struct PlacePickerSurface: View {
    @Binding var query: String
    let center: GeographicPoint?
    let places: [PlaceChoice]
    var busy = false
    var message = ""
    var permissionDenied = false
    var readonly = false
    var emptyText = "搜索地址或点击定位，选择房源位置"
    // The owning address field can collapse this surface without moving it.
    var address = ""
    var attribution = "系统地图"
    #if DEBUG
    var reviewCameraChanged: ((Double) -> Void)?
    #endif
    let search: () -> Void
    let locate: () -> Void
    let retry: () -> Void
    let settings: () -> Void
    let moved: (GeographicPoint) -> Void
    let choose: (PlaceChoice) -> Void
    @State private var position: MapCameraPosition = .automatic
    @State private var camera: MapCamera?
    @State private var hasMapPosition = false
    @State private var collapsed = true
    @State private var interacted = false
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            if !readonly {
            HStack(spacing: 4) {
                TextField(AppCopy.text("搜索地址，更快填写"), text: Binding(get: { query }, set: {
                    guard query != $0 else { return }
                    expandForSearch(); query = $0
                }), prompt: AppText("搜索地址，更快填写").foregroundStyle(Color(white: 0.5)))
                    .font(.system(size: 14)).submitLabel(.search)
                    .focused($searchFocused).replayPrivate().onSubmit { searchFocused = false; search() }
                    .onChange(of: query) {
                        if query.count > 200 { query = String(query.prefix(200)) }
                        // PlaceSearch.start can seed a saved text-only address after appearance.
                        if !interacted && !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { collapsed = true }
                    }
                    .onChange(of: searchFocused) { if searchFocused && !readonly { expandForSearch() } }
                    .accessibilityLabel(AppCopy.text("搜索地址")).accessibilityIdentifier("place.query")
                if !query.isEmpty {
                    Button { expandForSearch(); query = ""; search() } label: { Image(systemName: "xmark").replayPublic().font(.system(size: 14)).frame(width: 32, height: 42) }
                        .accessibilityLabel(AppCopy.text("清空搜索")).accessibilityIdentifier("place.clear")
                }
            }.padding(.horizontal, 12).frame(minHeight: 44)
                .background(.white).clipShape(RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(XJTheme.line)).padding(.bottom, 10)
            }
            if !readonly && !query.isEmpty && !places.isEmpty {
                results(nearby: false).frame(height: 230).clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(XJTheme.line)).padding(.bottom, 10)
            }
            Group {
                Button {
                    interacted = true
                    searchFocused = false
                    if collapsed, let camera { position = .camera(camera) }
                    collapsed.toggle()
                    if !collapsed && !readonly { search() }
                } label: {
                    HStack {
                        AppText(collapsed ? "展开地图" : "收起地图").replayPublic()
                        Spacer()
                        Image(systemName: collapsed ? "chevron.down" : "chevron.up").replayPublic()
                    }.font(.system(size: 13, weight: .medium)).padding(.horizontal, 12).frame(minHeight: 44)
                        .background(XJTheme.background).clipShape(RoundedRectangle(cornerRadius: 8))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain).foregroundStyle(XJTheme.primary).accessibilityIdentifier("place.mapToggle")
            }
            ZStack(alignment: .topTrailing) {
                if interacted && !collapsed && (center != nil || hasMapPosition) {
                    Map(position: $position, interactionModes: readonly ? [.zoom] : [.pan, .zoom]) {}
                        .mapStyle(.standard(elevation: .flat, pointsOfInterest: .excludingAll, showsTraffic: false))
                        .mapControlVisibility(.hidden)
                        .onMapCameraChange(frequency: .onEnd) { context in
                            guard !collapsed else { return }
                            camera = context.camera
                            #if DEBUG
                            reviewCameraChanged?(context.camera.distance)
                            #endif
                            if !readonly { moved(GeographicPoint(latitude: context.region.center.latitude, longitude: context.region.center.longitude)) }
                        }.accessibilityIdentifier("place.map")
                        .postHogMask()
                    AppText("●").font(.system(size: 22)).foregroundStyle(XJTheme.primary)
                        .frame(width: 24, height: 24).background(.white).clipShape(Circle())
                        .frame(maxWidth: .infinity, maxHeight: .infinity).allowsHitTesting(false).accessibilityHidden(true)
                } else {
                    AppText(busy ? "正在匹配地址位置" : emptyText).replayPublic().font(.system(size: 13)).foregroundStyle(XJTheme.muted)
                        .multilineTextAlignment(.center).padding(.horizontal, 20).padding(.top, 65)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                }
                if !readonly {
                Button { interacted = true; collapsed = false; locate() } label: {
                    AppText("定位").replayPublic().font(.system(size: 13, weight: .medium)).foregroundStyle(XJTheme.primary).padding(10).background(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8)).overlay(RoundedRectangle(cornerRadius: 8).stroke(XJTheme.line))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .padding(12).accessibilityIdentifier("place.locate")
                }
                if !readonly && query.isEmpty && !places.isEmpty {
                    results(nearby: true).frame(height: 128)
                        .accessibilitySortPriority(1)
                        .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }.frame(height: 300)
                .frame(height: collapsed ? 0 : 300, alignment: .top).clipped()
                .allowsHitTesting(!collapsed).accessibilityHidden(collapsed)
                .background(Color(red: 242 / 255, green: 244 / 255, blue: 247 / 255))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            if busy && !readonly { AppText("正在查找地点…").replayPublic().font(.system(size: 12)).foregroundStyle(XJTheme.muted).frame(maxWidth: .infinity, alignment: .leading) }
            if !collapsed && (center != nil || !places.isEmpty) {
                AppText("地点信息来源：\(AppCopy.text(attribution))").replayPublic().font(.system(size: 10)).foregroundStyle(XJTheme.muted)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            if !message.isEmpty && !readonly {
                VStack(alignment: .leading, spacing: 8) {
                    AppText(message).font(.system(size: 12)).foregroundStyle(XJTheme.muted).accessibilityIdentifier("place.message")
                    Button(AppCopy.text(permissionDenied ? "去设置开启" : "重试"), action: permissionDenied ? settings : retry).replayPublic()
                        .font(.system(size: 13)).foregroundStyle(XJTheme.primary).padding(.horizontal, 14).frame(minHeight: 36).background(XJTheme.soft)
                        .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityIdentifier("place.retry")
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(.top, 4).padding(.bottom, 10).foregroundStyle(XJTheme.ink).tint(XJTheme.primary)
            .onAppear {
                collapsed = readonly || (center != nil || !address.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                recenter()
            }.onChange(of: center) { recenter() }
            .onChange(of: address) { if !readonly { collapsed = true } }
    }

    private func expandForSearch() {
        interacted = true; collapsed = false
    }

    private func recenter() {
        if let center {
            // Preserve the last camera locally; MapKit is mounted only after interaction.
            hasMapPosition = true
            if let camera {
                let next = MapCamera(centerCoordinate: center.coordinate, distance: camera.distance, heading: camera.heading, pitch: camera.pitch)
                self.camera = next; position = .camera(next)
            } else {
                position = .region(MKCoordinateRegion(center: center.coordinate, span: MKCoordinateSpan(latitudeDelta: 0.012, longitudeDelta: 0.012)))
            }
        }
    }

    private func use(_ place: PlaceChoice) {
        searchFocused = false; choose(place); collapsed = true
    }

    private func results(nearby: Bool) -> some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                ForEach(places) { place in
                    if nearby {
                        resultRow(place) {
                            Button { use(place) } label: {
                                AppText("使用").replayPublic()
                                .font(.system(size: 13)).foregroundStyle(XJTheme.primary)
                                .padding(.horizontal, 12).frame(minHeight: 32).background(XJTheme.soft)
                                .clipShape(RoundedRectangle(cornerRadius: 6)).contentShape(Rectangle())
                            }.buttonStyle(.plain).accessibilityIdentifier("place.result.\(place.id)")
                        }
                    } else {
                        Button { use(place) } label: {
                            resultRow(place) { AppText("选择").replayPublic().font(.system(size: 13)).foregroundStyle(XJTheme.primary).frame(minHeight: 32) }
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).accessibilityIdentifier("place.result.\(place.id)")
                    }
                }
            }
        }.background(.white)
    }
    private func resultRow<Action: View>(_ place: PlaceChoice, @ViewBuilder action: () -> Action) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: place.name).replayPrivate().font(.system(size: 14, weight: .medium)).foregroundStyle(XJTheme.ink)
                Text(verbatim: [place.distance, place.address].filter { !$0.isEmpty }.joined(separator: " ")).replayPrivate()
                    .font(.system(size: 12)).foregroundStyle(XJTheme.muted).lineLimit(2)
            }.frame(maxWidth: .infinity, alignment: .leading)
            action()
        }.padding(.horizontal, 12).padding(.vertical, 10).frame(minHeight: 52)
            .background(.white).overlay(alignment: .bottom) { XJTheme.line.frame(height: 1) }
    }
}

