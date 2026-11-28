# Ink (com.silverai.calendar.lockscreen) — phân tích tính năng Wallpaper / Lock Screen

Nguồn: `/Applications/Ink.app` v1.2.23 (build 149, iOS 18+, SDK 26.4). Phân tích tĩnh bằng REA (`inspect_macho`) và công cụ hệ thống (strings, otool, plutil, metadata App Intents, các file JSON trong bundle).

> Mục 1–11 được viết trước khi có decompiler, dựa trên tên type Swift, key UserDefaults, log string, metadata App Intents, chuỗi localize và JSON template. **Mục 12** bổ sung kết quả decompile bằng REA + Ghidra 12.1.4 cho 4 thành phần chính và sửa một số suy đoán trước đó, nhất là về `WallpaperRenderGate`. Binary có `cryptid 1` nhưng chỉ mã hoá 1 page (4 KB), nên phần còn lại vẫn đọc và decompile được.

---

## 1. Ý tưởng cốt lõi

iOS không cho app nào tự đặt hình nền. Vì vậy Ink:

1. **Tự vẽ toàn bộ lịch/task/quote vào một ảnh** (`lockscreen-calendar-month.heic`). Lịch được vẽ thẳng vào bức ảnh, không phải một lớp phủ.
2. Cung cấp **App Intents** trả về file ảnh đó.
3. Dùng một **Apple Shortcut** do họ phát hành (iCloud link) để gọi intent → `Set Wallpaper` → báo lại cho app.
4. Kích hoạt Shortcut bằng **Automation**: chạy lúc mặt trời mọc hằng ngày, khi nhận notification từ Ink (iOS 27), và khi đóng app lịch hay đóng chính Ink.
5. Những phần cần "live" (sự kiện kế tiếp, task) được tách sang **Widget, Live Activity và Control**, vì iOS tự vẽ chúng theo thời gian thực.

---

## 2. Thành phần bundle

| Thành phần | Vai trò |
|---|---|
| `Ink` (27 MB, Swift/SwiftUI) | App chính: renderer, intents, editor, sync |
| `PlugIns/InkNoteLiveActivityExtension.appex` | WidgetKit extension: widgets, Live Activity, Control "Refresh Lock Screen" |
| App Group `group.com.silverai.calendar.lockscreen.live-activity` | Dữ liệu chia sẻ: `widget-calendar-snapshot.json`, `widget-note-snapshots.json`, `home-widget-config.json`, `shortcut-run-snapshot.json` |
| `CalendarWallpaperTemplates.json` | 20 template wallpaper khai báo bằng JSON (component-based) |
| `BackgroundImages.json` | Catalog ảnh nền remote (`assets.homebod.ai`) |
| `live_acitivity_templates.json`, `Templates.json`, `TemplateUseCases.json`, `OnboardingPreviewTemplates.json` | Template cho Live Activity, widget và onboarding |
| `DailyPageQuotes.json`, `DayVerdictPhrases.json` | Quote hằng ngày, câu "ngày tốt/xấu" (âm lịch) |
| 13 font `.ttf` (Caveat, PatrickHand, Excalifont…) | Font viết tay cho renderer, được copy cả vào extension |
| `BGTaskSchedulerPermittedIdentifiers` | `com.silverai.calendar.lockscreen.calendar-store-refresh` |
| `LSApplicationQueriesSchemes` | `shortcuts` |
| URL scheme | `ink://` |

Framework hệ thống: EventKit, Photos/PhotosUI, ImageIO (HEIC), BackgroundTasks, UserNotifications, ActivityKit, WidgetKit, AppIntents.

---

## 3. App Intents (từ `Metadata.appintents/extract.actionsdata`)

| Intent | Tiêu đề | Output | Mở app | Ghi chú |
|---|---|---|---|---|
| `GetInkWallpaperModeIntent` | Get Ink Wallpaper Mode | String | không | Trả về `lock` / `same` / `same-blur` / `pair` / `pair-blur`, có thể thêm `-redraw` |
| `GenerateLatestWallpaperIntent` | Generate Latest Wallpaper | File (ảnh) | không | Render wallpaper lock screen → HEIC |
| `GenerateHomeScreenWallpaperIntent` | Generate Home Screen Wallpaper | File (ảnh) | không | Render nền của wallpaper hiện tại, **không có lịch**, cho Home Screen |
| `ConfirmWallpaperAppliedIntent` | Confirm Wallpaper Applied | – | không | Action cuối của shortcut, đặt sau Set Wallpaper |
| `RefreshLockScreenIntent` | Refresh Lock Screen | – | không | Siri/Spotlight: chạy shortcut của Ink |
| `TodayScheduleIntent`, `NewEventIntent`, `NewNoteIntent` | | | | App Shortcuts phụ |
| `ToggleCalendarTaskIntent`, `ToggleChecklistItemIntent` | | | | `SessionStarting` (LiveActivityIntent), tick từ widget hoặc Live Activity |
| `ToggleWidgetTaskIntent` | Toggle reminder | | | Tick reminder trong widget |
| `SelectNoteWidgetIntent` + `NoteWidgetNoteEntity` | | | | `WidgetConfiguration` chọn note |
| (ext) `RefreshLockScreenControlIntent` | | | | Control Center / Lock Screen control `…control.refresh-wallpaper` |

