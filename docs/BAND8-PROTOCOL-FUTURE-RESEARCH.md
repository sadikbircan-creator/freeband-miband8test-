# Band 8 protocol and future-data research

Research companion to \`docs/BAND8-DATA-CHANNEL-RESEARCH.md\`. This document separates protocol-source findings from facts physically verified on the Xiaomi Smart Band 8. A command being present in a shared Xiaomi protobuf map is not evidence that the Band 8 accepts it.

## Evidence labels and scope

- **[SOURCE]** — documented by a cited protocol implementation or source file. This proves that a source describes the command or format, not that the Band 8 firmware supports it.
- **[MEASURED]** — physically observed on a named device and firmware, with diagnostics supporting the result.
- **[TESTED]** — directly tried and reported by the user without a retained diagnostic record.
- **[UNVERIFIED]** — plausible, implemented for another model, or mentioned by a protocol map, but not confirmed on the Band 8.
- **[NOT TESTED]** — no Band 8 probe has been performed for the behavior.

Target device evidence currently recorded in this fork: Xiaomi Smart Band 8, model M2239B1, firmware 2.3.14. The watch-face protocol tests on this unit are described in \`docs/WATCH-FACES.md\`. Do not expand this evidence to other Band 8 revisions or any other Xiaomi model.

## 1. BLE V1 transport

### Service and characteristic roles

- **[SOURCE]** Gadgetbridge's Xiaomi device mapping lists Mi Band 8 among devices using the encrypted BLE V1 service family under FE95: [Gadgetbridge Xiaomi UUID map](https://codeberg.org/Freeyourgadget/Gadgetbridge/src/branch/master/app/src/main/java/nodomain/freeyourgadget/gadgetbridge/devices/xiaomi/XiaomiUuids.java).
- **[SOURCE]** The V1 characteristic roles documented by Freeband's upstream protocol notes are: 0051 command read/replies, 0052 command write/acknowledgements, 0053 activity-file transfer, and 0055 data upload. See [BLE-V1.md](https://github.com/cobanov/freeband/blob/main/docs/BLE-V1.md#characteristics).
- **[SOURCE]** In the same source map, 0050 is read-only but its meaning is unknown; 0054 and 0056–0057 are also undocumented/unknown in that mapping. Do not assign a role to them based on their properties alone.
- **[SOURCE]** The detailed characteristic table was measured/documented on a Xiaomi Watch S1 Active, not on the Band 8. It is a V1 reference, not a complete Band 8 packet capture. Freeband's Band 8 watch-face transfer on FE95/0055 is separately **[MEASURED]** on M2239B1 / firmware 2.3.14.
- **[NOT TESTED]** No role is established here for 0058, 0059 or 005A on the Band 8. A broad 0050–005A range must not be treated as a list of known channels.

### Authentication and encryption

- **[SOURCE]** The V1 reference describes a three-message authentication exchange, HKDF-SHA256 session-key derivation and AES-128-CCM encrypted messages. See [BLE-V1.md](https://github.com/cobanov/freeband/blob/main/docs/BLE-V1.md#authentication).
- **[SOURCE]** Freeband's Band 8 path uses the V1 session and its existing key-management flow for tested watch-face operations.
- **[UNVERIFIED]** Exact counter, nonce and acknowledgement details from another V1 device must not be assumed to be physically measured on every Band 8 firmware.
- Security rule: never store or commit authentication keys, pairing payloads, raw login exchanges, MAC addresses, serial numbers, CoreBluetooth identifiers or unredacted diagnostic logs.

## 2. Data received from the band

### Device and session data

| Data / operation | Evidence for Band 8 | Notes and next safe check |
|---|---|---|
| Model and firmware | **[MEASURED]** Existing Band 8 watch-face diagnostic record reports M2239B1 / 2.3.14. | Read-only device-info probe; retain only model/firmware fields. |
| Battery | **[UNVERIFIED]** Command 2/1 appears in shared Xiaomi capability maps and Freeband code. | Confirm response shape and units on Band 8 before changing UI assumptions. |
| Device state / storage status | **[UNVERIFIED]** Several 2/* status commands are described by other-model sources. | Probe one read-only command at a time; unknown fields must remain opaque. |
| Session events | **[SOURCE]** V1 carries asynchronous command replies/events over its read/write characteristics. | Band 8 event IDs and payload meanings need a sanitized capture before implementing new actions. |

### Daily activity and health files

- **[SOURCE]** Shared Xiaomi activity parsers describe daily detail, daily summary, sleep, manual-sample and workout file families. See [Gadgetbridge activity parser sources](https://codeberg.org/Freeyourgadget/Gadgetbridge/src/branch/master/app/src/main/java/nodomain/freeyourgadget/gadgetbridge/service/devices/xiaomi/activity/).
- **[UNVERIFIED]** The existence of a parser in a shared project does not establish that every version/subtype is emitted by the Band 8. The full \`docs/ACTIVITY.md\` map in this fork is primarily inherited from Band 10/10 Pro work; keep that provenance visible.
- **[UNVERIFIED]** Daily steps, distance, calories, per-minute activity, resting/average/minimum/maximum heart rate and daily summary metrics need Band 8 file-level comparison against what the band itself displays.
- **[UNVERIFIED]** Manual sample type constants in the shared parser include heart rate (0x11), SpO2 (0x12), stress (0x13) and temperature (0x44). This is parser-source evidence, not a Band 8 measurement.
- **[UNVERIFIED]** Sleep files may describe sleep sessions and stage/sample blocks, including deep/light/REM/awake in some device formats. Do not promise REM, respiration, sleep HR or sleep SpO2 for the Band 8 until a Band 8 file is decoded and checked against the band's own sleep report.
- **[UNVERIFIED]** Workout summaries, lap/interval details, heart-rate zones and GPS tracks have model- and firmware-dependent versions. Do not map unsupported workout subtypes into user-visible Band 8 metrics merely because another model's parser accepts them.
- File transfer safety: a file fetch timeout is not a parser failure. ACK/clear operations can remove a file from the band; only acknowledge a fully stored and successfully parsed file under the explicit user setting. Never change the existing clear-after-sync policy as part of this research.

### Live data and raw sensors

- **[SOURCE]** Shared Xiaomi capability maps describe live daily statistics (8/45 start, 8/46 stop, 8/47 data) and workout live data (including 8/50). Check the exact code/docs provenance before using these on a specific target.
- **[UNVERIFIED]** Live steps, heart rate, calories and activity state on the Band 8 need a direct capture with timestamps and a comparison to the band's display.
- **[SOURCE]** A raw sensor batch command (8/53) and accelerometer/gyroscope fields appear in sources for other Xiaomi models.
- **[NOT TESTED]** Do not send 8/53 to the Band 8 yet. Its support, field layout, sample rate, start/stop lifecycle, keepalive and power impact are not established. First inspect passive Band 8 traffic during an ordinary workout; only then consider a strictly user-started, short, opt-in probe with explicit stop and no background sampling.
- **[UNVERIFIED]** HRV, breathing rate, skin temperature and other derived measurements may occur in some data variants; no Band 8 field map is established here.

## 3. Commands sent to the band and events initiated by the band

| Family | Examples in shared protocol sources | Band 8 status |
|---|---|---|
| Watch faces (4/*) | List, activate, delete, prepare install, install result, complication/resource operations | **[MEASURED]** List/activate/delete/install flow on M2239B1 / 2.3.14. **[UNVERIFIED]** Resource edit and any read-back/download command. |
| Notifications (7/*) | Send a notification, dismiss/open actions, notification icons | **[UNVERIFIED]** The shared map describes these commands; verify the Band 8 display/action response and account for iOS notification privacy. |
| Find Phone / Find Band (2/17, 2/18) | Watch asks phone to ring; phone asks watch to vibrate | **[UNVERIFIED]** Keep model-specific behavior separate; an acknowledgement alone does not prove that vibration or UI occurred. |
| Alarms and reminders (17/*) | Read/write alarm and reminder schedules | **[UNVERIFIED]** No Band 8 read/write round-trip captured. |
| Calendar (12/*) | Send calendar events | **[UNVERIFIED]** Requires EventKit permission and a Band 8 payload/limit test. |
| Weather (10/*) | Current and forecast data | **[UNVERIFIED]** Need payload schema, units, forecast horizon and stale-data behavior on Band 8. |
| User profile and goals (8/*) | Height/weight/profile, step goals, monitoring configuration | **[UNVERIFIED]** Keep read and write probes separate; never set a user's values during discovery. |
| Music / media (18/*) | Media metadata and key events | **[UNVERIFIED]** iOS media-session access is limited; do not promise generic third-party app playback control. |
| Quick apps / RPK (20/*) | List, install and exchange messages with quick apps | **[UNVERIFIED]** No Band 8 support evidence in this fork. |
| Phonebook (21/*) | Contacts transfer | **[UNVERIFIED]** No Band 8 round-trip; requires Contacts permission and a privacy review. |
| GNSS / location (16/*) | Satellite/location assistance | **[NOT TESTED]** No basis to claim Smart Band 8 has this capability; do not send commands. |
| NFC / eSIM (5/*, 9/*) | Payment/card or cellular-profile features in some device families | **[NOT TESTED]** Do not infer hardware support on the standard Band 8. |
| Firmware OTA (2/5 or vendor update flow) | Firmware transfer/update | **[NOT TESTED]** High risk; explicitly out of scope for exploratory probing. |

### Band-originated events

- **[SOURCE]** The shared protocol map includes events such as Find Phone, weather refresh, notification actions and workout/GPS state requests.
- **[UNVERIFIED]** Which of these are emitted by the Band 8 and their exact event payloads.
- iOS note: a third-party app cannot freely read every other app's notification content. iOS notification forwarding/ANCS behavior is owned by the operating system and must not be confused with a Freeband command that sends Freeband's own notification text to the band.

## 4. iOS and BLE lifecycle constraints

- **[SOURCE]** CoreBluetooth can restore selected central-manager state and deliver some Bluetooth events while an app is backgrounded; iOS still controls suspension, wake time and execution budget. See [Apple CoreBluetooth background processing](https://developer.apple.com/library/archive/documentation/NetworkingInternetWeb/Conceptual/CoreBluetooth_concepts/CoreBluetoothBackgroundProcessingForIOSApps/PerformingTasksWhileYourAppIsInTheBackground.html).
- **[UNVERIFIED]** A continuously available raw sensor stream in the background is not guaranteed. It must not be the design premise for future features.
- The band and Mi Fitness may contend for the same BLE connection/session. A user-facing feature should explain when Mi Fitness must be closed and must not silently take over or leave a long-running BLE operation.
- Keep protocol parsing free of CoreBluetooth I/O. Keep session ownership, queueing and cancellation in the BLE layer. A user-started live/raw-sensor operation must always have an explicit stop path and a bounded duration.

## 5. Recommended verification order

1. Read-only Band 8 probe: device info, battery and basic state; record only sanitized values and firmware.
2. Activity inventory: capture today/past file IDs and metadata, then fetch one file at a time without enabling ACK/delete. Compare decoded fields against the band's own screen.
3. Data-class verification: daily summary/detail, manual HR/SpO2/stress, sleep and workout separately. Mark absent files distinctly from parse failures.
4. Live stats: short foreground capture with start/stop boundaries and comparison to the band display.
5. Event capture: passively observe band-originated events during ordinary interactions before sending experimental commands.
6. Only after the above, test low-risk write operations one by one (for example one temporary alarm or weather update) with the user's explicit consent and a read-back where supported.
7. Raw sensor batches, RPK, GPS/GNSS, NFC/eSIM and OTA remain deferred until a Band 8-specific source or passive capture establishes a meaningful, safe target.

## 6. Repository implementation boundary

- The only code feature in this work is the local watch-face BIN library. The data classes above are research notes, not new runtime support.
- Do not copy or translate AGPL Gadgetbridge implementation code into Freeband. Record protocol facts and source links, then implement independently.
- Do not add Band 10/10 Pro behavior to the Band 8 profile, and do not let unsupported device families fall back to Band 8 commands.
- No physical Band 8 test of the new library storage path has been performed by this change. The library operates locally; install still uses the already-tested Band 8 watch-face path.


## 7. 2026-11-29 çapraz model araştırması

Güncel model karşılaştırması, Band 8 protokol notlarından ayrı tutulmalıdır. Ayrıntılı kaynaklı sentez: [XIAOMI-BAND8-11-RESEARCH-2026-11-29.md](XIAOMI-BAND8-11-RESEARCH-2026-11-29.md).

- [CODE] Gadgetbridge Band 8'i yüksek destekli; Band 9 ve Band 10'u büyük ölçüde destekli; Band 11'i ise deneysel olarak listeliyor. Bu destek sınıfları Freeband uyumluluk beyanı değildir.
- [CODE] Band 11 için toplulukta görülen 4.100.139 firmware kaydı ile Xiaomi'nin resmi SSS sayfasındaki fabrika sürümü 4.200.055 aynı değildir. Fark, cihaz/region/firmware varyantı incelenmeden tek bir protokol profiline indirgenmemelidir.
- [OFFICIAL] Band 11 donanımında optik nabız/SpO₂, ivmeölçer, jiroskop, pusula ve BLE 5.4 listelenir; resmi SSS REM uyku, solunum hızı ve uyku HRV özelliklerini de açıklar. Bunlar donanım/ürün özellikleridir, üçüncü taraf BLE erişim kanıtı değildir.
- [CODE] Gadgetbridge'nin genel Xiaomi protobuf notları geçmiş aktivite senkronunda nabız, SpO₂, stres ve uyku evresi gibi alanları listeler; aynı belgeler deneysel/cihazdan cihaza değişen kapsamı ve Band 8 yürüyüş kaydındaki ayrıntı eksiklerini de belirtir.
- [CODE] Geçmiş dosya senkronu ile canlı nabız/ham sensör erişimi farklı yeteneklerdir. Genel Gadgetbridge notları üçüncü taraf istemciler için gerçek zamanlı nabız erişimini desteklenmeyen bir alan olarak tanımlar; Band 8 için ayrıca fiziksel yakalama gerekir.
- [COMMUNITY] Band 10 kadran toolkit'i AOD ve kaynak blokları dahil farklı bir dosya yapısını araştırır. Bu format Band 8 parser'ına eklenmemeli.
- [CODE] Mi Fitness iOS sandbox export projesi elle dosya dışa aktarması gerektirir; kullanıcının hedeflediği otomatik ve düzenli HealthKit aktarımının yerine geçmez.

### Geliştirme kararı

- Band 8'de 8/53 raw sensor batch komutunu gönderen runtime kodu ekleme. Önce pasif trafik, alan şeması ve Band 8 firmware kanıtı toplanmalı; sonra yalnız kullanıcı onayıyla kısa, ön planda test yapılmalı.
- Band 9/10/11 için Band 8 profiline fallback ekleme.
- Mi Fitness bulut/Android araştırmasını iOS yerel BLE API'si gibi sunma.
- Sağlık/aktivite dosyası ACK/clear davranışını araştırma bulguları nedeniyle değiştirme.
