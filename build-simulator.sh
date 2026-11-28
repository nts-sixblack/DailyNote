#!/bin/bash
#
# Build file .app cho Simulator bằng cách trả lời từng câu hỏi.
#
# Cách dùng:
#   1. Chép file này vào cạnh file .xcodeproj hoặc .xcworkspace của dự án bất kỳ.
#   2. Lần đầu chạy:  chmod +x build-simulator.sh
#   3. Chạy:          ./build-simulator.sh
#
# Mỗi câu hỏi đều có sẵn lựa chọn mặc định, không chắc thì cứ nhấn Enter.
# Kết quả nằm trong thư mục dist/, gồm file .app và file .zip để gửi cho người khác.

set -uo pipefail

OUTPUT_DIR="dist"

cd "$(dirname "$0")" || exit 1

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'
  exit 0
fi

if [ -t 1 ]; then
  BOLD=$'\033[1m' DIM=$'\033[2m' RED=$'\033[31m' GREEN=$'\033[32m' YELLOW=$'\033[33m' RESET=$'\033[0m'
else
  BOLD='' DIM='' RED='' GREEN='' YELLOW='' RESET=''
fi

info() { echo "${DIM}$*${RESET}"; }
warn() { echo "${YELLOW}$*${RESET}"; }
die() { echo "${RED}Lỗi: $*${RESET}" >&2; exit 1; }

# choose "Câu hỏi" <mặc định, đếm từ 1> "lựa chọn 1" "lựa chọn 2"...
# Kết quả nằm trong CHOICE, đếm từ 0. Chỉ có một lựa chọn thì chọn luôn, không hỏi.
choose() {
  local title=$1 default=$2 i=1 item answer
  shift 2
  if [ "$#" -eq 1 ]; then
    CHOICE=0
    info "$title: $1"
    return
  fi
  echo
  echo "${BOLD}$title${RESET}"
  for item in "$@"; do
    if [ "$i" -eq "$default" ]; then
      printf '  %2d) %s %s(mặc định)%s\n' "$i" "$item" "$GREEN" "$RESET"
    else
      printf '  %2d) %s\n' "$i" "$item"
    fi
    i=$((i + 1))
  done
  while :; do
    printf '  Nhập số rồi Enter [%d]: ' "$default"
    IFS= read -r answer || die "không đọc được câu trả lời."
    answer=${answer:-$default}
    case "$answer" in
      '' | *[!0-9]*) ;;
      *)
        if [ "$answer" -ge 1 ] && [ "$answer" -le "$#" ]; then
          CHOICE=$((answer - 1))
          return
        fi
        ;;
    esac
    warn "  Hãy nhập một số từ 1 đến $#."
  done
}

# Đọc JSON bằng plutil có sẵn trên macOS, để script không cần cài thêm gì.
json_get() { plutil -extract "$2" raw -o - "$1" 2>/dev/null; }

json_lines() {
  local i=0 value
  while value=$(json_get "$1" "$2.$i"); do
    echo "$value"
    i=$((i + 1))
  done
}

index_of() {
  local needle=$1 i=0 item
  shift
  for item in "$@"; do
    if [ "$item" = "$needle" ]; then
      echo "$i"
      return 0
    fi
    i=$((i + 1))
  done
  return 1
}

xcode_list() { xcodebuild -list -json "$@" 2>/dev/null | sed -n '/^{/,$p'; }

command -v xcodebuild >/dev/null || die "không tìm thấy xcodebuild. Hãy cài Xcode trước."
xcodebuild -version >/dev/null 2>&1 ||
  die "xcodebuild chưa dùng được. Hãy mở Xcode một lần, rồi chạy: sudo xcode-select -s /Applications/Xcode.app"

