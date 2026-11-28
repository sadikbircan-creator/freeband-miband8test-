# Installed watch-face preview/read-back research

Date: 2026-11-29  
Scope: Xiaomi Smart Band 8, Freeband iOS, branch `beta/development`.

## Goal

Show a thumbnail for each face already installed on the band, ideally by retrieving the face or its preview directly from the band. If the band does not expose image/file read-back, use the metadata it does expose to match the face against a public online catalogue and obtain a known preview/BIN from that catalogue.

This document records research and a safe experiment plan. It does not add speculative BLE commands or change watch-face behavior.

## Current Freeband implementation

- `Command{4,0}` requests the installed-face inventory.
- The current parser reads `watchface(6).watchfaceList(1).watchface[]` and extracts:
  - field 1: face ID (UTF-8 numeric string),
  - field 2: name,
  - field 3: active flag,
  - field 4: can-delete flag.
- Freeband currently discards the remaining fields in each item. It does not retain the raw protobuf response for later analysis.
- The current list command is an inventory operation only. No read/download command is implemented.
- Freeband already has a BIN preview decoder: `MiWatchFacePreview.decode(_:) `. It reads the embedded preview block from a local BIN and decodes the supported pixel/RLE formats.
- The current import/preview path therefore works when a BIN is already available on the phone; it does not prove that the band can return that BIN.

## What the protocol research establishes

### Confirmed from the current protocol map

The documented Xiaomi protobuf watch-face service currently exposes:

- `Command{4,0}`: list installed faces.
- `Command{4,1}`: activate a face by ID.
- `Command{4,2}`: delete a face by ID.
- `Command{4,4}`: prepare an upload/install.
- `Command{4,5}`: install result.
- `Command{4,10}`: query supported watch-face complications.
- `Command{4,11}`: request/edit watch-face resources; the documented AstroBox flow returns an expected slice length and then uploads image/font data (types 48/53).

The inventory item schema documented by Freeband's protocol research includes fields 1, 2, 3, 4, 5, 6 and 11. AstroBox's schema also describes metadata such as version code, edit capability and supported image format. None of the documented fields is a binary file or preview-image payload.

The current protocol map describes `4,11` as an editing/upload flow, not a read-back/download flow. It must not be treated as a download command without a captured response proving that behavior.

### What is not established

- No documented Xiaomi Smart Band 8 command has yet been found that downloads an installed watch-face BIN.
- No documented command has yet been found that returns a screenshot of the current watch display.
- The fact that the band can list, activate and delete installed faces does not imply that it can export their files.
- Gadgetbridge's recent “show watchface preview” capability is not evidence by itself that the preview is downloaded from an installed band; the common installer workflow can preview a local BIN before upload.

These are research findings, not proof that a hidden/private read-back command is impossible. A targeted BLE capture is still needed.

## Candidate routes, in priority order

### Route A — Look for an actual on-band read-back operation

1. Preserve a baseline capture of a normal `Command{4,0}` inventory response.
2. Parse and log every field in each watch-face item, including currently ignored fields 5, 6 and 11, plus unknown protobuf fields where possible.
3. Compare the response for:
   - a built-in face,
   - a custom face installed from a known BIN,
   - the same custom face after activation.
4. Check whether the band advertises edit capability or image format for a given item.
5. Investigate `Command{4,10}` and `Command{4,11}` only from source-backed schemas and passive captures first. Do not send guessed subtype values or mutate face resources during discovery.
6. If a response contains a length, offset, image block, file identifier or data-transfer negotiation, design a read-only experiment around that exact observed structure.

Success criterion: the band returns image bytes, a preview block, or a complete/partial face file that can be decoded independently.

### Route B — Match band metadata against an online catalogue

This is the strongest fallback if no read-back path exists.

Collect locally from the band:

- model and hardware identifier (already available through device info where returned),
- firmware version,
- every installed face ID,
- face name,
- active state and deletable state,
- all additional face-item fields,
- raw inventory response for diagnostics (with identifiers/secrets excluded from shared logs).

