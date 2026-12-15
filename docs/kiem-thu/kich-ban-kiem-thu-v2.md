# Kịch bản kiểm thử thủ công – Fieldline v2.0.0

Bản cần kiểm: tag `v2.0.0` (commit `0e01036`, nhánh `main`).
Mỗi ca ghi **Đạt / Không đạt** và ghi chú (ảnh chụp màn hình nếu lỗi).

## 0. Chuẩn bị

| Hạng mục | Nội dung |
|---|---|
| Thiết bị | iPhone 11 Pro Max (bản release v2.0.0); máy tính có Chrome cho bản web |
| Bản web | https://finalterm-danentang.longle0117.workers.dev |
| Tài khoản | 1 tài khoản **admin** và 1 tài khoản **thường** (tạo ở ca A2 nếu chưa có) |
| Thẻ QR | In `docs/bao-cao/TheQR_10cm.pdf` ở tỉ lệ 100%, đo lại cạnh ô đen = 10 cm |
| Thẻ lạ | Một mã QR bất kỳ không có trong danh mục (ví dụ mã chứa chữ `TEST-LA-01`) |
| Hư hỏng thật | Ít nhất 1 vết nứt, 1 vùng bong sơn/thấm mốc, 1 vị trí gỉ sét (nếu có) |
| Dụng cụ | Thước dây, băng dính giấy |
| Mạng | Wi-Fi bật được/tắt được; Chế độ máy bay |

Quy ước: "Bề mặt TT" là `A-T1-A101-TT` (Tường trái, Tường sơn, 21,6 m²); "Cửa sổ" là `A-T1-A101-CS` (Kim loại, 4,8 m²).

---

## A. Đăng nhập, đăng ký, đăng xuất

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| A1 | Mở app lần đầu sau khi cài | Hiện màn Đăng nhập; không vào được màn khác khi chưa đăng nhập | |
| A2 | Bấm "Chưa có tài khoản? Đăng ký", nhập email mới + mật khẩu ≥ 6 ký tự | Tạo tài khoản, vào Tổng quan (hoặc báo cần xác nhận email tuỳ cấu hình Supabase) | |
| A3 | Đăng ký với email sai định dạng (`abc@`) | Báo "Email không hợp lệ", không gửi yêu cầu | |
| A4 | Đăng ký với mật khẩu 5 ký tự | Báo "Mật khẩu cần ít nhất 6 ký tự" | |
| A5 | Đăng nhập sai mật khẩu | Báo lỗi tiếng Việt, vẫn ở màn Đăng nhập | |
| A6 | Đăng nhập đúng | Vào Tổng quan, tên/email người dùng hiện ở Cài đặt | |
| A7 | Tắt hẳn app, mở lại | Vẫn đăng nhập (giữ phiên) | |
| A8 | Cài đặt → Đăng xuất | Về màn Đăng nhập; bấm Back không quay lại màn trong app | |
| A9 | Bản web: mở thẳng link `/assets` khi chưa đăng nhập | Chuyển về Đăng nhập; đăng nhập xong vào được | |

## B. Quyền camera và màn Quét

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| B1 | Lần đầu bấm Quét → hộp xin quyền → **Không cho phép** | Màn Quét báo thiếu quyền, có nút cấp quyền; không crash | |
| B2 | Vào Cài đặt iPhone → bật Camera cho app → quay lại app | Camera tự chạy khi quay lại app | |
| B3 | Tắt quyền Camera trong Cài đặt iPhone, mở lại màn Quét | Báo "Quyền Camera bị từ chối vĩnh viễn. Vui lòng cấp quyền trong Cài đặt thiết bị." | |
| B4 | Có quyền, mở màn Quét | Hình camera hiện, có khung xanh ở giữa (70% cạnh ngắn) | |
| B5 | Bấm nút đèn flash, bấm lại | Đèn bật/tắt | |
| B6 | Nhập mã thủ công `A-T1-A101-TT` → Lập phiếu | Mở phiếu với thông tin Bề mặt TT tự điền | |
| B7 | **BUG-10**: mở màn Quét rồi bấm Back ngay (< 1 giây), lặp 10 lần liên tiếp | Không crash, không treo; lần mở sau camera vẫn chạy | |
| B8 | Đang ở màn Quét, vuốt về Home, đợi 5 giây, mở lại app | Camera tự bật lại, không màn đen | |
| B9 | Đang ở màn Quét, khoá màn hình, mở khoá | Camera chạy lại bình thường | |
| B10 | Mở màn Quét → sang tab khác → quay lại màn Quét 5 lần | Không báo "already started", không màn đen | |