CACHE_DIR="$HOME/Library/Caches/build-simulator/$(basename "$PWD")-$(pwd | cksum | cut -d' ' -f1)"
DERIVED_DATA="$CACHE_DIR/DerivedData"
LOG_FILE="$CACHE_DIR/build.log"
LAST_RUN="$CACHE_DIR/last-run"
TEMP_JSON="$CACHE_DIR/tmp.json"
mkdir -p "$CACHE_DIR" || exit 1

select_container() {
  local containers=() labels=() path
  for path in *.xcworkspace *.xcodeproj; do
    [ -e "$path" ] || continue
    containers+=("$path")
    case "$path" in
      *.xcworkspace) labels+=("$path  (workspace, dự án dùng CocoaPods thì chọn cái này)") ;;
      *) labels+=("$path") ;;
    esac
  done
  [ "${#containers[@]}" -gt 0 ] || die "không có file .xcodeproj hay .xcworkspace nào cạnh script này ($PWD)."
  choose "Build từ file nào?" 1 "${labels[@]}"
  CONTAINER_PATH=${containers[$CHOICE]}
  case "$CONTAINER_PATH" in
    *.xcworkspace) CONTAINER_FLAG=-workspace ;;
    *) CONTAINER_FLAG=-project ;;
  esac
}

run_pod_install() {
  command -v pod >/dev/null || die "dự án dùng CocoaPods nhưng máy chưa có lệnh pod. Cài bằng: brew install cocoapods"
  # CocoaPods bị crash nếu terminal không dùng UTF-8.
  LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 pod install || die "pod install thất bại."
}

