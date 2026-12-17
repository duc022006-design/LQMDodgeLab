# Tập Né Chiêu LQM (LQMDodgeLab — iOS Native)

Ứng dụng **độc lập luyện tập phản xạ né chiêu** trên iPhone/iPad (iOS 16+), lấy cảm hứng từ minigame **Né chiêu** màn ngang của **Sổ tay LQM**, được viết thuần bằng **Swift + SpriteKit (Metal)** với trọng tâm **giữ máy cực mát và tiết kiệm pin** khi tập luyện thời gian dài.

> Ứng dụng hoạt động hoàn toàn độc lập như một phòng tập minigame phản xạ, không can thiệp vào trò chơi Liên Quân Mobile.

---

## Tính năng chính

### 1. Bộ 16 chiêu thức định hướng đa dạng
Mô phỏng 10 kiểu hình học né chiêu đặc trưng lấy cảm hứng từ 16 vị tướng quen thuộc:
- **Bắn thẳng tốc độ cao**: Grakk (Xích Ma Quái), Raz (Cú Đấm Chân Không), Yorn (Tên Thần)
- **Ngắm laser khóa mục tiêu**: Elsu (Viễn Trình Kích — bám nhẹ rồi khóa tia đỏ trước khi bắn siêu tốc)
- **Boomerang bay đi & quay về**: Krixi (Bướm Ảo)
- **Chùm đa tia**: Natalya (Ác Quỷ Hội Tụ), Tulen (Lôi Quang)
- **Vòng nổ trễ & đuổi chuỗi**: Điêu Thuyền (Tuyết Liên), Ilumia (Thần Trận), Iggy (Hỏa Bộc 3 nhịp), Lorion (Lôi Cầu)
- **Đạn nổ lan tại điểm đích**: Gildur (Vụ Nổ Vàng), Liliana (Hồ Quang Đạn)
- **Hành lang quét sát thương**: Murad (Ảo Ảnh Trảm), Dirak (Thiên Hỏa Trận)
- **Hai lưỡi cắt cong Bézier giao điểm**: Yue (Cắt Không Gian)

### 2. Ba chế độ luyện tập & Thống kê chi tiết
- **Sinh Tồn**: Độ khó tăng dần theo từng sóng (15 giây/sóng), cộng thưởng **Né sát nút (+20)** khi lách sát mép chiêu.
- **Thử Thách Ngày**: Sinh chuỗi chiêu thức tất định theo ngày (`YYYY-MM-DD` bằng `SplitMix64`) để luyện vượt kỷ lục mỗi ngày.
- **Luyện Tướng Riêng**: Chọn riêng từ 1 đến 16 tướng muốn tập, chỉnh tốc độ đạn (`0.75x`, `1.0x`, `1.25x`, `1.5x`), bật **Máu vô hạn** và **Vòng Hitbox**.
- **Bảng Thành Tích & Tỷ Lệ Né theo từng tướng**: Theo dõi chiêu nào bạn hay dính nhất và bấm **Tập riêng** ngay lập tức.

### 3. Điều khiển đa chạm chuẩn MOBA màn ngang
- **Nửa trái**: Joystick ảo (hỗ trợ **Linh hoạt** chạm đâu hiện đó hoặc **Cố định**).
- **Góc phải dưới**:
  - **LƯỚT** (`4.2s`): Chạm để lướt theo hướng chạy hoặc kéo định hướng.
  - **T.BIẾN** (`11s`): Dịch chuyển tức thời vượt qua đạn/vòng nổ, hỗ trợ kéo ngắm vị trí đáp.
  - **MIỄN** (`9.5s`): Khiên miễn sát thương `0.62s` để luyện canh timing chuẩn khung hình.

---

## Kiến trúc tối ưu chống nóng máy (Thermal Engineering)

Các app luyện tập dùng WebView, Cross-Platform hoặc SwiftUI vẽ lại từng khung hình thường khiến iPhone nóng nhanh sau 5–10 phút. `LQMDodgeLab` xử lý triệt để các nguyên nhân gây nhiệt:

1. **100% Metal SpriteKit + Texture vẽ sẵn 1 lần (`TextureCache.swift`)**:
   - Không dùng `SKShapeNode` (vốn gây tessellation CPU & vỡ draw-call batching) và không dùng `SKEffectNode` hay SwiftUI `.blur()` / `Material` (gây offscreen GPU pass nặng).
   - Toàn bộ mặt sàn đấu trường được vẽ thành 1 ảnh duy nhất (1 draw call, giới hạn tỷ lệ `2x` giúp tiết kiệm ~55% băng thông GPU trên màn hình `3x`).
