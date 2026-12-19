# Cài đặt Cisco Packet Tracer 9.x trên Fedora

Script cài đặt **Cisco Packet Tracer 9.x** từ gói `.deb` chính thức của Ubuntu lên **Fedora Linux** theo mô hình **user-level** (không cần chuyển đổi sang `.rpm` bằng `alien` và không chạy kích hoạt dưới quyền `root`).

## Vì sao dùng script này?

Gói `CiscoPacketTracer_920_Ubuntu_64bit.deb` thực chất là một **AppImage wrapper** chỉ chứa `opt/pt/packettracer.AppImage` và tự đăng ký desktop entry/icon/MIME vào `~/.local`. Script `install.sh` sẽ:

- Kiểm tra metadata `control` của file `.deb` (`Package: PacketTracer`, `Architecture: amd64`, `Version: 9.x`) trước khi cài.
- Kiểm tra và chỉ cài các gói phụ thuộc còn thiếu trên Fedora qua `sudo dnf` (có thể bỏ qua với `--no-deps`).
- Giải nén trực tiếp qua pipe (`ar p | tar`) vào thư mục staging cùng phân vùng (không chiếm RAM trên `/tmp` tmpfs).
- Cài AppImage vào `~/.local/opt/pt/packettracer.AppImage` và tạo lệnh chạy tại `~/.local/bin/packettracer`.
- Kiểm tra FUSE 2 (`/dev/fuse`, `fusermount`, `libfuse.so.2` và chạy thử mount); nếu không khả dụng sẽ tự động chuyển sang chế độ dự phòng `APPIMAGE_EXTRACT_AND_RUN=1` cho cả CLI và desktop entry.
- Chạy `--pt-activate` dưới quyền user thường để tránh lỗi phân quyền sở hữu file trong `$HOME`, và tự hoàn tác nếu lần cài mới bị lỗi kích hoạt.

## Yêu cầu

- **Fedora Linux** kiến trúc `x86_64` (đã kiểm chứng trên Fedora 45 Workstation).
- File cài đặt `CiscoPacketTracer_920_Ubuntu_64bit.deb` (hoặc bản 9.x tương ứng) tải chính thức từ [Cisco Networking Academy](https://www.netacad.com/).

> **Lưu ý bản quyền:** Cisco Packet Tracer là phần mềm độc quyền của Cisco. **Không phân phối lại file `.deb`** (file `.deb` đã được bỏ qua trong `.gitignore`).

## Cách sử dụng

> **Lưu ý:** Chạy trực tiếp dưới quyền **user thường**, **không** dùng `sudo ./install.sh`. Script sẽ tự gọi `sudo dnf` chỉ khi máy thiếu gói phụ thuộc.

### 1. Cài đặt

```bash
git clone https://github.com/viet15t12/install-packet-tracer-fedora.git
cd install-packet-tracer-fedora
# Đặt file CiscoPacketTracer_*.deb tải từ Cisco NetAcad vào thư mục này
chmod +x install.sh
./install.sh
```

Các tùy chọn khác:

```bash
# Cài từ đường dẫn file .deb khác
./install.sh /đường/dẫn/tới/CiscoPacketTracer_920_Ubuntu_64bit.deb

# Tự động chấp nhận EULA không cần màn hình hỏi (dùng cờ này đồng nghĩa bạn đồng ý với EULA của Cisco)
./install.sh --accept-eula

# Bỏ qua bước kiểm tra/cài gói bằng sudo dnf (dùng cho máy không có sudo hoặc đã cài đủ gói)
./install.sh --no-deps

# Xem hướng dẫn
./install.sh --help
```

### 2. Chạy ứng dụng

Sau khi cài xong, mở từ menu ứng dụng (**Cisco Packet Tracer 9.2.0**) hoặc chạy trong terminal:

```bash
packettracer
```

### 3. Gỡ cài đặt

```bash
# Gỡ ứng dụng & desktop/MIME (giữ lại trạng thái EULA tại ~/.local/.packettracer)
./install.sh --uninstall

# Gỡ hoàn toàn bao gồm cả ~/.local/.packettracer
./install.sh --uninstall --purge
```

## Vị trí file sau khi cài

| Thành phần | Đường dẫn |
| --- | --- |
| File thực thi AppImage & log | `~/.local/opt/pt/packettracer.AppImage` |
| Lệnh CLI (symlink hoặc wrapper) | `~/.local/bin/packettracer` |
| Desktop entries | `~/.local/share/applications/CiscoPacketTracer*-*.desktop` |
| Trạng thái kích hoạt & EULA | `~/.local/.packettracer/` |

## Gói phụ thuộc trên Fedora

Script tự kiểm tra và cài các gói còn thiếu:

- **Bắt buộc:** `binutils`, `xz`, `tar`, `libzstd`, `pcre2`, `libglvnd-opengl`, `libxkbcommon-x11`, `xdg-utils`, `desktop-file-utils`, `shared-mime-info`, `gtk-update-icon-cache`, `less`.
- **Tùy chọn (FUSE 2):** `fuse`, `fuse-libs` (nếu không cài được, script tự dùng `APPIMAGE_EXTRACT_AND_RUN=1`).

## Sự cố thường gặp

- **Gõ `packettracer` báo `command not found`:** thêm `~/.local/bin` vào `PATH` trong `~/.bashrc` rồi mở lại terminal:
  ```bash
  export PATH="$HOME/.local/bin:$PATH"
  ```
- **Cửa sổ trắng hoặc lỗi hiển thị trên Wayland:** thử chạy qua XWayland:
  ```bash
  QT_QPA_PLATFORM=xcb packettracer
  ```
- **Lỗi đăng nhập NetAcad / không mở được trình duyệt mặc định:** đảm bảo `xdg-utils` đã cài và trình duyệt mặc định được cấu hình (`xdg-settings get default-web-browser`).
- **Cài đè phiên bản mới:** chạy lại `./install.sh [file.deb]`, script sẽ tự chạy `--pt-deactivate` bản cũ trước khi ghi đè.

## Giấy phép

Script trong repository này phát hành theo giấy phép [MIT](LICENSE). Cisco Packet Tracer thuộc bản quyền của Cisco Systems, Inc.