# Có Podfile mà Pods chưa cài hoặc đã cũ thì build chắc chắn hỏng, nên xử lý trước.
check_pods() {
  [ -f Podfile ] || return 0
  if ls ./*.xcworkspace >/dev/null 2>&1 && [ -f Pods/Manifest.lock ] && [ -f Podfile.lock ] &&
    cmp -s Podfile.lock Pods/Manifest.lock; then
    return 0
  fi
  choose "Dự án có Podfile nhưng Pods chưa được cài hoặc đã cũ. Chạy pod install không?" 1 \
    "Có, chạy pod install" "Không, bỏ qua (nhiều khả năng build sẽ lỗi)"
  [ "$CHOICE" -eq 0 ] && run_pod_install
}

select_scheme() {
  local schemes=() own=() others=() configs=() labels=() line name project key default=1 idx

  info "Đang đọc danh sách scheme, dự án lớn có thể mất một lúc..."
  xcode_list "$CONTAINER_FLAG" "$CONTAINER_PATH" >"$TEMP_JSON"
  key=project
  [ "$CONTAINER_FLAG" = -workspace ] && key=workspace
  while IFS= read -r line; do schemes+=("$line"); done < <(json_lines "$TEMP_JSON" "$key.schemes")
  [ "${#schemes[@]}" -gt 0 ] || die "không đọc được scheme nào từ $CONTAINER_PATH. Hãy thử mở dự án bằng Xcode xem có lỗi không."

  # Workspace dùng Pods liệt kê cả scheme của thư viện, nên ưu tiên scheme của chính dự án.
  CONFIGS=()
  for project in *.xcodeproj; do
    [ -e "$project" ] || continue
    xcode_list -project "$project" >"$TEMP_JSON"
    while IFS= read -r line; do own+=("$line"); done < <(json_lines "$TEMP_JSON" project.schemes)
    if [ "${#CONFIGS[@]}" -eq 0 ]; then
      while IFS= read -r line; do CONFIGS+=("$line"); done < <(json_lines "$TEMP_JSON" project.configurations)
    fi
  done
  [ "${#CONFIGS[@]}" -gt 0 ] || CONFIGS=(Debug Release)

  labels=()
  for name in "${schemes[@]}"; do
    if [ "${#own[@]}" -gt 0 ] && index_of "$name" "${own[@]}" >/dev/null; then
      labels+=("$name")
    else
      others+=("$name")
    fi
  done
  if [ "${#labels[@]}" -eq 0 ]; then
    labels=("${others[@]}")
    others=()
  fi
  if [ "${#others[@]}" -gt 0 ]; then
    labels+=("Xem thêm ${#others[@]} scheme khác (thường là của thư viện)")
  fi

  # Scheme trùng tên dự án thường là app chính.
  name=${CONTAINER_PATH%.*}
  if idx=$(index_of "$name" "${labels[@]}"); then default=$((idx + 1)); fi
  choose "Build scheme nào? (scheme thường trùng tên app)" "$default" "${labels[@]}"
  if [ "${#others[@]}" -gt 0 ] && [ "$CHOICE" -eq $((${#labels[@]} - 1)) ]; then
    choose "Chọn scheme" 1 "${others[@]}"
    SCHEME=${others[$CHOICE]}
  else
    SCHEME=${labels[$CHOICE]}
  fi
}

select_config() {
  local labels=() name default=1 i=1
  for name in "${CONFIGS[@]}"; do
    case "$name" in
      Debug) labels+=("$name  (build nhanh, dùng khi đang phát triển)") ;;
      Release)
        labels+=("$name  (giống bản phát hành, nên chọn khi gửi cho người khác)")
        default=$i
        ;;
      *) labels+=("$name") ;;
    esac
    i=$((i + 1))
  done
  choose "Build cấu hình nào?" "$default" "${labels[@]}"
  CONFIG=${CONFIGS[$CHOICE]}
}

# Tìm target app trong scheme để biết tên file .app và các simulator được hỗ trợ.
# Trả về lỗi khi scheme không tạo ra app, ví dụ scheme của một thư viện.
read_app_settings() {
  local i=0 type platforms found=-1 fallback=-1 settings
  info "Đang đọc thông tin của scheme $SCHEME..."
  xcodebuild -showBuildSettings -json "$CONTAINER_FLAG" "$CONTAINER_PATH" -scheme "$SCHEME" \
    -configuration "$CONFIG" 2>/dev/null | sed -n '/^\[/,$p' >"$TEMP_JSON"
  while type=$(json_get "$TEMP_JSON" "$i.target"); do
    settings="$i.buildSettings"
    type=$(json_get "$TEMP_JSON" "$settings.PRODUCT_TYPE") || type=''
    if [ "$type" = com.apple.product-type.application ]; then
      found=$i
      break
    fi
    [ "$(json_get "$TEMP_JSON" "$settings.WRAPPER_EXTENSION")" = app ] && [ "$fallback" -lt 0 ] && fallback=$i
    i=$((i + 1))
  done
  [ "$found" -ge 0 ] || found=$fallback
  [ "$found" -ge 0 ] || return 1

  settings="$found.buildSettings"
  PRODUCT=$(json_get "$TEMP_JSON" "$settings.FULL_PRODUCT_NAME") || return 1
  platforms=$(json_get "$TEMP_JSON" "$settings.SUPPORTED_PLATFORMS") || platforms=iphonesimulator
  SIM_PLATFORMS=()
  for i in $platforms; do
    case "$i" in *simulator) SIM_PLATFORMS+=("$i") ;; esac
  done
  [ "${#SIM_PLATFORMS[@]}" -gt 0 ]
}

platform_label() {
  case "$1" in
    iphonesimulator) echo "iOS Simulator" ;;
    appletvsimulator) echo "tvOS Simulator" ;;
    watchsimulator) echo "watchOS Simulator" ;;
    xrsimulator) echo "visionOS Simulator" ;;
    *) echo "$1" ;;
  esac
}

select_platform() {
  local labels=() name
  for name in "${SIM_PLATFORMS[@]}"; do labels+=("$(platform_label "$name")"); done
  choose "Build cho loại simulator nào?" 1 "${labels[@]}"
  PLATFORM=${SIM_PLATFORMS[$CHOICE]}
}

select_arch() {
  # visionOS Simulator chỉ chạy trên Apple Silicon.
  if [ "$PLATFORM" = xrsimulator ]; then
    ARCH_MODE=current
    return
  fi
  choose "Mac nào sẽ chạy file này?" 1 \
    "Mọi Mac, cả Apple Silicon lẫn Intel (nên chọn khi gửi cho người khác, build lâu hơn)" \
    "Chỉ loại Mac đang dùng ($(uname -m), build nhanh hơn, chọn khi mục trên bị lỗi)"
  ARCH_MODE=universal
  [ "$CHOICE" -eq 1 ] && ARCH_MODE=current
}

select_signing() {
  choose "Ký app bằng gì?" 1 \
    "Ad-hoc (không cần tài khoản Apple, đủ để chạy trên simulator)" \
    "Theo cài đặt của dự án (chọn khi mục trên bị lỗi)"
  SIGN_MODE=adhoc
  [ "$CHOICE" -eq 1 ] && SIGN_MODE=project
}

select_clean() {
  choose "Có build lại từ đầu không?" 1 \
    "Không, dùng lại phần đã build để nhanh hơn" \
    "Có, build sạch (chọn khi kết quả có vẻ cũ hoặc gặp lỗi lạ)"
  CLEAN_MODE=no
  [ "$CHOICE" -eq 1 ] && CLEAN_MODE=yes
}

offer_gitignore() {
  git rev-parse --is-inside-work-tree >/dev/null 2>&1 || return 0
  git check-ignore -q "$OUTPUT_DIR/x" && return 0
  choose "Thêm $OUTPUT_DIR/ vào .gitignore để không commit nhầm file build?" 1 "Có" "Không"
  if [ "$CHOICE" -eq 0 ]; then
    if [ -s .gitignore ] && [ -n "$(tail -c 1 .gitignore)" ]; then echo >>.gitignore; fi
    echo "$OUTPUT_DIR/" >>.gitignore
  fi
}

save_last_run() {
  {
    printf 'CONTAINER_FLAG=%q\n' "$CONTAINER_FLAG"
    printf 'CONTAINER_PATH=%q\n' "$CONTAINER_PATH"
    printf 'SCHEME=%q\n' "$SCHEME"
    printf 'CONFIG=%q\n' "$CONFIG"
    printf 'PLATFORM=%q\n' "$PLATFORM"
    printf 'PRODUCT=%q\n' "$PRODUCT"
    printf 'ARCH_MODE=%q\n' "$ARCH_MODE"
    printf 'SIGN_MODE=%q\n' "$SIGN_MODE"
  } >"$LAST_RUN"
}

show_build_failure() {
  echo
  echo "${RED}${BOLD}Build thất bại.${RESET} Các lỗi chính:"
  grep -E ' error: |^error: |^xcodebuild: error' "$LOG_FILE" | sed 's/^/  /' | sort -u | head -20
  echo
  if grep -qE 'requires a development team|No signing certificate|[Pp]rovisioning profile' "$LOG_FILE"; then
    echo "Gợi ý: lỗi về ký app. Chạy lại và chọn cách ký khác."
  fi
  if grep -qE "[Cc]ould not find module .* for target|building for .*-simulator|No such module|Undefined symbols? for architecture x86_64" "$LOG_FILE" &&
    [ "$ARCH_MODE" = universal ]; then
    echo "Gợi ý: có thể một thư viện không hỗ trợ đủ loại chip. Chạy lại và chọn \"Chỉ loại Mac đang dùng\"."
  fi
  if grep -qE 'Unable to find a destination|is not installed' "$LOG_FILE"; then
    echo "Gợi ý: máy thiếu simulator này. Mở Xcode > Settings > Components để tải về."
  fi
  echo "Log đầy đủ: $LOG_FILE"
}

# ---- Chọn cấu hình ----

REUSE=no
if [ -f "$LAST_RUN" ]; then
  # shellcheck disable=SC1090
  . "$LAST_RUN"
  if [ -e "${CONTAINER_PATH:-}" ]; then
    arch_text="mọi Mac"
    [ "$ARCH_MODE" = current ] && arch_text="chỉ Mac này"
    choose "Lần trước bạn build: $SCHEME, $CONFIG, $(platform_label "$PLATFORM"), $arch_text. Làm gì tiếp?" 1 \
      "Build lại y như vậy" "Chọn lại từ đầu"
    [ "$CHOICE" -eq 0 ] && REUSE=yes
  fi
fi

if [ "$REUSE" = yes ]; then
  check_pods
  CLEAN_MODE=no
else
  # pod install có thể tạo ra workspace mới, nên phải chạy trước bước chọn file.
  check_pods
  select_container
  while :; do
    select_scheme
    select_config
    read_app_settings && break
    warn "Scheme \"$SCHEME\" không tạo ra app chạy được trên simulator. Hãy chọn scheme khác."
  done
  select_platform
  select_arch
  select_signing
  select_clean
fi
offer_gitignore

# ---- Build ----

BUILD_ARGS=(build "$CONTAINER_FLAG" "$CONTAINER_PATH" -scheme "$SCHEME" -configuration "$CONFIG"
  -destination "generic/platform=$(platform_label "$PLATFORM")" -derivedDataPath "$DERIVED_DATA")

if [ "$ARCH_MODE" = universal ]; then
  BUILD_ARGS+=(ONLY_ACTIVE_ARCH=NO "ARCHS=arm64 x86_64")
else
  BUILD_ARGS+=(ONLY_ACTIVE_ARCH=NO "ARCHS=$(uname -m)")
fi
if [ "$SIGN_MODE" = adhoc ]; then
  BUILD_ARGS+=("CODE_SIGN_IDENTITY=-" CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= PROVISIONING_PROFILE_SPECIFIER=)
fi
[ "$CLEAN_MODE" = yes ] && rm -rf "$DERIVED_DATA"

echo
echo "${BOLD}Đang build, việc này có thể mất vài phút...${RESET}"
info "$(printf '%q ' xcodebuild "${BUILD_ARGS[@]}")"

# Log đầy đủ ghi vào file, màn hình chỉ hiện bước đang chạy.
xcodebuild "${BUILD_ARGS[@]}" 2>&1 | tee "$LOG_FILE" | awk -v tty="$([ -t 1 ] && echo 1)" '
  /^(CompileSwift|SwiftCompile|CompileC|Ld|CodeSign|ProcessInfoPlistFile|CopySwiftLibs) / {
    if (tty) { count++; printf "\r\033[K  %d bước: %s %s", count, $1, $NF; fflush() }
  }
  END { if (tty) printf "\r\033[K" }'
BUILD_STATUS=${PIPESTATUS[0]}
if [ "$BUILD_STATUS" -ne 0 ]; then
  show_build_failure
  exit "$BUILD_STATUS"
fi

# ---- Đóng gói ----

APP_PATH="$DERIVED_DATA/Build/Products/$CONFIG-$PLATFORM/$PRODUCT"
if [ ! -d "$APP_PATH" ]; then
  # Dự án có đường dẫn build riêng thì tìm app mới nhất trong Build/Products.
  APP_PATH=$(find "$DERIVED_DATA/Build/Products" -type d -name "$PRODUCT" -not -path '*/PlugIns/*' -not -path '*/Watch/*' 2>/dev/null | head -1)
fi
[ -n "$APP_PATH" ] && [ -d "$APP_PATH" ] || die "build xong nhưng không tìm thấy $PRODUCT. Log đầy đủ: $LOG_FILE"

APP_PLIST="$APP_PATH/Info.plist"
EXECUTABLE=$(plutil -extract CFBundleExecutable raw -o - "$APP_PLIST" 2>/dev/null) || EXECUTABLE=''
VERSION=$(plutil -extract CFBundleShortVersionString raw -o - "$APP_PLIST" 2>/dev/null) || VERSION=''
BUNDLE_ID=$(plutil -extract CFBundleIdentifier raw -o - "$APP_PLIST" 2>/dev/null) || BUNDLE_ID=''
MIN_OS=$(plutil -extract MinimumOSVersion raw -o - "$APP_PLIST" 2>/dev/null) || MIN_OS=''

ZIP_NAME=$(printf '%s' "${PRODUCT%.app}-$CONFIG${VERSION:+-$VERSION}-Simulator.zip" | tr ' /' '--')
mkdir -p "$OUTPUT_DIR" || exit 1
rm -rf "${OUTPUT_DIR:?}/$PRODUCT" "${OUTPUT_DIR:?}/$ZIP_NAME"
# ditto giữ nguyên chữ ký và symlink trong .app, lệnh zip thông thường dễ làm hỏng.
ditto "$APP_PATH" "$OUTPUT_DIR/$PRODUCT" || die "không chép được .app vào $OUTPUT_DIR."
ditto -c -k --sequesterRsrc --keepParent "$OUTPUT_DIR/$PRODUCT" "$OUTPUT_DIR/$ZIP_NAME" || die "không nén được file zip."

save_last_run

ARCHS_BUILT=$(lipo -archs "$OUTPUT_DIR/$PRODUCT/$EXECUTABLE" 2>/dev/null) || ARCHS_BUILT=''

echo
echo "${GREEN}${BOLD}Build thành công!${RESET}"
echo "  App:       $PWD/$OUTPUT_DIR/$PRODUCT"
echo "  File gửi:  $PWD/$OUTPUT_DIR/$ZIP_NAME ($(du -h "$OUTPUT_DIR/$ZIP_NAME" | cut -f1 | tr -d ' '))"
[ -n "$ARCHS_BUILT" ] && echo "  Chip:      $ARCHS_BUILT"
[ -n "$MIN_OS" ] && echo "  Yêu cầu:   simulator từ phiên bản $MIN_OS trở lên"
if [ "$ARCH_MODE" = universal ] && [ -n "$ARCHS_BUILT" ]; then
  case "$ARCHS_BUILT" in
    *arm64*x86_64* | *x86_64*arm64*) ;;
    *) warn "  Chú ý: dự án chỉ build được cho $ARCHS_BUILT, nên file này không chạy trên mọi Mac." ;;
  esac
fi
echo
echo "Người nhận cần Mac có Xcode: giải nén file zip, rồi kéo file .app thả vào cửa sổ Simulator."

# ---- Bước tiếp theo ----

BOOTED_NAMES=()
BOOTED_IDS=()
while IFS= read -r line; do
  BOOTED_NAMES+=("$(echo "$line" | sed -E 's/^ *(.*) \([0-9A-F-]{36}\).*/\1/')")
  BOOTED_IDS+=("$(echo "$line" | sed -E 's/.*\(([0-9A-F-]{36})\).*/\1/')")
done < <(xcrun simctl list devices booted 2>/dev/null | grep '(Booted)')

NEXT_LABELS=("Xong" "Mở thư mục kết quả trong Finder")
if [ "${#BOOTED_NAMES[@]}" -gt 0 ]; then
  for name in "${BOOTED_NAMES[@]}"; do NEXT_LABELS+=("Cài và mở thử trên simulator đang chạy: $name"); done
fi
choose "Làm gì tiếp?" 1 "${NEXT_LABELS[@]}"
case "$CHOICE" in
  0) ;;
  1) open -R "$OUTPUT_DIR/$ZIP_NAME" ;;
  *)
    DEVICE=${BOOTED_IDS[$((CHOICE - 2))]}
    xcrun simctl install "$DEVICE" "$OUTPUT_DIR/$PRODUCT" || die "không cài được lên simulator."
    if [ -n "$BUNDLE_ID" ]; then
      xcrun simctl launch "$DEVICE" "$BUNDLE_ID" >/dev/null || die "đã cài nhưng không mở được app."
    fi
    echo "${GREEN}Đã cài và mở app trên simulator.${RESET}"
    ;;
esac