Log string trong binary cho thấy luồng bên trong:

```
modeIntent token=…            (GetInkWallpaperModeIntent)
skip-photo-missing            (mode khi ảnh nền của user bị mất)
wallpaperIntent start
wallpaperIntent origin=…      (ai gọi: app-triggered / unattended / legacy…)
wallpaperIntent context built layout=…   (ví dụ weekAndTodayEvents)
wallpaperIntent rendered bytes=…
wallpaperIntent returning ms=…
homeScreenIntent start / rendered bytes=…   → homescreen-background.heic
confirmIntent applied …
```

Lỗi khi thiếu quyền: *"Ink needs full access to your calendar to draw your events…"*. Khi chưa cài shortcut: *"Open Ink to finish setting up your lock screen shortcut first."*

---

## 4. Shortcut "Ink Refresh Lock Screen V2"

- Link cài: `https://www.icloud.com/shortcuts/007226dffb9240439830f196201a5ed6` và `…/dd5b40be467c4ed2aecd38316471b2d7` (V1 và V2; Remote Config `wallpaper_shortcut_v2` chọn bản nào được dùng).
- Luồng, khớp với note trong memory và mô tả của intent:
  1. `GetInkWallpaperModeIntent` → token.
  2. `GenerateLatestWallpaperIntent` → ảnh.
  3. Rẽ nhánh theo token:
     - `lock`: Set Wallpaper chỉ cho Lock Screen.
     - `same` / `same-blur`: cùng ảnh cho cả hai màn hình, Home Screen có thể blur.
     - `pair` / `pair-blur`: gọi thêm `GenerateHomeScreenWallpaperIntent`, đặt ảnh riêng cho Home Screen.
     - `-redraw`: người dùng vừa đổi blur, cần đặt lại Home Screen.
  4. Đặt vào poster hiện tại (`posters.switch`), rồi gọi `ConfirmWallpaperAppliedIntent`.
- App mở shortcut qua `shortcuts://run-shortcut?name=…`, `shortcuts://x-callback-url/run-shortcut?name=…`, `shortcuts://open-shortcut?name=…`, `shortcuts://create-automation`, `shortcuts://automations`.
- Tên shortcut được lưu và theo dõi phiên bản: `ink.wallpaper.shortcut_name.{v1,latest,previous,last_run}`. Khi chạy tên cũ thất bại sẽ có log *"retry on latest after a missing old name"*. Có luồng nâng cấp (`shortcut_upgrade_gate`, `shortcut-upgrade-lock-only`, `shortcut_remove_old`) và cảnh báo *"Two Ink shortcuts are running"*.

### Xác nhận shortcut đã chạy

- `ConfirmWallpaperAppliedIntent` ghi `ink.wallpaper.last_applied_at.v1` và `wallpaperAppliedCount`, rồi xoá notification refresh (`ink.refresh-notification.remove-after-run.*`).
- Intent và extension ghi `shortcut-run-snapshot.json` (`InkShortcutRunSnapshot`) vào App Group.
- App so sánh `last_generated_at` với `last_applied_at`:
  - Đã generate nhưng chưa apply → *"iOS created the wallpaper without applying it"*. App hiện banner `home-wallpaper-fix-banner` và hướng dẫn chọn wallpaper trong Settings → Wallpaper.
  - Không thấy lần chạy nào → *"We couldn't confirm the shortcut ran…"*.
- Phân biệt nguồn chạy: `last_app_triggered_run_at`, `last_unattended_run_at`, `legacy_run_at`. Từ đó app phát hiện automation còn chạy hay không (*"Shortcut added · daily refresh not detected yet"*, *"Daily refresh stopped"*).
- `ink.wallpaper.pending_apply.v1` (kèm `generatedBaselineEpoch`) theo dõi một lần apply đang chờ.
- `shortcut_generation{,.served}.v1` đếm số lần ảnh được phục vụ cho shortcut.

