====================================================================
HƯỚNG DẪN MÔ HÌNH 3D (.GLB) — TẬP NÉ CHIÊU LQM (TỶ LỆ 1:1 MÉT)
====================================================================

Ứng dụng ĐÃ TÍCH HỢP SẴN bộ mô hình 3D glTF 2.0 (.glb) thật có đầy đủ
xương khớp & hoạt ảnh (Idle / Run / Walk / Dodge / Spellcast / Hit)
cùng công trình, cây cối, bụi cỏ và cờ đội cho bản đồ Đường Giữa.
Tất cả 13 file đóng gói sẵn đều thuộc bản quyền mở CC0 1.0 Public Domain
(KayKit & Quaternius — xem chi tiết tại CREDITS_ASSETS.txt).

Ngoài ra, bạn vẫn có thể THAY THẾ BẤT KỲ TƯỚNG HOẶC BẢN ĐỒ NÀO bằng
file .glb riêng (ví dụ tải từ Sketchfab) trực tiếp trên iPhone mà
KHÔNG CẦN BUILD LẠI XCODE.

1. CÁC MÔ HÌNH 3D ĐÓNG GÓI SẴN TRONG APP
----------------------------------------
Nhân vật có xương khớp & hoạt ảnh (KayKit CC0 1.0):
  - nakroth.glb          : Nakroth (Rogue Hooded — 76 hoạt ảnh)
  - violet.glb           : Violet (Rogue — 76 hoạt ảnh)
  - hayate.glb           : Hayate (Knight — 76 hoạt ảnh)
  - lauriel.glb          : Lauriel (Mage — 76 hoạt ảnh)
  - grakk.glb            : Grakk (Barbarian — 76 hoạt ảnh)
  - enemy.glb            : Tướng địch chung (Skeleton Mage — 95 hoạt ảnh)

Kiến trúc & thiên nhiên bản đồ (Quaternius & KayKit CC0 1.0):
  - prop_tower.glb       : Trụ canh Đường Giữa
  - prop_wall.glb        : Tường đá chiến trường
  - prop_pine_group.glb  : Cụm cây thông rừng
  - prop_rock_group.glb  : Cụm đá địa hình
  - prop_bush.glb        : Bụi cỏ ẩn nấp
  - prop_banner_blue.glb : Cờ phe Xanh
  - prop_banner_red.glb  : Cờ phe Đỏ

2. CÁCH GHI ĐÈ (OVERRIDE) MODEL RIÊNG TRÊN IPHONE — KHÔNG CẦN BUILD LẠI
-----------------------------------------------------------------------
Trò chơi luôn ưu tiên nạp file trong thư mục Documents trên máy của bạn
TRƯỚC file đóng gói sẵn trong App Bundle.

- Bước 1: Tải file 3D định dạng .glb (không nén Draco, ví dụ từ Sketchfab
  hoặc tự xuất từ Blender: File -> Export -> glTF 2.0 (.glb)).
- Bước 2: Đổi tên file đúng theo tướng/bản đồ muốn thay thế:
    + Ghi đè từng tướng người chơi : nakroth.glb, violet.glb, hayate.glb,
                                     lauriel.glb
    + Ghi đè tướng người chơi chung: hero.glb
    + Ghi đè tướng địch            : enemy.glb (hoặc riêng grakk.glb,
                                     grakk_hook.glb, elsu_snipe.glb...)
    + Ghi đè toàn bộ bản đồ        : map.glb
    + Ghi đè từng vật thể bản đồ   : prop_tower.glb, prop_wall.glb,
                                     prop_pine_group.glb, prop_rock_group.glb,
                                     prop_bush.glb, prop_banner_blue.glb,
                                     prop_banner_red.glb
- Bước 3: Chép vào iPhone / iPad (không cần cài lại hay build lại app):
    + Cách 1 (Qua ứng dụng Tệp / Files ngay trên iPhone):
      Mở "Tệp (Files)" -> "Trên iPhone của tôi (On My iPhone)"
      -> "Tập Né Chiêu LQM" -> "assets" -> "models"
      rồi thả file .glb của bạn vào đó.
    + Cách 2 (Qua cáp USB trên Mac Finder / Windows iTunes & Apple Devices):
      Mở mục Chia sẻ tệp (File Sharing) -> Tập Né Chiêu LQM -> chép vào
      thư mục assets/models/ (hoặc thư mục gốc Documents).
- Bước 4: Mở lại trận đấu — game tự động nhận file mới ngay lập tức.
  Để quay lại model mặc định của app, chỉ cần xóa file bạn vừa chép
  khỏi thư mục "Trên iPhone của tôi -> Tập Né Chiêu LQM -> assets/models/".

3. QUY ƯỚC KỸ THUẬT & TỰ ĐỘNG CHUẨN HÓA 1:1 MÉT
-----------------------------------------------
- Định dạng hỗ trợ tốt nhất: .glb (glTF 2.0 Binary không nén Draco,
  nhúng sẵn texture PNG/JPEG và clip hoạt ảnh trong 1 file duy nhất).
  Hỗ trợ bổ sung: .usdz, .scn, .dae.
- Lưu ý về .fbx: iOS không tích hợp sẵn Autodesk FBX SDK. Nếu bạn có
  file .fbx, hãy mở bằng Blender miễn phí -> File -> Export -> glTF 2.0 (.glb)
  (nhớ BỎ tích "Compression / Draco") rồi chép vào thư mục trên.
- Tự động chuẩn hóa:
  + Mọi nhân vật (hero / enemy) dù xuất ở tỷ lệ cm hay m đều được đo
    Bounding Box tự động và co giãn chuẩn chiều cao 1.80 mét, đế bàn chân
    chạm đúng mặt đất y = 0.0, tâm tại (0, 0).
  + Hướng mặt trước chuẩn của glTF 2.0 là trục +Z.
  + Nếu file .glb có sẵn các clip hoạt ảnh (Idle, Run/Running, Walk/Walking,
    Hit, Spellcast...), game tự động pha trộn mượt (0.14s) và đồng bộ tốc độ
    bước chạy theo vận tốc di chuyển thực tế (m/s).
  + Nếu file custom bị lỗi hoặc thiếu, game tự động quay về model đóng gói
    sẵn hoặc mô hình Stylized 3D dự phòng — không bao giờ văng ứng dụng.
