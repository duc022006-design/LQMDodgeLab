====================================================================
HƯỚNG DẪN CHÉP MÔ HÌNH 3D (.GLB) VÀO TẬP NÉ CHIÊU LQM (TỶ LỆ 1:1M)
====================================================================

Trò chơi tích hợp sẵn bộ giải mã nhị phân glTF 2.0 (.glb) thuần Swift
và hệ thống tự động đo kích thước Bounding Box chuẩn thế giới 1:1 mét.
Nếu thư mục này để trống, game tự động dùng mô hình 3D Stylized 1.80m
tích hợp sẵn — tuyệt đối không bao giờ lỗi hay văng ứng dụng.

1. TÊN FILE HỖ TRỢ
------------------
- hero.glb   : Mô hình 3D tướng người chơi điều khiển.
- enemy.glb  : Mô hình 3D chung cho tướng địch xuất hiện tung chiêu.
- map.glb    : (Tùy chọn) Cảnh quan bản đồ Đường Giữa tùy chỉnh.

* Nâng cao (Tùy chọn): Bạn cũng có thể đặt riêng từng vị tướng theo mã
  như nakroth.glb, violet.glb, hayate.glb, lauriel.glb, grakk_hook.glb,
  elsu_snipe.glb... Hệ thống sẽ ưu tiên file riêng trước hero.glb/enemy.glb.

2. HAI CÁCH ĐƯA MODEL VÀO GAME
------------------------------
Cách A — Đóng gói sẵn trước khi Build Xcode:
  Chép trực tiếp hero.glb, enemy.glb, map.glb vào thư mục dự án:
    LQMDodgeLab/Resources/assets/models/

Cách B — Chép trực tiếp trên iPhone (Không cần Build lại):
  - Qua ứng dụng Tệp (Files) trên iPhone / iPad:
    Mở "Tệp" -> "Trên iPhone của tôi" -> "Tập Né Chiêu LQM" -> "assets/models/"
    rồi dán file hero.glb / enemy.glb / map.glb vào đó.
  - Hoặc cắm cáp vào Mac (Finder) / Windows (iTunes / Apple Devices):
    Chọn mục Chia sẻ tệp (File Sharing) -> Tập Né Chiêu LQM -> chép vào
    thư mục assets/models/ (hoặc thả thẳng vào thư mục gốc Documents).

3. ĐỊNH DẠNG & TỰ ĐỘNG CHUẨN HÓA 1.80 MÉT
-----------------------------------------
- Định dạng khuyên dùng: .glb (glTF 2.0 Binary — nhúng sẵn Texture PNG/JPEG
  và clip hoạt ảnh Idle / Run / Walk / Hit trong 1 file duy nhất).
- Hỗ trợ thêm: .usdz, .scn, .dae.
- Lưu ý về .fbx: Hệ điều hành iOS không tích hợp runtime độc quyền của
  Autodesk FBX SDK. Nếu bạn có file .fbx, hãy mở bằng Blender miễn phí
  -> chọn File -> Export -> glTF 2.0 (.glb) rồi chép vào thư mục trên.
- Quy ước tự động:
  + Mọi nhân vật (hero / enemy) dù xuất từ Blender ở tỷ lệ cm hay m đều
    được đo Bounding Box tự động và co giãn chuẩn chiều cao 1.80 mét,
    đế bàn chân chạm chính xác mặt đất y = 0.0, tâm tại (0, 0).
  + Hướng mặt trước nhân vật là trục +Z (chuẩn gốc glTF 2.0).
  + Nếu file .glb có sẵn clip hoạt ảnh "idle", "run"/"walk", "hit", game
    sẽ tự động pha trộn mượt (0.14s) và đồng bộ tốc độ bước chạy theo
    tốc độ di chuyển thực tế (m/s).
