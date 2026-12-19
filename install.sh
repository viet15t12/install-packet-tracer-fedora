#!/usr/bin/env bash
# Cài đặt Cisco Packet Tracer 9.x (gói .deb dạng AppImage wrapper) trên Fedora
# theo mô hình user-level (~/.local/opt/pt và ~/.local/bin/packettracer).
#
# Cách dùng:
#   ./install.sh [tùy_chọn] [đường_dẫn.deb]
#   ./install.sh --uninstall [--purge]
#   ./install.sh --help

set -euo pipefail

readonly DEFAULT_DEB_NAME="CiscoPacketTracer_920_Ubuntu_64bit.deb"
readonly INSTALL_DIR="${HOME}/.local/opt/pt"
readonly APPIMAGE="${INSTALL_DIR}/packettracer.AppImage"
readonly BIN_DIR="${HOME}/.local/bin"
readonly LAUNCHER="${BIN_DIR}/packettracer"
readonly APPS_DIR="${HOME}/.local/share/applications"
readonly PT_STATE_DIR="${HOME}/.local/.packettracer"

# Phụ thuộc đã kiểm chứng qua ldd (PacketTracer + Qt platforms) và pt-manage.sh / tui-eula.sh
readonly REQUIRED_DEPS=(
    binutils
    xz
    tar
    libzstd
    pcre2
    libglvnd-opengl
    libxkbcommon-x11
    xdg-utils
    desktop-file-utils
    shared-mime-info
    gtk-update-icon-cache
    less
)

# FUSE 2 cho AppImage (tùy chọn: nếu không khả dụng sẽ tự fallback sang APPIMAGE_EXTRACT_AND_RUN=1)
readonly FUSE_DEPS=(
    fuse
    fuse-libs
)

log()  { printf '\033[1;34m[*]\033[0m %s\n' "$*"; }
warn() { printf '\033[1;33m[!]\033[0m %s\n' "$*" >&2; }
die()  { printf '\033[1;31m[x]\033[0m %s\n' "$*" >&2; exit 1; }

usage() {
    cat <<EOF
Cách dùng:
  $(basename "$0") [tùy_chọn] [đường_dẫn.deb]

Tùy chọn:
  --accept-eula    Tự động chấp nhận EULA của Cisco (không mở màn hình hỏi EULA)
  --no-deps        Bỏ qua bước kiểm tra/cài gói phụ thuộc bằng sudo dnf
  --uninstall      Gỡ cài đặt Packet Tracer và hủy đăng ký desktop/MIME
  --purge          Xóa luôn trạng thái & EULA tại ~/.local/.packettracer (dùng cùng --uninstall hoặc đứng riêng)
  -h, --help       Hiển thị hướng dẫn này

Mặc định tìm '${DEFAULT_DEB_NAME}' (hoặc file CiscoPacketTracer*.deb duy nhất) trong thư mục chứa script.
Lưu ý: Chạy dưới quyền user thường (KHÔNG dùng sudo).
EOF
}

# --- Phân tích tham số ---
ACTION="install"
ACCEPT_EULA=0
SKIP_DEPS=0
PURGE=0
DEB_ARG=""

while (($# > 0)); do
    case "$1" in
        --uninstall)
            ACTION="uninstall"
            shift
            ;;
        --purge)
            ACTION="uninstall"
            PURGE=1
            shift
            ;;
        --accept-eula)
            ACCEPT_EULA=1
            shift
            ;;
        --no-deps)
            SKIP_DEPS=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        -*)
            die "Tùy chọn không hợp lệ: $1 (dùng --help để xem hướng dẫn)."
            ;;
        *)
            [[ -z "$DEB_ARG" ]] || die "Chỉ truyền tối đa 1 đường dẫn file .deb."
            DEB_ARG="$1"
            shift
            ;;
    esac
done

# --- Không cho chạy dưới root ---
if [[ $EUID -eq 0 ]]; then
    die "Không chạy script này bằng sudo/root. Hãy chạy trực tiếp dưới quyền user thường (script sẽ tự gọi sudo dnf nếu thiếu gói)."
fi

# --- Kiểm tra hệ điều hành & kiến trúc ---
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    if [[ "${ID:-}" != "fedora" && "${ID_LIKE:-}" != *fedora* ]]; then
        die "Script này dành cho Fedora (phát hiện: ${PRETTY_NAME:-unknown})."
    fi
    log "Hệ điều hành: ${PRETTY_NAME:-Fedora}"
fi