---

## 5. Cơ chế kích hoạt (automation)

| Trigger | Cách hoạt động |
|---|---|
| **At sunrise, daily** | Automation đi kèm shortcut V2, mặc định tắt. Người dùng bật một lần. |
| **When I get a notification from Ink** (iOS 27) | `InkRefreshNotificationScheduler`/`Sender` gửi **local notification im lặng** (không âm thanh, không banner). Title là `Schedule updated`, body kết thúc bằng `… Ink refreshed your lock screen.` (*"Next up at 9:00."*, *"A free day."*, *"All-day today."*, *"Nothing else today."*). Automation lọc theo Title/Body chứa các chuỗi này. Gửi mỗi sáng (`ink.refresh-notification.morning.*`) và mỗi khi lịch đổi. `schedule_digest.v1` lưu digest của lịch để chỉ gửi khi lịch thực sự đổi. Notification bị xoá sau khi shortcut confirm. |
| **App "Is Closed"** | Automation chạy khi đóng app lịch (Calendar/Google/Outlook…) hoặc đóng Ink. Phải bật "Run Immediately" và tắt "Notify When Run". |
| **Nút Update / Control / Siri** | `UpdateLockScreenButton`, `InkRefreshLockScreenControl`, `RefreshLockScreenIntent` → `shortcuts://run-shortcut?name=<tên>` |
| **Push từ server** | `InkPushService`, `registerForRemoteNotifications`, `ink.push.subscribed_topics.v1` dùng cho topic và lịch chia sẻ. Không thấy push trực tiếp chạy wallpaper; nó chỉ khiến app import và lên lịch notification refresh. |
| **BGAppRefreshTask** | `CalendarStoreBackgroundRefresh` (`…calendar-store-refresh`) tải lại lịch Google/Outlook/lịch chia sẻ, phát `ink.calendarStore.didImport`, và có thể kích hoạt notification refresh. Remote config `calendar_refetch_min_minutes` quy định khoảng tối thiểu. |

`ink.refresh_notification.opted_in.v1` lưu việc người dùng đã đồng ý nhận notification. Trong Settings có màn dev *"Test notification automation"* để kiểm tra filter Title/Body.

---

## 6. Nguồn dữ liệu (task, calendar, note)

- **Protocol:** `WallpaperEventSource`, `WallpaperReminderSource` và `LockScreenQuoteWriting`. Renderer chỉ làm việc với model trung lập `WallpaperEvent`, `WallpaperReminder` và `WallpaperNote`.
- **Implementation:**
  - `StoreWallpaperEventSource`: đọc EventKit (`EKEventStore`). Lọc theo `WallpaperCalendarFilter` (`WallpaperCalendarIdsKey`, `ink.calendar.hidden_calendar_ids.v1`, `ink.calendar.ios_sync_enabled.v1`).
  - `WallpaperRemoteEventSource` (có `WindowCache`): sự kiện từ Google (GoogleSignIn), Outlook (MS OAuth PKCE `InkOutlookPKCE`) và lịch chia sẻ, qua `CalendarStoreRepository`.
  - Reminders: EventKit, kèm metadata riêng `ink.reminder.metadata.v1`, `ink.reminder.ink_ids.v1` và quadrant Eisenhower (`ink.reminder.quadrant_repair.v1`).
  - Notes: lưu trong app; có `NoteWallpaperThumbnailCache` và `NotesSingle/Grid/MasonryWallpaperRenderer`.
- Xử lý race khi quyền EventKit vừa được cấp. Log `HOLE#1 fired: granted but status lags`, `HOLE#2 race fired (expect EKEventStoreChanged heal)`, `poll EXHAUSTED … 0 calendars after ~1s` cho thấy app poll khoảng 1 giây và chờ `EKEventStoreChanged`.
- `WallpaperDayAggregateMemo` memo hoá dữ liệu tổng hợp theo ngày (contribution grid, tiến độ).
- Âm lịch: Việt/Trung/Hàn, các ngày tốt xấu (`thienDuc`, `nguyetDuc`, `tamHop`…), lấy câu từ `DayVerdictPhrases.json`.
- Cài đặt dùng chung: `WallpaperFirstWeekday`, `WallpaperTimeFormat`, `ink.calendar.show_lunar.v1`, `ink.calendar.event_color_overrides.v1`.
- Quyền riêng tư: mọi việc render diễn ra trên máy (*"Nothing about your events is uploaded to make it."*).

