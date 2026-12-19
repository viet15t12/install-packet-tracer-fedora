# Cài đặt Cisco Packet Tracer 9.2.0 trên Fedora

Script cài đặt **Cisco Packet Tracer 9.2.0** từ gói `.deb` chính thức của Ubuntu lên **Fedora Linux** theo mô hình **user-level** (không cần chuyển đổi sang `.rpm` bằng `alien` và không chạy kích hoạt dưới quyền `root`).

## Vì sao dùng script này?

Gói `CiscoPacketTracer_920_Ubuntu_64bit.deb` thực chất là một **AppImage wrapper** chỉ chứa `opt/pt/packettracer.AppImage` và tự đăng ký desktop entry/icon/MIME vào `~/.local`. Script `install.sh` sẽ:

- Kiểm tra và chỉ cài các gói phụ thuộc còn thiếu trên Fedora qua `sudo dnf`.
- Giải nén trực tiếp file `.deb` bằng `ar` + `tar` vào thư mục tạm (tự động dọn sạch khi xong).
- Cài AppImage vào `~/.local/opt/pt/packettracer.AppImage` và tạo lệnh chạy tại `~/.local/bin/packettracer`.
- Tự kiểm tra FUSE 2; nếu không khả dụng sẽ tự động chuyển sang chế độ dự phòng `APPIMAGE_EXTRACT_AND_RUN=1` cho cả CLI và desktop entry.
- Chạy `--pt-activate` dưới quyền user thường để tránh lỗi phân quyền sở hữu file trong `$HOME`.

## Yêu cầu

- **Fedora Linux** (đã kiểm chứng trên Fedora 45 Workstation).
- File cài đặt `CiscoPacketTracer_920_Ubuntu_64bit.deb` tải từ [Cisco Networking Academy](https://www.netacad.com/resources/lab-downloads?courseLang=en-US) đặt cùng thư mục với `install.sh` (hoặc truyền đường dẫn qua tham số).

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

> Repo không chứa sẵn file `.deb` do giới hạn dung lượng và bản quyền của Cisco. Script sẽ tự tìm `CiscoPacketTracer*.deb` trong thư mục hiện tại nếu bạn không truyền đường dẫn.

Các tùy chọn khác:

```bash
# Cài từ đường dẫn file .deb khác
./install.sh /đường/dẫn/tới/CiscoPacketTracer_920_Ubuntu_64bit.deb

# Cài đặt tự động chấp nhận EULA (không mở màn hình hỏi EULA)
./install.sh --accept-eula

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
./install.sh --uninstall
```

Lệnh này sẽ chạy `--pt-deactivate` để hủy đăng ký desktop entry, icon và MIME, sau đó xóa `~/.local/bin/packettracer` và `~/.local/opt/pt`.

## Vị trí file sau khi cài

| Thành phần | Đường dẫn |
| --- | --- |
| File thực thi AppImage & log | `~/.local/opt/pt/packettracer.AppImage` |
| Lệnh CLI (symlink hoặc wrapper) | `~/.local/bin/packettracer` |
| Desktop entries | `~/.local/share/applications/CiscoPacketTracer*-9.2.0.desktop` |
| Trạng thái kích hoạt & EULA | `~/.local/.packettracer/` |

## Gói phụ thuộc trên Fedora

Script tự kiểm tra và cài các gói còn thiếu:

- **Bắt buộc:** `binutils`, `xz`, `tar`, `libzstd`, `pcre2`, `libglvnd-opengl`, `libxkbcommon-x11`, `xdg-utils`, `desktop-file-utils`, `shared-mime-info`, `gtk-update-icon-cache`, `less`.
- **Tùy chọn (FUSE 2):** `fuse`, `fuse-libs` (nếu không cài được, script tự dùng `APPIMAGE_EXTRACT_AND_RUN=1`).

## Xử lý sự cố

- **Gõ `packettracer` báo `command not found`:** thêm `~/.local/bin` vào `PATH` trong `~/.bashrc` rồi mở lại terminal:
  ```bash
  export PATH="$HOME/.local/bin:$PATH"
  ```
- **Cài đè phiên bản mới:** chạy lại `./install.sh [file.deb]`, script sẽ tự chạy `--pt-deactivate` bản cũ trước khi ghi đè.