HOST_ARCH="$(uname -m)"
if [[ "$ACTION" == "install" && "$HOST_ARCH" != "x86_64" ]]; then
    die "Cisco Packet Tracer chỉ hỗ trợ kiến trúc x86_64 (máy hiện tại: ${HOST_ARCH})."
fi

# Kiểm tra nhanh FUSE 2 (tránh SIGPIPE khi bật pipefail)
fuse2_precheck() {
    [[ -e /dev/fuse ]] || return 1
    command -v fusermount >/dev/null 2>&1 || return 1
    local libs
    libs="$(ldconfig -p 2>/dev/null || true)"
    grep -q 'libfuse\.so\.2' <<< "$libs"
}

# Kiểm tra FUSE 2 thực sự mount và chạy được AppImage (AppRun hỗ trợ --help và trả về 0)
appimage_fuse_works() {
    local target="$1"
    fuse2_precheck && "$target" --help >/dev/null 2>&1
}

run_appimage_cmd() {
    local target="$1"
    shift
    if appimage_fuse_works "$target"; then
        "$target" "$@"
    else
        APPIMAGE_EXTRACT_AND_RUN=1 "$target" "$@"
    fi
}

tar_decomp_flag() {
    local member="$1"
    case "$member" in
        *.tar.xz)  printf '%s' "-J" ;;
        *.tar.gz)  printf '%s' "-z" ;;
        *.tar.zst) printf '%s' "--zstd" ;;
        *.tar.bz2) printf '%s' "-j" ;;
        *.tar)     printf '%s' "" ;;
        *)         die "Định dạng nén không được hỗ trợ trong .deb: $member" ;;
    esac
}

# --- Gỡ cài đặt ---
if [[ "$ACTION" == "uninstall" ]]; then
    if [[ -x "$APPIMAGE" ]]; then
        log "Hủy đăng ký desktop entry, icon và MIME (--pt-deactivate)..."
        run_appimage_cmd "$APPIMAGE" --pt-deactivate \
            || warn "--pt-deactivate báo lỗi, vẫn tiếp tục dọn file."
    fi
    rm -f "$LAUNCHER"
    rm -rf "$INSTALL_DIR"
    if ((PURGE == 1)); then
        rm -rf "$PT_STATE_DIR"
        log "Đã gỡ cài đặt và xóa toàn bộ trạng thái tại ${PT_STATE_DIR}."
    else
        log "Đã gỡ cài đặt Cisco Packet Tracer (giữ lại trạng thái/EULA tại ${PT_STATE_DIR}; dùng --purge để xóa hẳn)."
    fi
    exit 0
fi

# --- Tìm file .deb ---
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
if [[ -n "$DEB_ARG" ]]; then
    DEB="$DEB_ARG"
elif [[ -f "${SCRIPT_DIR}/${DEFAULT_DEB_NAME}" ]]; then
    DEB="${SCRIPT_DIR}/${DEFAULT_DEB_NAME}"