---

## 7. Pipeline render

```
WallpaperDataProvider ──► WallpaperRenderContext (kích thước màn hình, safe area/LockScreenChromeOverlay,
        │                                        firstWeekday, timeFormat, appearance, luminance)
        ▼
        ▼  (intent render trực tiếp trên MainActor; WallpaperRenderGate chỉ giới hạn render thumbnail, xem 12.4)
WallpaperRenderer (protocol) ── chọn theo WallpaperLayoutKind:
   StackWallpaperRenderer  ← template JSON "kind: drawn, layout: stack" (ghép nhiều component)
   MonthGridWallpaperRenderer, WeekAgendaWallpaperRenderer,
   WeekAndTodayEventsWallpaperRenderer, LunarMonthGridWallpaperRenderer,
   ReminderMatrixWallpaperRenderer, MiniWeekWallpaper,
   NotesSingle/Grid/MasonryWallpaperRenderer
        ▼
WallpaperRenderLayers: Backdrop (ảnh, có dim/blur/crop) → nội dung → WallpaperDecorationLayer
                       (emoji, chữ, nét vẽ, cut-out của người dùng)
        ▼
WallpaperDecodeCache / WallpaperLuminanceMap (độ sáng nền → chọn màu chữ sáng/tối = WallpaperContentAppearance)
        ▼
Mã hoá HEIC (ImageIO) → lockscreen-calendar-month.heic ; homescreen-background.heic
```

- **Template JSON** (`CalendarWallpaperTemplates.json`, schema v1, mặc định là `mix-daily-dashboard`, có thể được thay qua remote config):
  - Mỗi template có `id, kind=drawn, layout=stack, category (classic|schedule|mix), use_case, name{en,vi}, first_weekday, background_dim, vertical_offset, show_week_numbers, image{source,thumbnail}, components[]`.
  - Các loại component: `monthGrid, miniMonth, monthProgress, yearProgress, weekEvents, weekSchedule, weekTimetable, todayList, hourTimeline, timelineCards, reminderList, reminderMatrix, contributionGrid, countdown, quote, lunarMonth`.
  - Mỗi component có style riêng: font (serif/system/tên font), màu ARGB hex, `container{style:card,color,corner}`, `inset`, `gap`, `header`.
- **Phần cho Pro** do remote config quy định: `template_editor_config` gồm `max_components_free`, `pro_component_types`, `max_uploads_*` và `max_selected_backdrops*`. Người dùng Free có số ảnh xoay vòng giới hạn.
- **Backdrop:** `WallpaperBackdrop` (`bundledDefault`, `localImage`, remote catalog), `WallpaperImageCropScreen`, `WallpaperBackdropSignature` (đổi chữ ký → vẽ lại). Có chế độ xoay ảnh mỗi ngày (*"The wallpaper shows one a day, in this order."*). Khi ảnh của người dùng bị mất, mode trả về `skip-photo-missing` (*"Pick your wallpaper photo again"*).
- **Editor:** `WallpaperEditorViewModel` (chạm vào từng phần tử để sửa) và `WallpaperDecorEditorViewModel` (bút, highlighter, chữ, emoji, cắt chủ thể khỏi ảnh). Decor được lưu trong `wallpaper_decorations/`.
- **Lock Screen quote:** `InkLockScreenQuoteWriter` (gõ hoặc đọc chính tả), xoay theo `DailyPageQuotes.json`.
- **Home Screen** (`InkHomeScreenWallpaperStore`): `InkHomeScreenMode`/Option chọn giữa *Same as Lock*, *Blurred behind app icons*, hoặc ảnh khác. Các key liên quan: `home_screen_mode`, `home_screen_blur{,_requested,_applied}`, `home_screen_image_{requested,applied,applied_at}`. Khi `requested` khác `applied`, mode token được gắn thêm `-redraw`.

---

## 8. Collection và trạng thái wallpaper