2. **Tái sử dụng Node (`SpritePool.swift`)**:
   - Pre-warm toàn bộ sprite đạn, vạch cảnh báo, vòng nổ trước trận. Trong lúc chơi gần như **không cấp phát/hủy node** nên giảm mạnh tải CPU/ARC.
3. **Tắt hoàn toàn Box2D Physics (`CollisionMath.swift`)**:
   - Không gắn `SKPhysicsBody`, thay bằng toán học `SIMD2<Float>` thuần (kiểm tra va chạm đoạn thẳng quét liên tục nên đạn nhanh như Elsu **không bao giờ bị xuyên** kể cả khi chạy ở chế độ **Siêu Mát 45 FPS** hoặc **30 FPS**).
4. **Cảm biến nhiệt tự động (`ThermalManager.swift`)**:
   - Lắng nghe `ProcessInfo.thermalStateDidChangeNotification` và **Chế độ Nguồn điện thấp (Low Power Mode)**.
   - 3 chế độ trong mục **Giữ mát**:
     - **Siêu Mát (45 FPS)** — khuyên dùng khi tập liên tục 20–30 phút.
     - **Cân Bằng (60 FPS)** — mặc định.
     - **ProMotion (120→60 FPS)** — tự động hạ về `60 FPS` khi máy hơi ấm (`.fair`), `45 FPS` khi ấm (`.serious`) và `30 FPS` nếu nóng (`.critical`).
5. **Tiết lưu HUD & Ngắt GPU về 0% khi rảnh (`ArenaContainerView.swift`)**:
   - Không cập nhật `@Published` của SwiftUI ở tần số 60Hz (chỉ cập nhật khi số nguyên điểm/giây/máu thay đổi, ~1–3 lần/giây).
   - Tự đặt `SKView.isPaused = true` ở màn menu, màn tạm dừng, tổng kết hoặc khi rời app -> tải GPU về **0%**.
   - Bật `allowsTransparency = false`, `ignoresSiblingOrder = true`, `shouldCullNonVisibleNodes = true`.
6. **Âm thanh tổng hợp nhẹ + Nền đen thuần OLED + Tắt rung Taptic mặc định**:
   - Âm thanh `22.05 kHz` tổng hợp sẵn trong RAM (`SoundEngine.swift`), tự tắt `AVAudioEngine` ngay khi thoát trận hoặc tắt tiếng.
   - Tông nền đen OLED giảm tiêu thụ điện và nhiệt lượng tỏa ra từ màn hình iPhone.

---

## Cách biên dịch & cài lên iPhone

> **Lưu ý:** Để biên dịch ứng dụng iOS Native Swift/SpriteKit thành file cài lên iPhone, bạn cần máy **macOS có Xcode 15+** (hoặc dịch vụ build macOS như Xcode Cloud / máy Mac thuê).

### Cách 1: Cài trực tiếp qua cáp bằng Xcode (Khuyên dùng — Free Apple ID)
1. Sao chép thư mục `LQMDodgeLab` sang máy Mac.
2. Mở file `LQMDodgeLab.xcodeproj` bằng **Xcode**.
3. Chọn target **LQMDodgeLab** → tab **Signing & Capabilities**:
   - Chọn **Team** là Apple ID của bạn.
   - Đổi **Bundle Identifier** thành tên riêng duy nhất (ví dụ `com.tenban.lqmdodgelab`).
4. Cắm iPhone vào Mac, bật **Developer Mode** trên iPhone (*Cài đặt → Quyền riêng tư & Bảo mật → Chế độ nhà phát triển*).
5. Chọn scheme **LQMDodgeLab** (mặc định đã cấu hình build **Release** để tối ưu tốc độ & giảm nhiệt hơn hẳn bản Debug!), chọn thiết bị iPhone của bạn và bấm **Run (⌘R)**.
6. Trên iPhone: vào *Cài đặt → Cài đặt chung → Quản lý VPN & Thiết bị* để tin cậy chứng chỉ Apple ID của bạn.

> **Mẹo quan trọng giúp bớt nóng máy khi cài qua Xcode:** Luôn chạy ở cấu hình **Release** (đã đặt sẵn trong Scheme `LaunchAction`), vì bản **Debug** tắt tối ưu hóa trình biên dịch Swift (`-Onone`) sẽ tốn CPU và ấm máy hơn bản Release rất nhiều!

### Cách 2: Chạy Unit Test trên macOS
```bash
xcodebuild test \
  -project LQMDodgeLab.xcodeproj \
  -scheme LQMDodgeLab \
  -destination 'platform=iOS Simulator,name=iPhone 16'
```

### Cách 3: Tái tạo project bằng XcodeGen (tùy chọn)
Nếu bạn chỉnh sửa thêm file và muốn sinh lại `.xcodeproj`:
```bash
brew install xcodegen
xcodegen generate
```