else
    shopt -s nullglob
    candidates=("${SCRIPT_DIR}"/CiscoPacketTracer*.deb)
    if ((${#candidates[@]} == 0)) && [[ "$(pwd)" != "$SCRIPT_DIR" ]]; then
        candidates=(./CiscoPacketTracer*.deb)
    fi
    shopt -u nullglob
    if ((${#candidates[@]} == 1)); then
        DEB="${candidates[0]}"
    elif ((${#candidates[@]} > 1)); then
        die "Tìm thấy nhiều file .deb (${candidates[*]}). Hãy truyền đường dẫn file cần cài qua tham số."
    else
        die "Không tìm thấy file .deb (mặc định: ${SCRIPT_DIR}/${DEFAULT_DEB_NAME}). Hãy tải từ Cisco NetAcad hoặc truyền đường dẫn qua tham số."
    fi
fi
[[ -f "$DEB" ]] || die "Không tìm thấy file .deb: $DEB"
DEB="$(readlink -f "$DEB")"
log "File .deb: $DEB"

# --- Cài đặt các gói phụ thuộc còn thiếu (chỉ gọi sudo dnf khi cần) ---
install_missing_deps() {
    local missing_req=()
    local missing_fuse=()
    local pkg

    for pkg in "${REQUIRED_DEPS[@]}"; do
        rpm -q "$pkg" >/dev/null 2>&1 || missing_req+=("$pkg")
    done

    for pkg in "${FUSE_DEPS[@]}"; do
        rpm -q "$pkg" >/dev/null 2>&1 || missing_fuse+=("$pkg")
    done

    if ((${#missing_req[@]} > 0)); then
        command -v sudo >/dev/null 2>&1 || die "Thiếu các gói bắt buộc (${missing_req[*]}) nhưng không có sudo. Hãy cài thủ công rồi chạy lại với --no-deps."
        log "Cài các gói phụ thuộc bắt buộc còn thiếu: ${missing_req[*]}"
        sudo dnf install -y --setopt=install_weak_deps=False "${missing_req[@]}" \
            || die "Không thể cài các gói bắt buộc qua dnf."
    else
        log "Đã đủ các gói phụ thuộc bắt buộc."
    fi

    if ((${#missing_fuse[@]} > 0)); then
        if command -v sudo >/dev/null 2>&1; then
            log "Thử cài FUSE 2 (${missing_fuse[*]}) để chạy AppImage trực tiếp..."
            if ! sudo dnf install -y --setopt=install_weak_deps=False "${missing_fuse[@]}"; then
                warn "Không cài được FUSE 2; sẽ dùng chế độ dự phòng APPIMAGE_EXTRACT_AND_RUN=1."
            fi
        else
            warn "Thiếu FUSE 2 (${missing_fuse[*]}) và không có sudo; sẽ dùng chế độ dự phòng APPIMAGE_EXTRACT_AND_RUN=1."
        fi
    fi
}

if ((SKIP_DEPS == 0)); then
    install_missing_deps
else
    log "Bỏ qua kiểm tra/cài gói phụ thuộc (--no-deps)."
fi

# --- Kiểm tra metadata của file .deb (tránh SIGPIPE khi dùng pipefail) ---
AR_MEMBERS="$(ar t "$DEB" 2>/dev/null)" || die "Không thể đọc file .deb (không phải định dạng ar hợp lệ): $DEB"
CTRL_MEMBER="$(grep -m1 '^control\.tar' <<< "$AR_MEMBERS" || true)"
DATA_MEMBER="$(grep -m1 '^data\.tar' <<< "$AR_MEMBERS" || true)"

[[ -n "$CTRL_MEMBER" ]] || die "File .deb không chứa control.tar.*: $DEB"
[[ -n "$DATA_MEMBER" ]] || die "File .deb không chứa data.tar.*: $DEB"

CTRL_FLAG="$(tar_decomp_flag "$CTRL_MEMBER")"
DATA_FLAG="$(tar_decomp_flag "$DATA_MEMBER")"

# Đọc control metadata để xác thực Package, Version và Architecture
ctrl_tar_args=(-x)
[[ -n "$CTRL_FLAG" ]] && ctrl_tar_args+=("$CTRL_FLAG")
CTRL_CONTENT="$(ar p "$DEB" "$CTRL_MEMBER" | tar "${ctrl_tar_args[@]}" -O ./control 2>/dev/null \
    || ar p "$DEB" "$CTRL_MEMBER" | tar "${ctrl_tar_args[@]}" -O control 2>/dev/null || true)"
[[ -n "$CTRL_CONTENT" ]] || die "Không thể đọc file control trong $CTRL_MEMBER."

DEB_PKG="$(awk -F': *' '$1=="Package"{print $2; exit}' <<< "$CTRL_CONTENT")"
DEB_VER="$(awk -F': *' '$1=="Version"{print $2; exit}' <<< "$CTRL_CONTENT")"
DEB_ARCH="$(awk -F': *' '$1=="Architecture"{print $2; exit}' <<< "$CTRL_CONTENT")"

[[ "$DEB_PKG" == "PacketTracer" ]] || die "Gói .deb không phải PacketTracer (Package=${DEB_PKG:-unknown})."
[[ "$DEB_ARCH" == "amd64" ]] || die "Kiến trúc gói .deb không được hỗ trợ (Architecture=${DEB_ARCH:-unknown}, yêu cầu amd64)."
if [[ "$DEB_VER" != 9.* ]]; then
    die "Script này dành cho Cisco Packet Tracer 9.x dạng AppImage wrapper (phát hiện Version=${DEB_VER:-unknown})."
fi
log "Xác nhận gói: ${DEB_PKG} ${DEB_VER} (${DEB_ARCH})"

# --- Giải nén trực tiếp qua pipe vào thư mục staging trên cùng phân vùng (không tốn RAM /tmp) ---
WAS_INSTALLED=0
if [[ -x "$APPIMAGE" ]]; then
    WAS_INSTALLED=1
    log "Phát hiện bản cài cũ tại $APPIMAGE, deactivate trước khi cài đè..."
    run_appimage_cmd "$APPIMAGE" --pt-deactivate \
        || warn "Bỏ qua lỗi deactivate bản cũ."
fi

install -d -m 755 "$INSTALL_DIR" "$BIN_DIR"
TMP_STAGE="$(mktemp -d "${INSTALL_DIR}/.install.XXXXXX")"
cleanup() {
    rm -rf "$TMP_STAGE"
}
trap cleanup EXIT

log "Giải nén AppImage từ ${DATA_MEMBER}..."
data_tar_args=(-x)
[[ -n "$DATA_FLAG" ]] && data_tar_args+=("$DATA_FLAG")
ar p "$DEB" "$DATA_MEMBER" | tar "${data_tar_args[@]}" -C "$TMP_STAGE"

SRC_APPIMAGE="${TMP_STAGE}/opt/pt/packettracer.AppImage"
[[ -f "$SRC_APPIMAGE" ]] || die "Không tìm thấy opt/pt/packettracer.AppImage trong ${DATA_MEMBER}."

chmod 755 "$SRC_APPIMAGE"
mv -f "$SRC_APPIMAGE" "$APPIMAGE"
log "Đã cài AppImage vào: $APPIMAGE"

# --- Kiểm tra FUSE 2 và tạo launcher ---
USE_EXTRACT_AND_RUN=0
if appimage_fuse_works "$APPIMAGE"; then
    log "FUSE 2 hoạt động bình thường. Tạo symlink: $LAUNCHER"
    ln -sfn "$APPIMAGE" "$LAUNCHER"
elif APPIMAGE_EXTRACT_AND_RUN=1 "$APPIMAGE" --help >/dev/null 2>&1; then
    USE_EXTRACT_AND_RUN=1
    warn "FUSE 2 không khả dụng, chuyển sang chế độ dự phòng APPIMAGE_EXTRACT_AND_RUN=1."
    rm -f "$LAUNCHER"
    cat > "$LAUNCHER" <<EOF
#!/usr/bin/env bash
export APPIMAGE_EXTRACT_AND_RUN=1
exec "${APPIMAGE}" "\$@"
EOF
    chmod 755 "$LAUNCHER"
    log "Đã tạo wrapper: $LAUNCHER"
else
    if ((WAS_INSTALLED == 0)); then
        rm -f "$LAUNCHER"
        rm -rf "$INSTALL_DIR"
    fi
    die "Không thể khởi chạy AppImage bằng cả FUSE 2 lẫn APPIMAGE_EXTRACT_AND_RUN=1."
fi

# --- Đăng ký desktop entry, icon và MIME (--pt-activate) ---
log "Đăng ký desktop entry, icon và MIME (--pt-activate)..."
activate_env=()
if ((USE_EXTRACT_AND_RUN == 1)); then
    activate_env+=(APPIMAGE_EXTRACT_AND_RUN=1)
fi
if ((ACCEPT_EULA == 1)); then
    activate_env+=(DEBIAN_FRONTEND=noninteractive)
fi

if ! env "${activate_env[@]}" "$APPIMAGE" --pt-activate; then
    if ((WAS_INSTALLED == 0)); then
        warn "Kích hoạt thất bại trên lần cài mới, đang dọn sạch file đã cài dở..."
        rm -f "$LAUNCHER"
        rm -rf "$INSTALL_DIR"
        die "Kích hoạt (--pt-activate) thất bại hoặc EULA chưa được chấp nhận. Đã hoàn tác cài đặt."
    else
        die "Kích hoạt (--pt-activate) thất bại hoặc EULA chưa được chấp nhận. AppImage vẫn còn tại ${APPIMAGE}; chạy lại 'packettracer --pt-activate' hoặc './install.sh --uninstall'."
    fi
fi

# Nếu chạy chế độ dự phòng không FUSE, cập nhật Exec= trong file .desktop để mở từ menu cũng hoạt động
if ((USE_EXTRACT_AND_RUN == 1)); then
    shopt -s nullglob
    for dfile in "${APPS_DIR}"/CiscoPacketTracer*-*.desktop; do
        if ! grep -q 'APPIMAGE_EXTRACT_AND_RUN=1' "$dfile"; then
            sed -i 's|^Exec=|Exec=env APPIMAGE_EXTRACT_AND_RUN=1 |' "$dfile"
        fi
    done
    shopt -u nullglob
    update-desktop-database "$APPS_DIR" >/dev/null 2>&1 || true
fi

# --- Kiểm tra PATH ---
case ":${PATH}:" in
    *":${BIN_DIR}:"*) ;;
    *)
        warn "${BIN_DIR} chưa có trong PATH hiện tại."
        warn "Thêm dòng sau vào ~/.bashrc rồi mở lại terminal:"
        warn "  export PATH=\"\$HOME/.local/bin:\$PATH\""
        ;;
esac

log "Cài đặt hoàn tất! Chạy bằng lệnh: packettracer"