- `ink.wallpaper.collection.v1`: danh sách wallpaper người dùng đã lưu (template + tuỳ chỉnh).
- `ink.wallpaper.collection.current.v1` và `active_template_snapshot.v1`: wallpaper đang dùng. Snapshot được lưu để intent render được mà không phụ thuộc vào UI.
- `collection.applied_at.v1`, `applied_layout.v1`, `lock_screen_style.v2`.
- Các key `flutter.wallpaper.*` cho thấy bản cũ viết bằng Flutter; `ink.legacy_import.migrated.v1` dùng để migrate sang bản Swift.
- `InkWallpaperFreshness` cho biết wallpaper còn mới hay đã cũ (theo ngày, theo `calendar.last_edited_at`). `InkWallpaperRunLog` là log các lần chạy, hiện ở màn dev *"Last shortcut run"*.
- `InkSetWallpaperFlow` / `SetWallpaperFlowModifier`: luồng "Set as current".
  1. Lưu template làm current.
  2. Nếu chưa có shortcut → `SetupShortcutFlowView` (cài shortcut, bật automation).
  3. Nếu đã có → mở `shortcuts://run-shortcut`, chờ *"Confirming the shortcut ran…"*, rồi báo `WallpaperApplyOutcome`.

---

## 9. Widget, Live Activity và Control (extension)

- **Widgets:**
  - Lịch: `InkCalendarWidget`, `InkCalendarAccessoryWidget` (circular/rectangular/inline cho Lock Screen), `InkAgendaWidget`, `InkTodayScheduleWidget`, `InkTodayTimelineWidget`, `InkUpNextWidget`.
  - Task: `InkTasksWidget`, `InkMonthTasksWidget`, `InkMatrixWidget`, `InkCalendarMatrixWidget`, `InkDateMatrixWidget`, `InkTaskGraphWidget`.
  - Note: `InkNoteWidget`.
- **Kind** dạng `ink.<x>.home` / `ink.calendar.lock`. Template của widget và Live Activity được chọn qua `ink.template.collection.current.{widget,liveActivity}.v1` và `home-widget-config.json`.
- **Nguồn dữ liệu:** extension link EventKit, nhưng phần lớn đọc snapshot JSON trong App Group do app ghi (`widget-calendar-snapshot.json`, `widget-note-snapshots.json`). `EventBoundaryProvider` tạo timeline entry tại ranh giới bắt đầu và kết thúc của từng sự kiện.
- **Live Activity:** `CalendarLiveActivityAttributes` và `NoteLiveActivityAttributes` (`ListTaskLiveView`, `PomodoroLiveView`, `CalendarTemplateLiveView`). Config nằm ở `ink.calendar_la.{enabled,config}.v1`. Activity được khôi phục khi app chạy lại (`revive.notes …`, `live-activity-bg`).
- **Tương tác:** tick task hoặc checklist bằng các LiveActivityIntent (`ToggleCalendarTaskIntent`, `ToggleChecklistItemIntent`, kiểu `SessionStarting`). Các intent này chạy trong process app, ghi EventKit, rồi reload widget.
- **Control:** `InkRefreshLockScreenControl` (`…control.refresh-wallpaper`) → `RefreshLockScreenControlIntent` → mở shortcut. Nếu `shortcut-run-snapshot.json` cho thấy chưa cài shortcut, control báo lỗi `shortcutUnavailable`.

---

## 10. Telemetry liên quan

Analytics: `wallpaper_applied`, `refresh_notification_posted`, `shortcut_legacy_run`, `shortcut_upgrade_gate`, `live_activity_started/ended/update_failed`, `guide_action_tapped`.
Remote Config: `wallpaper_shortcut_run_mode`, `wallpaper_shortcut_v2`, `calendar_refetch_min_minutes`, `background_catalog_url`, `template_editor_config`, `pro_paywall_config_v1`, `in_app_messages_v1`.

---

## 11. Gợi ý áp dụng cho DailyNote

1. **Đối chiếu với code hiện tại.** DailyNote đã có `GetWallpaperModeIntent`, `GenerateLatestWallpaperIntent`, `GenerateHomeScreenWallpaperIntent` và `ConfirmWallpaperAppliedIntent`. Nên bổ sung:
   - Token `-redraw` và `skip-photo-missing`.
   - So sánh `last_generated_at` với `last_applied_at` để hiện banner khi ảnh đã tạo nhưng chưa được áp dụng.
   - Phân biệt lần chạy từ app (`app_triggered`) với lần chạy tự động (`unattended`), để phát hiện automation đã ngừng.
2. **Trigger bằng notification im lặng (iOS 27).** Đây là cách đáng học nhất: notification dùng `interruptionLevel = .passive`, không âm thanh, Title và Body cố định để automation lọc. Chỉ gửi khi digest của lịch thay đổi, và xoá notification sau khi confirm.
3. **Giới hạn số render đồng thời** khi vẽ nhiều thumbnail cùng lúc (như `WallpaperRenderGate`, xem 12.4), để tránh tràn bộ nhớ với ảnh cỡ 1290×2796.
4. **Template dạng JSON component.** Lấy luôn danh sách 16 loại component ở mục 7 làm khung; thêm template mới không cần ra bản cập nhật app.
5. **Tên shortcut có phiên bản và cơ chế fallback** khi người dùng đổi tên hoặc còn giữ bản cũ.

