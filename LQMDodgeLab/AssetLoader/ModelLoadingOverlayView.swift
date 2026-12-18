import SwiftUI

// MARK: - Observable Async Loading Coordinator

/// Điều phối nạp tài nguyên 3D bất đồng bộ (`hero.glb`, `enemy.glb`, `map.glb`) cho giao diện SwiftUI.
@MainActor
final class ModelLoadingViewModel: ObservableObject {
    @Published private(set) var snapshot: ModelLoadingSnapshot = .initial
    @Published private(set) var isVisible: Bool = true
    @Published private(set) var catalog: LoadedModelCatalog?

    private var activeTask: Task<Void, Never>?
    private var hasStartedOnce: Bool = false

    init(autoStart: Bool = false) {
        if let existing = LocalModelLoader.shared.currentCatalog {
            self.catalog = existing
            self.snapshot = Self.makeCompletedSnapshot(from: existing)
            self.isVisible = false
            self.hasStartedOnce = true
        } else if autoStart {
            startLoadingIfNeeded()
        }
    }

    /// Bắt đầu quét & nạp bất đồng bộ nếu chưa nạp trong phiên chạy hiện tại.
    func startLoadingIfNeeded(
        minimumDisplaySeconds: Double = 0.22,
        onCompleted: ((LoadedModelCatalog) -> Void)? = nil
    ) {
        if let existing = LocalModelLoader.shared.currentCatalog, hasStartedOnce {
            self.catalog = existing
            self.snapshot = Self.makeCompletedSnapshot(from: existing)
            self.isVisible = false
            onCompleted?(existing)
            return
        }
        hasStartedOnce = true
        runPreload(minimumDisplaySeconds: minimumDisplaySeconds, onCompleted: onCompleted)
    }

    /// Quét lại thư mục `Documents/assets/models/` (dùng khi người chơi vừa chép thêm file `.glb` mới qua ứng dụng Tệp).
    func reloadAssets(
        minimumDisplaySeconds: Double = 0.28,
        onCompleted: ((LoadedModelCatalog) -> Void)? = nil
    ) {
        hasStartedOnce = true
        runPreload(minimumDisplaySeconds: minimumDisplaySeconds, onCompleted: onCompleted)
    }

    private func runPreload(
        minimumDisplaySeconds: Double,
        onCompleted: ((LoadedModelCatalog) -> Void)?
    ) {
        activeTask?.cancel()
        isVisible = true
        snapshot = .initial

        activeTask = Task { [weak self] in
            let startTime = CFAbsoluteTimeGetCurrent()

            let loadedCatalog = await LocalModelLoader.shared.preloadAllAssets { liveSnapshot in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    withAnimation(.easeOut(duration: 0.14)) {
                        self.snapshot = liveSnapshot
                    }
                }
            }

            guard !Task.isCancelled else { return }

            let elapsed = CFAbsoluteTimeGetCurrent() - startTime
            let remaining = minimumDisplaySeconds - elapsed
            if remaining > 0.01 {
                try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            }

            guard !Task.isCancelled, let self else { return }
            self.catalog = loadedCatalog
            self.snapshot = Self.makeCompletedSnapshot(from: loadedCatalog)

            // Tạm giữ khung 100% rất ngắn để người chơi kịp nhìn thấy nhãn nguồn model trước khi mờ dần
            try? await Task.sleep(nanoseconds: 180_000_000)
            guard !Task.isCancelled else { return }

            withAnimation(.easeInOut(duration: 0.20)) {
                self.isVisible = false
            }
            onCompleted?(loadedCatalog)
        }
    }

    private static func makeCompletedSnapshot(from catalog: LoadedModelCatalog) -> ModelLoadingSnapshot {
        ModelLoadingSnapshot(
            progress: 1.0,
            currentSlot: .map,
            statusMessage: "Sẵn sàng vào Đấu Trường 3D (Tỷ lệ thực 1:1m)!",
            steps: [
                ModelAssetStepReport(slot: .hero, phase: .completed(catalog.heroSource)),
                ModelAssetStepReport(slot: .enemy, phase: .completed(catalog.enemySource)),
                ModelAssetStepReport(slot: .map, phase: .completed(catalog.mapSource))
            ],
            diagnostics: catalog.diagnostics,
            isFinished: true
        )
    }
}

// MARK: - OLED-Dark Landscape SwiftUI Loading Overlay