Matching order:

1. **Exact face ID + model** — strongest key. Search the public catalogue for the exact ID and confirm the target device family.
2. **Exact face ID across model variants** — retain as a candidate only; the same ID can be reused or cross-model files can install with incorrect layout.
3. **Normalized name + model** — case-fold, trim whitespace, normalize Unicode, remove harmless punctuation, and compare exact names.
4. **Name + creator / catalogue metadata** — if available, use creator, category, publish date and model compatibility as additional evidence.
5. **Visual similarity** — if a candidate preview is found, compare it to a user-supplied photograph/screenshot of the band face using perceptual hashes and image embeddings. This is a tie-breaker, not proof.
6. **Manual confirmation** — show candidate thumbnails and confidence labels; never silently assign a weak match.

Candidate sources:
- AmazfitWatchfaces community catalogue and its public search/download pages.
- Community tools/apps that explicitly browse AmazfitWatchfaces and provide Smart Band 8 faces.
- Public repositories containing BIN files and their preview images.
- Mi Fitness watch-face service endpoints are not assumed to be public or stable. A third-party Mi Fitness server emulator demonstrates endpoint names such as list/detail/download, but it is not a supported public API and should not be hard-coded as a production dependency.

Important limitation: catalogue lookup can return a preview for a known downloadable face, but cannot prove that the exact same binary is currently installed unless ID/model/name and, ideally, binary hash match.

### Route C — Use a local BIN cache

Whenever a user imports or installs a BIN through Freeband:

- retain a local copy (subject to user-visible storage controls),
- index it by face ID, model profile, normalized name, file size and SHA-256,
- generate normal and AOD previews from the local BIN,
- when the band inventory is read, join installed IDs to the local cache.

This gives exact previews for faces installed through Freeband, even if the band cannot export them. It does not cover faces installed earlier through Mi Fitness or another app unless a matching BIN is imported or found online.

### Route D — Physical screen capture as a last resort

A camera photograph of the band can be used as a user-assisted visual reference, but it is not a protocol-level screenshot and is not suitable for automatic, repeatable capture. No verified Band 8 screenshot command has been identified.

## Proposed data model for a preview result

Each installed face should eventually have a preview source and confidence:

- `on_device_readback`: image/file bytes returned by the band; exact.
- `local_bin_cache`: BIN previously imported by Freeband; exact if ID/model/hash match.
- `catalogue_exact_id`: online catalogue item matches exact ID and model; strong candidate, not proof of byte identity.
- `catalogue_name_match`: name/model match only; medium or low confidence.
- `manual_photo`: user-provided visual reference; approximate.
- `unavailable`: no reliable preview source.

The UI should distinguish exact previews from catalogue matches and show the source. A catalogue match must never be presented as a screenshot captured from the band.

## Safe experiment plan

1. Use the existing Band 8 watch-face inventory operation only; do not install, delete, activate, or edit anything during the first capture.
2. Capture a raw inventory response with at least one known custom face and one built-in face present.
3. Repeat after activating the custom face, without changing the installed set.
4. Compare every protobuf field and any associated data-channel traffic.
5. If the list response exposes only metadata, move to catalogue matching and local caching rather than guessing a file-download command.
6. Only test a newly discovered read command after its request/response schema is grounded in source or a passive capture, and keep the first test read-only.
7. Do not publish raw BLE authentication payloads, pairing keys, MAC addresses or device identifiers in public issues/PRs. Redact them from any shared diagnostic log.

## Current conclusion

The direct BIN/preview read-back route is **unproven**. The documented inventory command returns metadata, not a face file. The most practical implementation path is a hybrid:

1. first test whether the band returns any additional image/file metadata or bytes;
2. add a local BIN cache for faces installed/imported by Freeband;
3. build an online catalogue resolver keyed primarily by exact face ID + model, with name and visual matching as fallbacks;
4. label all catalogue-derived previews as matches, not device captures.

No speculative BLE command or watch-state mutation should be added until the read-back experiment provides evidence.