---

## 12. Kết quả decompile (REA + Ghidra 12.1.4)

**Cách làm.** Binary bị strip nên Ghidra chỉ đặt tên hàm dạng `FUN_xxx`. Ghidra cũng không tạo xref cho string literal của Swift, vốn được dựng từ cặp `ADRP+ADD` rồi `sub 0x20 | 0x8000…`. Vì vậy mình tự quét các cặp `ADRP+ADD` trong `__text` để tìm hàm dùng các log string (`wallpaperIntent start`, `modeIntent token=`, `confirmIntent applied `), rồi dùng REA `resolve_containing_procedure` và `procedure_pseudo_code` để decompile. Riêng `WallpaperRenderGate` được tìm qua Swift type descriptor (`0x101375518`) và vtable của nó. Toàn bộ code intent nằm trong `0x100004000–0x10000f000`.

Địa chỉ dưới đây là VA của Ink 1.2.23 (build 149, UUID `410E5C9C-9020-38F4-9527-9E6087B5C04B`).

### 12.1 `GenerateLatestWallpaperIntent.perform()`

Chuỗi async: `0x100009110` → `0x1000098fc` / `0x1000099ac` (MainActor) → `0x100009b3c` → `0x100009178` → `0x1000091d8`.

```swift
// tái dựng từ pseudo-code, giữ nguyên thứ tự và key
func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
    let t0 = ContinuousClock.now
    log("wallpaperIntent start")                                  // [InkShortcut] qua os.Logger
    let ctx = await MainActor.run { WallpaperRenderContext.build() } // data provider: event + reminder source
    if ctx.calendarAccessMissing {                                 // cờ tại ctx+0x44
        throw WallpaperIntentError.calendarAccess                  // "Ink needs full access to your calendar…"
    }
    log("wallpaperIntent context built layout=\(ctx.layout) canvas=\(w)x\(h)")
    // layout enum: 0 monthGrid · 1 lunarMonth · 2 weekAgenda · 3 weekAndTodayEvents
    //              4 reminderMatrix · 5 notesGrid · 6 notesMasonry · 7 notesSingle · 8 stack
    let image = autoreleasepool { renderer.render(ctx, canvas: canvasSize()) }   // 0x10000aeb8
    guard let data = encodeHEIC(image, quality: 1.0) else { throw RenderError } // 0x10000b220
    log("wallpaperIntent rendered bytes=\(data.count) format=heic ms=…")
    let file = IntentFile(data: data, filename: "lockscreen-calendar-month.heic", type: .heic)

    defaults.set(Date().timeIntervalSince1970, forKey: "ink.wallpaper.last_generated_at.v1")
    let modeAt = defaults.double(forKey: "ink.wallpaper.mode_requested_at.v1")
    let isLegacy = consumeModeRequest(modeAt)                      // 0x1003128a0
    log("wallpaperIntent origin=\(isLegacy ? "legacy" : "current")")
    classifyRun()                                                  // 0x100291330
    updateCollectionAppliedState(applied: false)                   // 0x100314428
    log("wallpaperIntent returning ms=…")
    return .result(value: file)
}
```

Một số chi tiết đáng chú ý:

- **Canvas cố định 1290×2796** (iPhone Pro Max, scale 1), hàm `0x100203274`. Nếu tỉ lệ màn hình thật khác `1290/2796 ≈ 0.46137` quá 0.005, chiều rộng được tính lại theo tỉ lệ màn hình. Ảnh sau đó được crop giữa (`0x100203370`, `0x10000ada4`, dùng `CGImageCreateWithImageInRect`). Tỉ lệ mặc định khi không đọc được màn hình là `0.46127 ≈ 1179/2556` (iPhone 15/16 Pro).
- **HEIC** được mã hoá bằng `CGImageDestinationCreateWithData(…, "public.heic")` với `kCGImageDestinationLossyCompressionQuality = 1.0`.
- **Nguồn gọi `legacy` hay `current`** (`0x1003128a0`): so `mode_requested_at` với `ink.wallpaper.mode_request_consumed_at.v1`.
  - Có một yêu cầu mode mới chưa được dùng → shortcut V2 đã gọi `GetInkWallpaperModeIntent` trước đó → `current`. Đánh dấu yêu cầu đó là đã dùng.
  - Không có → shortcut cũ (V1) → `legacy`, ghi `ink.wallpaper.legacy_run_at.v1`. App dựa vào đây để hiện màn "Update your shortcut".