/// Màn hình phủ nạp tài nguyên 3D bất đồng bộ tối ưu cho màn hình ngang (Landscape) chuẩn OLED-Dark:
/// - Hiển thị thanh tiến trình mượt, bước nạp hiện tại (`hero.glb`, `enemy.glb`, `map.glb`),
///   và huy hiệu nguồn model (`"Đã nạp model local"` so với `"Dùng model 3D tích hợp (1.8m)"`).
struct ModelLoadingOverlayView: View {
    @ObservedObject var viewModel: ModelLoadingViewModel
    var onCompleted: ((LoadedModelCatalog) -> Void)? = nil

    var body: some View {
        Group {
            if viewModel.isVisible {
                ModelLoadingSnapshotCardView(snapshot: viewModel.snapshot)
                    .transition(.opacity)
            }
        }
        .onAppear {
            viewModel.startLoadingIfNeeded(onCompleted: onCompleted)
        }
    }
}

/// Thành phần thẻ tiến trình OLED-Dark thuần dữ liệu (`ModelLoadingSnapshot`), dễ dàng nhúng hoặc xem trước.
struct ModelLoadingSnapshotCardView: View {
    let snapshot: ModelLoadingSnapshot

    private let cyanAccent = Color(red: 0.25, green: 0.90, blue: 1.0)
    private let goldAccent = Color(red: 0.98, green: 0.82, blue: 0.30)
    private let emeraldAccent = Color(red: 0.22, green: 0.92, blue: 0.56)
    private let cardBackground = Color(red: 0.035, green: 0.055, blue: 0.095)

    var body: some View {
        ZStack {
            // Nền đen sâu tiết kiệm pin và mát màn hình OLED
            Color.black.opacity(0.88)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 12) {
                // 1. Tiêu đề + Phần trăm tiến độ
                HStack(spacing: 10) {
                    ZStack {
                        Circle()
                            .fill(cyanAccent.opacity(0.16))
                            .frame(width: 34, height: 34)
                        Image(systemName: "cube.transparent.fill")
                            .font(.system(size: 16, weight: .bold))
                            .foregroundColor(cyanAccent)
                    }

                    VStack(alignment: .leading, spacing: 2) {
                        Text("NẠP TÀI NGUYÊN 3D ĐẤU TRƯỜNG · TỶ LỆ 1:1M")
                            .font(.system(size: 13.5, weight: .black, design: .rounded))
                            .foregroundColor(.white)
                        Text(snapshot.statusMessage)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Color.white.opacity(0.72))
                            .lineLimit(1)
                    }

                    Spacer()

                    Text("\(Int((min(max(snapshot.progress, 0.0), 1.0) * 100).rounded()))%")
                        .font(.system(size: 16, weight: .black, design: .monospaced))
                        .foregroundColor(snapshot.isFinished ? emeraldAccent : cyanAccent)
                }

                // 2. Thanh tiến trình mượt
                GeometryReader { proxy in
                    let clamped = CGFloat(min(max(snapshot.progress, 0.0), 1.0))
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(Color.white.opacity(0.10))
                            .frame(height: 8)

                        Capsule()
                            .fill(
                                LinearGradient(
                                    colors: [cyanAccent, emeraldAccent, goldAccent],
                                    startPoint: .leading,
                                    endPoint: .trailing
                                )
                            )
                            .frame(width: max(10, proxy.size.width * clamped), height: 8)
                    }
                }
                .frame(height: 8)

                // 3. Danh sách 3 gói tài nguyên: hero.glb, enemy.glb, map.glb
                VStack(spacing: 7) {
                    ForEach(snapshot.steps) { step in
                        AssetStepRowView(
                            step: step,
                            isCurrentActive: (!snapshot.isFinished && snapshot.currentSlot == step.slot),
                            cyanAccent: cyanAccent,
                            emeraldAccent: emeraldAccent,
                            goldAccent: goldAccent
                        )
                    }
                }