## C. AI và đo theo thẻ QR

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| C1 | Chĩa camera vào tường không có mã QR, có vết nứt trong khung xanh | Mask màu tô lên vùng nứt (~2 lần/giây); thẻ kết quả ghi loại hư hỏng, chưa có số đo | |
| C2 | Chĩa vào tường sạch, không hư hỏng | "Chưa phát hiện hư hỏng" | |
| C3 | Dán thẻ `A-T1-A101-TT` cạnh vết nứt, quét gần, thẳng góc | Đọc được mã; hiện chiều dài nứt (m), mở phiếu với số đo tự điền | |
| C4 | Như C3 nhưng đứng xa đến khi thẻ rất nhỏ | Báo "Thẻ QR quá nhỏ hoặc không rõ trong ảnh. Dán thẻ 10 cm trên bề mặt và chụp gần hơn để tự đo." | |
| C5 | Thẻ cạnh vùng bong sơn / thấm mốc | Ra loại đúng, số đo theo m² | |
| C6 | Thẻ `A-T1-A101-CS` cạnh vùng gỉ sét | Ra "Gỉ sét", đo theo m² | |
| C7 | Vùng hư hỏng nằm **ngoài** khung xanh | Không được tô mask/đo (đúng thiết kế) | |
| C8 | So số đo C3/C5 với thước dây | Ghi sai số % vào bảng ở trang cuối PDF thẻ QR | |
| C9 | Quét mã QR lạ `TEST-LA-01` | Không crash; phiếu mở với mã đó, thông tin bề mặt trống để nhập tay (ghi lại hành vi thực tế) | |
| C10 | Màn Quét → mở bảng Chẩn đoán AI | Hiện mô hình V3, delegate GPU (Metal), thời gian xử lý mỗi khung | |
| C11 | Che ống kính bằng tay 10 giây rồi bỏ ra | Không crash; AI tiếp tục chạy | |

## D. Phiếu đánh giá và tính chi phí

Dùng bảng giá mẫu (đơn giá giống nhau cho mọi chất liệu). Ngưỡng: chỉ số **< 5 Nhẹ, 5–< 20 Vừa, ≥ 20 Nặng**;
loại đo theo m² có chỉ số **≥ 40** thì tính tiền **cả bề mặt**.
Vết nứt: chỉ số = (mét nứt ÷ m² bề mặt) ÷ 2 × 100. Loại m²: chỉ số = m² hư ÷ m² bề mặt × 100.

Cách làm: nhập mã thủ công, trong mục Đánh giá bề mặt sửa số đo bằng tay theo cột "Nhập".

| ID | Bề mặt (m²) | Nhập | Chỉ số mong đợi | Mức | Chi phí mong đợi | Đạt? |
|---|---|---|---|---|---|---|
| D1 | TT 21,6 | Vết nứt 0,5 m | 1,2 | Nhẹ | 40.000 đ (0,5 × 80.000) | |
| D2 | TT 21,6 | Vết nứt 3 m | 6,9 | Vừa | 450.000 đ (3 × 150.000) | |
| D3 | TT 21,6 | Vết nứt 10 m | 23,1 | Nặng | 3.500.000 đ (10 × 350.000) | |
| D4 | TT 21,6 | Bong sơn 1,08 m² (biên đúng 5) | 5,0 | Vừa | 97.200 đ | |
| D5 | TT 21,6 | Bong sơn 5 m² | 23,1 | Nặng | 750.000 đ (5 × 150.000) | |
| D6 | TT 21,6 | Bong sơn 10 m² (≥ 40) | 46,3 | Nặng, xử lý cả bề mặt | 3.240.000 đ (21,6 × 150.000) | |
| D7 | TT 21,6 | Bong sơn 30 m² (lớn hơn bề mặt) | 100 | Nặng, cả bề mặt | 3.240.000 đ (không vượt diện tích bề mặt) | |
| D8 | CS 4,8 | Gỉ sét 0,2 m² | 4,2 | Nhẹ | 18.000 đ | |
| D9 | CS 4,8 | Gỉ sét 0,3 m² | 6,3 | Vừa | 48.000 đ | |
| D10 | TT 21,6 | Thấm mốc 1 m² + bong sơn 1 m² (hai loại) | 4,6 / 4,6 | Nhẹ / Nhẹ | 120.000 + 60.000 = 180.000 đ | |
| D11 | TT 21,6 | Hai vùng bong sơn 0,6 + 0,6 m² (cùng loại) | Cộng thành 1,2 m² → 5,6 | Vừa | 108.000 đ (không tính tiền hai lần) | |

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| D12 | Phiếu mức Nặng | Tình trạng phiếu = Hư hỏng; mức Nhẹ/Vừa = Cần kiểm tra; không hư hỏng = Tốt | |
| D13 | Nhập diện tích bề mặt = 0 | Báo "Diện tích bề mặt phải lớn hơn 0", không lưu được | |
| D14 | Nhập khối lượng hư hỏng âm (−1) | Báo "Khối lượng hư hỏng không được âm" | |
| D15 | Nhập chữ vào ô số (`abc`) | Báo "Diện tích không hợp lệ" hoặc không cho nhập | |
| D16 | Phiếu dùng bảng giá mẫu | Có cảnh báo giá **minh hoạ**, chưa phải giá thật của nhà trường | |
| D17 | Bàn phím: bấm Return / chạm ra ngoài | Chuyển ô / đóng bàn phím | |