- **Phân loại lần chạy** (`0x100291330`): đọc `ink.wallpaper.last_app_triggered_run_at.v1`.
  - Nếu app vừa mở shortcut trong vòng **900 giây (15 phút)** → lần chạy do app khởi động.
  - Ngược lại → ghi `ink.wallpaper.last_unattended_run_at.v1`, tức automation chạy tự động. Đây là cơ sở cho thông báo "daily refresh not detected / stopped".

### 12.2 `GetInkWallpaperModeIntent.perform()`

Hàm `0x10000ce14`, nhánh async `0x10000e0bc` → `0x10000d7ac`. Token được dựng ở `0x1004377bc`.

Trạng thái Home Screen (`0x1002c48d0`):

| Key | Ý nghĩa |
|---|---|
| `ink.wallpaper.home_screen_mode.v1` | enum: `0 lock_only`, `1 same`, `2 pair`, `3 custom` (ảnh riêng); giá trị lạ → `0` |
| `ink.wallpaper.home_screen_blur.v1` | Bool |
| `ink.wallpaper.home_screen_background.v1` | đường dẫn ảnh Home Screen của người dùng (mode `custom`) |
| `ink.wallpaper.home_screen_blur_applied.v1` | `Bool?`: blur lần trước đã áp dụng (`nil` = chưa biết) |
| `ink.wallpaper.home_screen_image_applied{,_at}.v1` | chữ ký ảnh Home Screen đã áp dụng và thời điểm |
| `ink.wallpaper.home_screen_{blur,image}_requested.v1` | giá trị "đang chờ", chỉ chuyển thành `applied` khi Confirm chạy |

```swift
func perform() async -> some ReturnsValue<String> {
    defaults.set(now, forKey: "ink.wallpaper.mode_requested_at.v1")
    let (mode, blur) = readHomeScreenState()
    let lastBlur: Bool? = defaults.object(forKey: "…home_screen_blur_applied.v1") as? Bool
    var token: String, home: String

    if mode == .custom, let path = homeBackgroundPath, !FileManager.default.fileExists(atPath: path) {
        token = "lock"; home = "skip-photo-missing"                 // ảnh của người dùng đã bị xoá
    } else if mode == .pair || mode == .custom {
        let sig = await renderHomeBackgroundSignature()             // MainActor
        if sig == appliedImageSignature, lastBlur == blur,
           now.timeIntervalSince(appliedImageAt) in 0..<86_400 {    // < 24 giờ
            token = "lock"; home = "skip-unchanged"                  // Home Screen không đổi, khỏi set lại
        } else {
            token = makeToken(lastBlur, mode, blur); home = "set"
            defaults.set(sig, forKey: "…home_screen_image_requested.v1")
        }
    } else {
        token = makeToken(lastBlur, mode, blur)
        home = mode == .lockOnly ? "untouched" : "set"
    }
    defaults.set(blur as NSNumber?, forKey: "…home_screen_blur_requested.v1")
    log("modeIntent token=\(token) mode=\(mode) home=\(home) lastHomeBlur=\(lastBlur) thermal=\(thermalState)")
    return .result(value: token)
}

// 0x1004377bc
func makeToken(_ lastBlur: Bool?, _ mode: Mode, _ blur: Bool) -> String {
    if mode == .lockOnly { return "lock" }
    var t = (mode == .pair || mode == .custom) ? "pair" : "same"
    if blur { t += "-blur" }
    if lastBlur == nil || lastBlur != blur { t += "-redraw" }   // blur vừa đổi → shortcut phải set lại Home
    return t
}
```

Tập token đầy đủ: `lock`, `same`, `same-blur`, `pair`, `pair-blur`, mỗi giá trị trừ `lock` có thể kèm `-redraw`. Shortcut V2 rẽ nhánh bằng điều kiện "contains `same` / `pair` / `blur` / `redraw`".

Hai chi tiết không thể thấy nếu chỉ đọc strings:
- `skip-unchanged`: không set lại Home Screen nếu ảnh không đổi trong 24 giờ, để giảm số lần iOS hỏi quyền và tránh làm nháy màn hình.
- Log luôn ghi kèm `thermalState` (`nominal`/`fair`/`serious`/`critical`). Họ theo dõi việc render bị chậm khi máy nóng.