                // 4. Cảnh báo thân thiện nếu người dùng chép nhầm file .fbx hoặc file hỏng
                if let lastWarning = snapshot.diagnostics.last {
                    HStack(alignment: .top, spacing: 6) {
                        Image(systemName: "info.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(goldAccent)
                            .padding(.top, 1)
                        Text(lastWarning)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundColor(goldAccent.opacity(0.95))
                            .lineLimit(2)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(goldAccent.opacity(0.10))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                } else {
                    HStack(spacing: 6) {
                        Image(systemName: "folder.fill.badge.plus")
                            .font(.system(size: 10.5))
                            .foregroundColor(Color.white.opacity(0.48))
                        Text("Mẹo: Chép hero.glb, enemy.glb, map.glb vào Tệp (Files) -> Tập Né Chiêu LQM -> assets/models/")
                            .font(.system(size: 10.5))
                            .foregroundColor(Color.white.opacity(0.52))
                            .lineLimit(1)
                    }
                }
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)
            .frame(maxWidth: 540)
            .background(cardBackground)
            .overlay(
                RoundedRectangle(cornerRadius: 18)
                    .stroke(
                        LinearGradient(
                            colors: [cyanAccent.opacity(0.45), Color.white.opacity(0.12), goldAccent.opacity(0.32)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1.1
                    )
            )
            .clipShape(RoundedRectangle(cornerRadius: 18))
            .padding(.horizontal, 24)
        }
    }
}

// MARK: - Row & Source Badge Components

private struct AssetStepRowView: View {
    let step: ModelAssetStepReport
    let isCurrentActive: Bool
    let cyanAccent: Color
    let emeraldAccent: Color
    let goldAccent: Color

    var body: some View {
        HStack(spacing: 10) {
            statusIcon
                .frame(width: 18, height: 18)

            Text(step.slot.rawValue)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundColor(.white)
                .frame(width: 82, alignment: .leading)

            Text(roleDescription)
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(Color.white.opacity(0.65))
                .lineLimit(1)

            Spacer(minLength: 6)

            trailingBadge
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .fill(isCurrentActive ? cyanAccent.opacity(0.10) : Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .stroke(isCurrentActive ? cyanAccent.opacity(0.38) : Color.white.opacity(0.06), lineWidth: 0.8)
        )
    }

    private var roleDescription: String {
        switch step.slot {
        case .hero:  return "Tướng người chơi"
        case .enemy: return "Tướng địch tung chiêu"
        case .map:   return "Bản đồ Đường Giữa"
        }
    }

    @ViewBuilder
    private var statusIcon: some View {
        switch step.phase {
        case .waiting:
            Image(systemName: "circle.dotted")
                .font(.system(size: 12))
                .foregroundColor(Color.white.opacity(0.32))
        case .scanning, .parsing:
            ProgressView()
                .progressViewStyle(.circular)
                .tint(cyanAccent)
                .scaleEffect(0.68)
        case .completed(let source):
            if source.isCustomLocalModel {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 13))
                    .foregroundColor(emeraldAccent)
            } else {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundColor(cyanAccent)
            }
        }
    }

    @ViewBuilder
    private var trailingBadge: some View {
        switch step.phase {
        case .waiting:
            Text("Đang chờ")
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundColor(Color.white.opacity(0.38))
        case .scanning:
            Text("Đang quét...")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(cyanAccent)
        case .parsing(let filename):
            Text("Đang nạp \(filename)...")
                .font(.system(size: 10.5, weight: .bold))
                .foregroundColor(goldAccent)
        case .completed(let source):
            ModelSourceBadgePill(source: source, slot: step.slot)
        }
    }
}

/// Huy hiệu hiển thị rõ nguồn gốc mô hình (`"Đã nạp model local"` so với `"Dùng model 3D tích hợp (1.8m)"`).
struct ModelSourceBadgePill: View {
    let source: ModelSourceKind
    var slot: ModelAssetSlot = .hero

    private var labelText: String {
        if source.isCustomLocalModel {
            return "Đã nạp model local"
        }
        if case .fbxUnsupportedFallback = source {
            return "FBX -> Dùng model 3D tích hợp (1.8m)"
        }
        if slot == .map {
            return "Dùng model 3D tích hợp (1.8m)"
        }
        return source.shortBadgeTitle
    }

    private var tintColor: Color {
        if source.isCustomLocalModel {
            return Color(red: 0.22, green: 0.94, blue: 0.58)
        }
        if case .fbxUnsupportedFallback = source {
            return Color(red: 1.0, green: 0.78, blue: 0.28)
        }
        return Color(red: 0.34, green: 0.88, blue: 1.0)
    }

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: source.isCustomLocalModel ? "externaldrive.fill.badge.checkmark" : "sparkles")
                .font(.system(size: 9.5, weight: .bold))
            Text(labelText)
                .font(.system(size: 10.5, weight: .bold))
        }
        .foregroundColor(tintColor)
        .padding(.horizontal, 8)
        .padding(.vertical, 3.5)
        .background(tintColor.opacity(0.14))
        .overlay(
            Capsule()
                .stroke(tintColor.opacity(0.36), lineWidth: 0.8)
        )
        .clipShape(Capsule())
    }
}
