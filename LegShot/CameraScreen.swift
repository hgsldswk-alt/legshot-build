import AVFoundation
import Combine
import PhotosUI
import SwiftUI
import UIKit

private extension ShutterTiming {
    var title: LocalizedStringKey {
        switch self {
        case .automatic: return "站稳自动拍"
        case .instant: return "按下即拍"
        case .three: return "3 秒后拍摄"
        case .ten: return "10 秒后拍摄"
        }
    }
}

@MainActor
struct CameraScreen: View {
    @State private var model = ShotModel()
    @State private var picked: PhotosPickerItem?
    @State private var pickerOpen = false
    @StateObject private var shelf = PoseShelf()
    @State private var studio = !ProcessInfo.processInfo.arguments.contains("-demo")
    @State private var reference: UIImage?
    @State private var referencePoint: FramingPoint?
    @State private var opacity = 0.35
    @State private var flipped = false
    @State private var showReference = true
    @State private var scale: CGFloat = 1
    @State private var shift: CGSize = .zero
    @GestureState private var zoom: CGFloat = 1
    @GestureState private var movement: CGSize = .zero
    @State private var inspecting = false
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            if studio {
                StudioView(shelf:shelf) { image, mirrored, point in
                    reference = image; referencePoint = point; flipped = mirrored; showReference = true
                    shift = .zero; scale = 1; opacity = 0.35; inspecting = false
                    enterCamera()
                } camera: {
                    reference = nil; referencePoint = nil; inspecting = false
                    enterCamera()
                }
            } else { liveScreen }
        }
        .onChange(of:phase,initial:true) { _,value in
            guard value == .active else { model.stop(); return }
            shelf.receive()
            if shelf.incoming != nil || !shelf.previews.isEmpty { enterStudio() }
        }
        .onOpenURL { url in
            guard url.isFileURL, url.pathExtension.lowercased() == "posepack" else { return }
            enterStudio()
            do { try shelf.open(url) } catch { shelf.message = error.localizedDescription }
        }
    }

    private func enterStudio() {
        model.browsing = true; model.stop(); model.rearm(); studio = true
    }
    private func enterCamera() {
        model.browsing = false; model.rearm(); studio = false
    }

    private var liveScreen: some View {
        GeometryReader { proxy in
            let safe = proxy.safeAreaInsets
            let size = CGSize(width: proxy.size.width + safe.leading + safe.trailing,
                              height: proxy.size.height + safe.top + safe.bottom)
            let layout = ViewfinderLayout(size: size, insets: safe)
            surface(layout)
                .frame(width: size.width, height: size.height)
                .clipped()
                .offset(x: -safe.leading, y: -safe.top)
                .onChange(of: size, initial: true) { _, value in model.previewSize = value }
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .preferredColorScheme(.dark)
        .buttonStyle(.plain)
        .task(id: phase) {
            if phase == .active && !studio {
                await model.start()
            }
        }
        .onDisappear { model.stop() }
        .onReceive(cameraInterruptions) { model.setInterrupted($0) }
        .photosPicker(isPresented: $pickerOpen, selection: $picked, matching: .images)
        .onChange(of: pickerOpen) { _, open in
            model.picking = open || picked != nil
            if open { model.importFailed = false }
        }
        .task(id: picked) {
            guard let item = picked else { return }
            model.picking = true
            let data = try? await item.loadTransferable(type: Data.self)
            var photo: UIImage?
            if let data { photo = await PhotoArt.libraryPhoto(from: data) }
            guard !Task.isCancelled, picked == item else { return }
            if let photo { model.check(photo) }
            model.importFailed = photo == nil
            model.picking = false
            picked = nil
        }
        .sheet(isPresented: $model.comparing, onDismiss: { model.rearm() }) {
            if let casual = model.casual, let guided = model.guided {
                CompareSheet(casual: casual, guided: guided, paper: model.art?.paper)
            }
        }
        .alert("无法读取这张照片", isPresented: $model.importFailed) {
            Button("好", role: .cancel) {}
        }
    }

    private var cameraInterruptions: AnyPublisher<Bool, Never> {
        let blocked = [AVCaptureSession.wasInterruptedNotification, AVCaptureSession.runtimeErrorNotification,
                       AVCaptureSession.didStopRunningNotification]
        let resumed = [AVCaptureSession.interruptionEndedNotification, AVCaptureSession.didStartRunningNotification]
        return Publishers.MergeMany((blocked + resumed).map { notification in
            NotificationCenter.default.publisher(for: notification, object: model.camera.session)
                .map { _ in blocked.contains(notification) }
        }).receive(on: DispatchQueue.main).eraseToAnyPublisher()
    }

    @ViewBuilder private func surface(_ layout: ViewfinderLayout) -> some View {
        if let art = model.art {
            if let still = model.still {
                libraryView(still, art: art, layout: layout)
            } else {
                viewfinder(art, layout: layout)
            }
        } else {
            ProgressView().tint(.white)
        }
    }

    private func viewfinder(_ art: PhotoArt, layout: ViewfinderLayout) -> some View {
        let photo = model.demo.flatMap { art.demos[$0.picture] }
        let area = photo.map { layout.demoRect(aspect: $0.size.width / max(1, $0.size.height)) }
            ?? Geometry.pictureRect(aspect: model.frameAspect, in: layout.bounds, fill: true)
        return ZStack {
            if let photo {
                DemoScene(art: art, photo: photo, area: area, size: layout.size)
            } else {
                CameraPreview(session: model.camera.session)
                    .frame(width: layout.size.width, height: layout.size.height)
            }
            LinearGradient(stops: [.init(color: .black.opacity(0.22), location: 0),
                                   .init(color: .clear, location: 0.26),
                                   .init(color: .clear, location: 0.74),
                                   .init(color: .black.opacity(0.45), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            if !model.denied {
                if let reference, showReference { overlay(reference,layout) }
                Guides(model: model, layout: layout, area: area, inspecting: inspecting)
                CameraReadout(model: model, art: art, area: area, layout: layout, inspecting: inspecting)
                poseTools(art, layout: layout)
                controls(art, layout: layout)
                if model.interrupted {
                    Button(action: model.retryCamera) {
                        banner("相机中断 · 点此重试").frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("retryCamera")
                    .disabled(model.retrying)
                    .position(x: layout.midX, y: layout.trayTop - 64)
                } else if model.saveFailed {
                    banner("没存进相册，请到设置里允许")
                        .position(x: layout.midX, y: layout.trayTop - 64)
                }
            } else {
                permission(art)
            }
            sideTools(layout)
        }
        .overlayPreferenceValue(CaptureSlots.self) { slots in
            if let capture = model.capture, !model.denied {
                if reduceMotion {
                    if capture.result != nil {
                        banner("已拍摄")
                            .position(x: layout.midX, y: layout.size.height * 0.44)
                            .allowsHitTesting(false)
                    }
                } else if let target = slots[capture.slot] {
                    GeometryReader { proxy in
                        CaptureOverlay(capture: capture, bounds: layout.bounds, slot: proxy[target])
                            .id(capture.id)
                    }
                    .allowsHitTesting(false)
                }
            }
        }
    }

    @ViewBuilder private func sideTools(_ layout: ViewfinderLayout) -> some View {
        let left = layout.margin + 22
        let right = layout.size.width - left
        libraryButton.position(x: right, y: layout.topY)
        if !model.denied {
            if model.demo != nil || Camera.hasUltraWide {
                Button { model.switchLens() } label: {
                    toolFace(active: model.ultraWide) {
                        Text(verbatim: model.ultraWide ? "0.5×" : "1×")
                            .font(.system(size: 13, weight: .bold, design: .rounded))
                    }
                }
                .accessibilityLabel(Text("切换镜头"))
                .accessibilityValue(Text(verbatim: model.ultraWide ? "0.5×" : "1×"))
                .position(x: left, y: layout.topY)
            }
            Button { model.voiceOn.toggle() } label: {
                toolFace(active: model.voiceOn) {
                    Image(systemName: model.voiceOn ? "speaker.wave.2.fill" : "speaker.slash.fill")
                }
            }
            .accessibilityLabel(Text("语音"))
            .accessibilityAddTraits(model.voiceOn ? .isSelected : [])
            .position(x: left, y: layout.ratioY)
            timingControl.position(x: right, y: layout.ratioY)
        }
    }

    private var timingControl: some View {
        Button { model.choosingTiming = true } label: {
            toolFace(active: model.timing != .instant) {
                if model.timing.seconds == 0 {
                    Image(systemName: "timer")
                } else {
                    Text(verbatim: "\(model.timing.seconds)s")
                        .font(.system(size: 14, weight: .bold, design: .rounded)).monospacedDigit()
                }
            }
        }
        .accessibilityLabel(Text("快门模式"))
        .accessibilityValue(Text(model.timing.title))
        .accessibilityIdentifier("shutterTiming")
        .confirmationDialog("快门模式", isPresented: $model.choosingTiming, titleVisibility: .visible) {
            ForEach(ShutterTiming.allCases, id: \.self) { choice in
                Button(choice.title) { model.selectTiming(choice) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("定时适用于两枚快门，倒数时再按即可取消。")
        }
    }

    private var libraryButton: some View {
        Button { model.picking = true; pickerOpen = true } label: {
            toolFace { Image(systemName: "photo.on.rectangle") }
        }
        .accessibilityLabel(Text("测旧照"))
        .accessibilityIdentifier("library")
    }

    private func toolFace<Content: View>(active: Bool = false, @ViewBuilder content: () -> Content) -> some View {
        content()
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(active ? ink : Color.white)
            .frame(width: 36, height: 36)
            .background(active ? mint : Color.black.opacity(0.46), in: Circle())
            .background(.ultraThinMaterial, in: Circle())
            .overlay { Circle().strokeBorder(.white.opacity(0.38), lineWidth: 0.8) }
            .frame(width: 44, height: 44)
            .contentShape(Circle())
    }

    @ViewBuilder private func poseTools(_ art: PhotoArt, layout: ViewfinderLayout) -> some View {
        if !inspecting {
            VStack(spacing:4) {
                if reference != nil {
                    HStack(spacing:8) {
                        Button { showReference.toggle() } label: { Image(systemName:showReference ? "eye" : "eye.slash") }
                            .accessibilityLabel("隐藏或显示参考图").accessibilityIdentifier("hideLook")
                        Slider(value:$opacity,in:0.05...0.9).tint(mint).accessibilityLabel("参考图浓度")
                        Button { flipped.toggle() } label: { Image(systemName:"arrow.left.and.right") }.accessibilityLabel("镜像")
                        Button { reference = nil; referencePoint = nil } label: { Image(systemName:"xmark.circle.fill") }.accessibilityLabel("清除参考图").accessibilityIdentifier("clearLook")
                    }.padding(.horizontal,12).frame(width:layout.trayWidth,height:41).background(.black.opacity(0.6),in:Capsule())
                }
                Button(action:enterStudio) { Label(reference == nil ? "姿势图鉴 · 素材库" : "换参考图",systemImage:"photo.stack")
                        .font(.subheadline.bold()).foregroundStyle(ink).padding(.horizontal,16).frame(height:42).background(mint,in:Capsule())
                }.accessibilityIdentifier("pose")
            }.position(x:layout.midX,y:layout.trayY).transition(.opacity)
        }
        Button {
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.22)) {
                inspecting.toggle()
            }
        } label: {
            toolFace(active: inspecting) {
                Image(systemName: inspecting ? "rectangle.stack" : "viewfinder")
            }
        }
        .accessibilityLabel(inspecting ? Text("显示姿势") : Text("收起姿势，查看全身"))
        .accessibilityIdentifier("toggleGuides")
        .position(x: layout.size.width - layout.margin - 22, y: layout.trayY)
    }

    private func overlay(_ image: UIImage,_ layout: ViewfinderLayout) -> some View {
        Image(uiImage:image).resizable().scaledToFit().opacity(opacity)
            .overlay { if let referencePoint { FramingMarker(point:referencePoint) } }
            .frame(width:layout.size.width,height:layout.size.height)
            .scaleEffect(x:(flipped ? -1 : 1)*scale*zoom,y:scale*zoom)
            .offset(x:shift.width+movement.width,y:shift.height+movement.height)
            .contentShape(Rectangle())
            .gesture(DragGesture().updating($movement) { v,s,_ in s = v.translation }.onEnded { value in
                shift.width = min(layout.midX,max(-layout.midX,shift.width + value.translation.width))
                shift.height = min(layout.size.height/2,max(-layout.size.height/2,shift.height + value.translation.height))
            })
            .simultaneousGesture(MagnificationGesture().updating($zoom) { v,s,_ in s = v }.onEnded { scale = max(0.5,min(3,scale * $0)) })
            .onTapGesture(count:2) { scale = 1; shift = .zero }
            .accessibilityLabel("跟拍参考图").accessibilityIdentifier("lookOverlay")
    }

    @ViewBuilder private func controls(_ art: PhotoArt, layout: ViewfinderLayout) -> some View {
        let distance = min(layout.size.width * 0.31, 172)
        let left = layout.midX - distance
        let right = layout.midX + distance
        let available = model.casual != nil && model.guided != nil
        Button {
            model.shoot(casual: true)
        } label: {
            VStack(spacing: 4) {
                Group {
                    if let photo = model.casualThumbnail {
                        Image(uiImage: photo).resizable().scaledToFill()
                            .frame(width: 44, height: 44)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white, lineWidth: 1.5) }
                    } else {
                        toolFace { Image(systemName: "camera") }
                    }
                }
                .anchorPreference(key: CaptureSlots.self, value: .bounds) { [.casual: $0] }
                buttonCaption(model.countdown?.slot == .casual ? "取消定时" : "先随手拍")
            }
        }
        .accessibilityIdentifier("casual")
        .accessibilityLabel(model.countdown != nil ? Text("取消定时") : Text("先随手拍"))
        .accessibilityValue(model.countdown == nil && model.casualReady ? Text("已拍摄") : Text(verbatim: ""))
        .position(x: left, y: layout.shutterY)
        Button { model.comparing = true } label: {
            VStack(spacing: 4) {
                toolFace(active: available) { Image(systemName: "rectangle.split.2x1.fill") }
                    .anchorPreference(key: CaptureSlots.self, value: .bounds) { [.guided: $0] }
                buttonCaption("对比图")
            }
        }
        .disabled(!available)
        .opacity(available ? 1 : 0.76)
        .accessibilityIdentifier("compare")
        .position(x: inspecting ? left : right, y: inspecting ? layout.trayY : layout.shutterY)
        shutter(art, diameter: layout.shutterSize)
            .position(x: inspecting ? right : layout.midX, y: layout.shutterY)
    }

    private func buttonCaption(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(.white)
            .lineLimit(1).minimumScaleFactor(0.8)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(.black.opacity(0.48), in: Capsule())
            .frame(maxWidth: 94)
    }

    private func shutter(_ art: PhotoArt, diameter: CGFloat) -> some View {
        let rim = model.advice == .ready ? mint : Color.white.opacity(0.84)
        return Button { model.shoot(casual: false) } label: {
            ZStack {
                Circle().fill(rim)
                    .overlay { Circle().strokeBorder(.white.opacity(0.66), lineWidth: 1.2) }
                    .shadow(color: rim.opacity(0.32), radius: 9, y: 5)
                PaperSurface(image: art.paper)
                    .overlay {
                        Circle().strokeBorder(LinearGradient(colors: [.white, .clear, .black.opacity(0.12)],
                                                            startPoint: .top, endPoint: .bottom),
                                              lineWidth: diameter * 0.036)
                    }
                    .clipShape(Circle())
                    .overlay { Circle().strokeBorder(ink.opacity(0.35), lineWidth: 0.8) }
                    .shadow(color: .black.opacity(0.25), radius: 2.5, y: 2)
                    .padding(diameter * 0.092)
                if let delay = model.countdown {
                    ZStack {
                        Circle().fill(ink)
                        Circle().trim(from: 0, to: CGFloat(delay.remaining) / CGFloat(delay.seconds))
                            .stroke(mint, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(3)
                        Text(verbatim: "\(delay.remaining)")
                            .font(.system(size: diameter * 0.40, weight: .bold, design: .rounded))
                            .monospacedDigit().foregroundStyle(.white)
                            .contentTransition(.numericText(countsDown: true))
                    }
                    .padding(diameter * 0.06)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: delay.remaining)
                    .allowsHitTesting(false)
                }
            }
            .frame(width: diameter, height: diameter)
            .shadow(color: .black.opacity(0.3), radius: 5, y: 4)
            .contentShape(Circle())
        }
        .buttonStyle(ShutterPress())
        .accessibilityLabel(model.countdown == nil ? Text("拍照") : Text("取消定时"))
        .accessibilityIdentifier("shutter")
        .accessibilityValue(model.countdown.map { Text("剩余 \($0.remaining) 秒") }
                            ?? (model.guidedReady ? Text("已拍摄") : Text(verbatim: "")))
    }

    private func libraryView(_ selection: LibraryPhoto, art: PhotoArt, layout: ViewfinderLayout) -> some View {
        let photo = selection.image
        let area = layout.libraryRect(aspect: photo.size.width / max(1, photo.size.height))
        return ZStack {
            LinearGradient(colors: [Color(red: 0.22, green: 0.235, blue: 0.20), ink, .black],
                           startPoint: .top, endPoint: .bottom)
            libraryImage(selection, area: area)
            libraryResult(selection, art: art, area: area, layout: layout)
            Text("测旧照")
                .font(.headline).foregroundStyle(mint)
                .position(x: layout.midX, y: layout.topY)
            libraryButton.position(x: layout.size.width - layout.margin - 22, y: layout.topY)
            Button {
                picked = nil
                model.picking = false
                model.backToCamera()
            } label: {
                Label("返回取景", systemImage: "camera.fill")
                    .font(.headline).foregroundStyle(ink)
                    .padding(.horizontal, 24).frame(height: 46)
                    .background(mint, in: Capsule())
            }
            .position(x: layout.midX, y: layout.size.height - layout.insets.bottom - 34)
        }
    }

    private func libraryImage(_ selection: LibraryPhoto, area: CGRect) -> some View {
        let image = Image(uiImage: selection.image)
            .resizable().scaledToFit()
            .frame(width: area.width, height: area.height)
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .shadow(color: .black.opacity(0.3), radius: 10, y: 5)
            .position(x: area.midX, y: area.midY)
        return ZStack {
            if reduceMotion {
                image
            } else {
                let dates = photoFrames(from: selection.selected, duration: LibraryArrival.duration)
                TimelineView(.explicit(dates)) { context in
                    let pose = LibraryArrival.pose(elapsed: context.date.timeIntervalSince(selection.selected))
                    image.offset(x: pose.offset).opacity(pose.opacity)
                }
                .id(selection.id)
                .transition(AnyTransition.asymmetric(
                    insertion: .identity,
                    removal: .offset(x: -12, y: 0).combined(with: .opacity)
                ))
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: LibraryArrival.duration), value: selection.id)
        .accessibilityHidden(true)
    }

    @ViewBuilder private func libraryResult(_ selection: LibraryPhoto, art: PhotoArt,
                                            area: CGRect, layout: ViewfinderLayout) -> some View {
        if let note = model.stillNote {
            Guides(model: model, layout: layout, area: area, inspecting: true)
            banner(note).position(x: layout.midX, y: layout.ratioY)
        } else if let measured = selection.measured, let ratio = model.subject?.legRatio {
            if reduceMotion {
                measurement(.finished, ratio: ratio, art: art, area: area, layout: layout)
            } else {
                let start = MeasurementMotion.start(selected: selection.selected, measured: measured)
                let dates = photoFrames(from: start, duration: MeasurementMotion.duration)
                TimelineView(.explicit(dates)) { context in
                    let pose = MeasurementMotion.pose(elapsed: context.date.timeIntervalSince(start))
                    measurement(pose, ratio: ratio, art: art, area: area, layout: layout)
                }
                .id(selection.id)
            }
        } else {
            ProgressView().tint(.white).position(x: layout.midX, y: layout.ratioY)
        }
    }

    private func measurement(_ pose: MeasurementMotion, ratio: Double, art: PhotoArt,
                             area: CGRect, layout: ViewfinderLayout) -> some View {
        ZStack {
            Guides(model: model, layout: layout, area: area, inspecting: true, lineProgress: pose.line)
            if let offset = pose.badgeOffset {
                RatioBadge(ratio: ratio, casual: model.casual?.ratio, paper: art.paper, height: layout.cardHeight)
                    .position(x: layout.midX, y: layout.ratioY + offset)
            }
        }
    }

    private func permission(_ art: PhotoArt) -> some View {
        VStack(spacing: 16) {
            Text("要用相机才能看到取景")
                .font(.headline).multilineTextAlignment(.center)
            Button("去设置里打开") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .font(.headline)
            .padding(.horizontal, 20).frame(minHeight: 44)
            .background(mint, in: Capsule())
            Button("测旧照") { pickerOpen = true }.font(.subheadline.bold())
            Button("返回图鉴和素材库",action:enterStudio).font(.subheadline.bold())
        }
        .foregroundStyle(ink)
        .padding(24)
        .background { PaperSurface(image: art.paper).clipShape(RoundedRectangle(cornerRadius: 22)) }
        .padding(20)
    }

    private func banner(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 14).padding(.vertical, 8)
            .background(.black.opacity(0.78), in: RoundedRectangle(cornerRadius: 16))
            .padding(.horizontal, 16)
    }
}

private struct ShutterPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.935 : 1)
            .offset(y: configuration.isPressed && !reduceMotion ? 3 : 0)
            .animation(reduceMotion ? nil : .spring(duration: 0.22), value: configuration.isPressed)
    }
}