### 12.3 `ConfirmWallpaperAppliedIntent.perform()`

Hàm `0x100004184`, tiếp nối ở `0x100004720` và `0x1004c37f4`.

```swift
func perform() async {
    defaults.set(now, forKey: "ink.wallpaper.last_applied_at.v1")
    updateCollectionAppliedState(applied: true)        // 0x100314428 → 0x1003149dc
    promoteBlur()      // 0x1002c45d0: blur_requested → blur_applied, rồi xoá requested
    promoteHomeImage() // 0x1002c4708: image_requested → image_applied + image_applied_at
                       //   (requested rỗng → xoá cả applied và applied_at)
    let gen  = defaults.double(forKey: "ink.wallpaper.last_generated_at.v1")
    let mode = defaults.double(forKey: "ink.wallpaper.mode_requested_at.v1")
    log("confirmIntent applied … thermal=\(thermalState)")
    let delivered = await UNUserNotificationCenter.current().deliveredNotifications()
    // lọc các notification refresh (id "ink.refresh-notification.remove-after-run.*")
    // rồi removeDeliveredNotifications → Notification Center sạch sau khi shortcut chạy
}
```

`updateCollectionAppliedState` mở `InkSavedTemplateFileStore`, tìm mục `lockScreen` trong collection rồi ghi thời điểm vào dictionary `ink.wallpaper.collection.applied_at.v1` (key là id của template). Nhờ vậy app biết chính xác design nào đang nằm trên lock screen.

Với cơ chế **requested → applied**: Mode intent chỉ ghi các giá trị `*_requested`, còn Confirm mới chuyển chúng sang `*_applied`. Nếu shortcut chết giữa chừng (người dùng từ chối quyền Set Wallpaper), trạng thái `applied` vẫn giữ giá trị cũ, nên lần chạy sau tự sinh `-redraw` hoặc không bỏ qua Home Screen.

### 12.4 `WallpaperRenderGate`: sửa lại suy đoán ở mục 7

Đây là một **Swift actor dùng như async semaphore**, không phải cơ chế serialize giữa app và intent:

- Singleton tạo ở `0x100bfc2fc`: `inFlight = 0`, `waiters = []`, `limit = 0`, `adaptive = true`.
- `acquire() async -> Bool` (vtable, AsyncFunctionPointer `0x10133b498` → `0x100bfc34c` / `0x100bfc364`):
  - Nếu `adaptive`: `load = aspect × width / 3_606_840`, trong đó 3,606,840 = 1290 × 2796, tức số pixel của Pro Max. Cho phép **3** render song song nếu `load ≤ 1.4`, ngược lại **2**.
  - Nếu không `adaptive`: dùng `limit`.
  - Còn chỗ → `inFlight += 1`. Nếu task đã bị cancel thì `release()` ngay và trả `false`.
  - Hết chỗ → treo task bằng `withCheckedContinuation`, thêm vào `waiters`.
- `release()` (`0x100bfc8e0`): có người chờ → lấy waiter đầu tiên và `resume()` (chuyển chỗ cho nó). Không có ai → `inFlight = max(inFlight - 1, 0)`.
- **Chỉ có hai chỗ dùng:** `NoteWallpaperThumbnailCache` (`0x100beb5d0`) và `SavedTemplateThumbnailCache` (`0x100bf4034`). Mục đích là giới hạn số thumbnail wallpaper được render cùng lúc trong gallery để tránh tràn bộ nhớ. Các intent không đi qua gate này; chúng render thẳng trên MainActor.

### 12.5 Áp dụng cho DailyNote (cập nhật)

1. Áp dụng mô hình **requested → applied** cho trạng thái Home Screen. Chỉ commit trong `ConfirmWallpaperAppliedIntent`, và sinh `-redraw` khi `lastBlurApplied == nil || != blur`.
2. Thêm `skip-unchanged`: lưu chữ ký ảnh Home Screen cùng thời điểm áp dụng, và trả `lock` nếu ảnh không đổi trong 24 giờ.
3. Phát hiện shortcut cũ bằng cặp `mode_requested_at` / `mode_request_consumed_at`, và phân biệt chạy tự động hay do app bằng cửa sổ 15 phút sau `last_app_triggered_run_at`.
4. Render ở một canvas cố định (1290×2796) rồi crop theo tỉ lệ màn hình thật, encode HEIC với quality 1.0.
5. Trong Confirm, xoá các notification refresh đã giao, và ghi `applied_at` theo id của template.
