#!/usr/bin/env bash
# Cài đặt Cisco Packet Tracer 9.2.0 (gói .deb dạng AppImage wrapper) trên Fedora
# theo mô hình user-level (~/.local/opt/pt và ~/.local/bin/packettracer).
#
# Cách dùng:
#   ./install.sh [đường_dẫn.deb]
#   ./install.sh --accept-eula [đường_dẫn.deb]
#   ./install.sh --uninstall
#   ./install.sh --help

set -euo pipefail

readonly DEFAULT_DEB_NAME="CiscoPacketTracer_920_Ubuntu_64bit.deb"
readonly INSTALL_DIR="${HOME}/.local/opt/pt"
readonly APPIMAGE="${INSTALL_DIR}/packettracer.AppImage"
readonly BIN_DIR="${HOME}/.local/bin"
readonly LAUNCHER="${BIN_DIR}/packettracer"
readonly APPS_DIR="${HOME}/.local/share/applications"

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
  --accept-eula    Tự động chấp nhận EULA (không mở màn hình hỏi EULA)
  --uninstall      Gỡ cài đặt Packet Tracer và hủy đăng ký desktop/MIME
  -h, --help       Hiển thị hướng dẫn này

Mặc định tìm file '${DEFAULT_DEB_NAME}' cùng thư mục với script.
Lưu ý: Chạy dưới quyền user thường (KHÔNG dùng sudo).
EOF
}

# --- Phân tích tham số ---
ACTION="install"
ACCEPT_EULA=0
DEB_ARG=""

while (($# > 0)); do
    case "$1" in
        --uninstall)
            ACTION="uninstall"
            shift
            ;;
        --accept-eula)
            ACCEPT_EULA=1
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

# --- Kiểm tra hệ điều hành ---
if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    if [[ "${ID:-}" != "fedora" && "${ID_LIKE:-}" != *fedora* ]]; then
        die "Script này dành cho Fedora (phát hiện: ${PRETTY_NAME:-unknown})."
    fi
    log "Hệ điều hành: ${PRETTY_NAME:-Fedora}"
fi

# Chạy AppImage, tự fallback sang APPIMAGE_EXTRACT_AND_RUN=1 nếu FUSE 2 không chạy được
run_appimage_cmd() {
    local target="$1"
    shift
    if "$target" --help >/dev/null 2>&1; then
        "$target" "$@"
    else
        APPIMAGE_EXTRACT_AND_RUN=1 "$target" "$@"
    fi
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
    log "Đã gỡ cài đặt Cisco Packet Tracer."
    exit 0
fi

# --- Tìm và kiểm tra file .deb ---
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
        log "Cài các gói phụ thuộc bắt buộc còn thiếu: ${missing_req[*]}"
        sudo dnf install -y --setopt=install_weak_deps=False "${missing_req[@]}" \
            || die "Không thể cài các gói bắt buộc qua dnf."
    else
        log "Đã đủ các gói phụ thuộc bắt buộc."
    fi

    if ((${#missing_fuse[@]} > 0)); then
        log "Thử cài FUSE 2 (${missing_fuse[*]}) để chạy AppImage trực tiếp..."
        if ! sudo dnf install -y --setopt=install_weak_deps=False "${missing_fuse[@]}"; then
            warn "Không cài được FUSE 2; sẽ dùng chế độ dự phòng APPIMAGE_EXTRACT_AND_RUN=1."
        fi
    fi
}

install_missing_deps

# --- Giải nén .deb vào thư mục tạm ---
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

log "Kiểm tra và giải nén file .deb..."
if ! ar t "$DEB" | grep -q '^data\.tar\.'; then
    die "File .deb không hợp lệ hoặc không chứa data.tar.*: $DEB"
fi

(cd "$TMP" && ar x "$DEB")

shopt -s nullglob
DATA_FILES=("$TMP"/data.tar.*)
shopt -u nullglob
((${#DATA_FILES[@]} > 0)) || die "Không tìm thấy data.tar.* sau khi giải nén .deb."

tar -xf "${DATA_FILES[0]}" -C "$TMP"

SRC_APPIMAGE="$TMP/opt/pt/packettracer.AppImage"
[[ -f "$SRC_APPIMAGE" ]] || die "Không tìm thấy opt/pt/packettracer.AppImage trong file .deb."

# --- Cài đè an toàn ---
if [[ -x "$APPIMAGE" ]]; then
    log "Phát hiện bản cài cũ tại $APPIMAGE, deactivate trước khi cài đè..."
    run_appimage_cmd "$APPIMAGE" --pt-deactivate \
        || warn "Bỏ qua lỗi deactivate bản cũ."
fi

install -d -m 755 "$INSTALL_DIR" "$BIN_DIR"
install -m 755 "$SRC_APPIMAGE" "$APPIMAGE"
log "Đã cài AppImage vào: $APPIMAGE"

# --- Kiểm tra FUSE 2 và tạo launcher ---
USE_EXTRACT_AND_RUN=0
if "$APPIMAGE" --help >/dev/null 2>&1; then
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
    die "Kích hoạt (--pt-activate) thất bại hoặc EULA chưa được chấp nhận."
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