## E. Ký xác nhận và bản nháp

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| E1 | Lập phiếu → **Lưu bản nháp** | "Đã lưu bản nháp. Phiếu chưa ký nên chưa đồng bộ và chưa vào báo cáo." | |
| E2 | Đồng bộ ngay khi có bản nháp | Bản nháp **không** được gửi lên; không vào Báo cáo/Tổng quan | |
| E3 | Chạm bản nháp ("Bản nháp, chạm để ký") | Mở lại phiếu với đủ số liệu đã nhập | |
| E4 | Sang màn Ký, bấm Hoàn tất khi chưa ký | Không cho hoàn tất / báo "Chưa có chữ ký" | |
| E5 | Ký, bấm Xoá, ký lại, Hoàn tất | "Đã lưu phiếu đánh giá trên thiết bị."; phiếu có tên/chức vụ người ký | |
| E6 | Xoá một bản nháp | Hộp xác nhận "Xoá bản nháp?" → "Đã xoá bản nháp." | |
| E7 | Xoay ngang điện thoại khi ký | Nét ký không mất, không tràn | |

## F. Ảnh minh chứng

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| F1 | Phiếu mở từ lần quét có mã (C3) | Có sẵn ảnh minh chứng đã tô mask vùng hư hỏng | |
| F2 | Chụp thêm ảnh minh chứng | Ảnh thêm vào phiếu | |
| F3 | Chọn ảnh từ thư viện | Ảnh thêm vào phiếu | |
| F4 | Mở ảnh → "Vùng hư hỏng" | Hiện "Vùng hư hỏng AI khoanh: N" và các vùng được khoanh | |
| F5 | Ảnh không có hư hỏng → "Vùng hư hỏng" | "Chưa có vùng hư hỏng", không crash | |
| F6 | Xoá một ảnh khỏi phiếu nháp | Ảnh biến mất, phiếu vẫn lưu được | |

## G. Ngoại tuyến và đồng bộ

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| G1 | Bật Chế độ máy bay | Thanh trạng thái báo "Ngoại tuyến" | |
| G2 | Ngoại tuyến: quét, lập phiếu, ký, lưu 2 phiếu | Lưu được; Đồng bộ hiện "2 chờ" | |
| G3 | Ngoại tuyến: bấm Đồng bộ ngay | "Chưa đồng bộ được. Dữ liệu vẫn an toàn trên máy, vui lòng thử lại." | |
| G4 | Ngoại tuyến: tắt hẳn app, mở lại | 2 phiếu vẫn còn, vẫn "chờ" | |
| G5 | Tắt Chế độ máy bay (bật "Tự động đồng bộ khi có mạng") | Sau ~3 giây tự đồng bộ; "Đã đồng bộ 2 phiếu lên đám mây." | |
| G6 | Kiểm tra trên bản web | 2 phiếu xuất hiện với số đo, chỉ số, chi phí, chữ ký, ảnh minh chứng mở được | |
| G7 | Tắt "Tự động đồng bộ", tạo phiếu, có mạng | Không tự gửi; bấm Đồng bộ ngay mới gửi | |
| G8 | Bật "Chỉ tải ảnh qua Wi-Fi", dùng 4G, tạo phiếu có ảnh | "phiếu có ảnh chờ Wi-Fi"; bật Wi-Fi thì gửi | |
| G9 | Bấm Đồng bộ ngay 2 lần liên tục | Không tạo phiếu trùng trên Supabase | |
| G10 | Tắt mạng **giữa lúc** đang đồng bộ nhiều phiếu | Không mất phiếu; phiếu chưa gửi vẫn "chờ", lần sau gửi tiếp | |
| G11 | Ngoại tuyến, mở màn Đơn giá | "Ngoại tuyến: dùng bảng giá đã lưu lần trước." | |

## H. Danh mục bề mặt và xung đột

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| H1 | Màn Bề mặt → đồng bộ danh mục | Tải đủ 9 bề mặt mẫu | |
| H2 | Thêm bề mặt mới (có diện tích) khi có mạng | "Đã lưu và đồng bộ bề mặt …" | |
| H3 | Thêm bề mặt khi ngoại tuyến | "Đã lưu bề mặt … trên máy, sẽ đồng bộ khi có mạng." | |
| H4 | Ngoại tuyến sửa tên bề mặt X trên điện thoại; cùng lúc sửa tên X khác đi trên web; bật mạng, đồng bộ | Báo xung đột, xem ở `/sync/conflicts` | |
| H5 | Ở màn Xung đột chọn "Giữ bản trên máy" | Bản điện thoại thắng, web cập nhật theo | |
| H6 | Lặp H4, chọn "Lấy bản đám mây" | Bản web thắng, điện thoại cập nhật theo | |
| H7 | Sửa **trường khác nhau** của cùng bề mặt ở hai nơi | Tự gộp, không báo xung đột | |
| H8 | Tìm kiếm / lọc bề mặt theo tòa nhà | Danh sách lọc đúng | |
| H9 | Mở bề mặt trong danh mục | Hiện lịch sử phiếu của bề mặt đó | |

## I. Tổng quan, Báo cáo, PDF

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| I1 | Tổng quan | Tổng chi phí, số bề mặt đã/chưa đánh giá, gom theo tòa nhà khớp với các phiếu đã ký | |
| I2 | Đánh giá lại cùng bề mặt lần 2 | Tổng hợp chỉ lấy phiếu **mới nhất** của mỗi mã, không cộng dồn | |
| I3 | Báo cáo → lọc theo tòa nhà / phòng | Số liệu lọc đúng | |
| I4 | Xuất PDF | Hộp chia sẻ iOS hiện file PDF | |
| I5 | Mở PDF | Có bảng chi phí theo tòa nhà/phòng, chỉ số, mức độ, chữ ký, ghi chú giá minh hoạ | |
| I6 | Tài khoản mới chưa có phiếu → Báo cáo | "Chưa có phiếu nào để lập biên bản.", không crash | |

## J. Đơn giá (phân quyền)

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| J1 | Tài khoản **thường** mở `/repair-rates` | Xem được; không sửa được ("Chỉ quản trị viên được sửa đơn giá.") | |
| J2 | Tài khoản **admin** sửa đơn giá bong sơn Nặng → 160.000 | "Đã lưu đơn giá."; phiếu **mới** tính theo giá mới | |
| J3 | Mở lại phiếu cũ đã ký trước J2 | Giữ nguyên đơn giá lúc đánh giá (không tự đổi) | |
| J4 | Trả lại giá 150.000 sau khi thử | Bảng giá về như cũ | |

## K. Bản web quản lý

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| K1 | Đăng nhập web | Có Tổng quan, Bề mặt, Báo cáo, Địa điểm, Cài đặt, Đơn giá | |
| K2 | Gõ thẳng `/scanner`, `/audit-form`, `/signature`, `/sync` | Đều chuyển về `/` (web không có camera/AI) | |
| K3 | Phiếu vừa đồng bộ từ điện thoại | Sau ≤ 1 phút (hoặc tải lại) xuất hiện trên web | |
| K4 | Mở ảnh chữ ký và ảnh minh chứng trên web | Mở được | |
| K5 | Thu nhỏ cửa sổ Chrome cỡ điện thoại | Giao diện co giãn, không tràn | |
| K6 | F5 tại `/reports` | Vẫn ở trang Báo cáo (không trắng trang/404) | |

## L. Bảo mật dữ liệu (RLS)

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| L1 | Tài khoản B xem phiếu do tài khoản A tạo | Xem được (đã đăng nhập) nhưng **không sửa** được | |
| L2 | Đăng xuất rồi mở URL dữ liệu Supabase/ảnh trực tiếp | Không đọc được khi chưa đăng nhập | |

## M. Độ ổn định

| ID | Bước | Kết quả mong đợi | Đạt? |
|---|---|---|---|
| M1 | Để màn Quét chạy liên tục 5 phút | Không crash, máy ấm nhưng không giật nặng; ghi % pin tụt | |
| M2 | Tạo liên tiếp 10 phiếu | Danh sách, Tổng quan vẫn mượt | |
| M3 | Có cuộc gọi đến khi đang quét | Sau cuộc gọi camera chạy lại | |
| M4 | Bật chế độ Tối của iPhone | App vẫn giữ giao diện sáng (chưa có giao diện tối), chữ vẫn đọc được | |
| M5 | Cỡ chữ hệ thống lớn nhất | Không tràn chữ ở Tổng quan, phiếu, màn Quét | |

---

## Ghi lỗi

| # | Ca | Mô tả lỗi | Bước tái hiện | Mức (Nặng/Vừa/Nhẹ) | Ảnh |
|---|---|---|---|---|---|
| | | | | | |

Thiết bị: ............ · Ngày: ............ · Người kiểm: ............
