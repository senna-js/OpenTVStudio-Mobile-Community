> Revisi 0.1.1: lihat FEATURE_PARITY.md untuk daftar lebih baru. Tabel di bawah adalah baseline 0.1.0.

# Peta porting

Upstream: `nexu-io/opentv` (commit tepat lihat UPSTREAM.txt). File referensi yang dibaca: shared/types.ts, shared/asset-types.ts, shared/editor-subtitle.ts, server/projects/schema.ts, server/projects/archive.ts, server/projects/archive-upload.ts, server/index.ts, docs/PRODUCT_SPEC.md, docs/MCP.md, templates/workflows, skills. Native UI, project store, local render dan network client ditulis untuk iOS. Template dan file skill berasal dari upstream.

| Fitur | Jalur mobile 0.1.0 | Batas |
|---|---|---|
| Native project dashboard | SwiftUI, sandbox folder | Tidak ada login OpenDesign |
| Canvas | Node jenis upstream, pan via scrolling, zoom, drag, DAG validation, multi-canvas | Belum port semua handle/port validation, edit mask, rich preset visual |
| Storyboard | Shot list editor, image reference, character/style metadata | Tidak ada auto storyboard creation dari output LLM |
| Assets | Import Files, preview, local share | File dapat diimpor tanpa server |
| Timeline | Tracks video/audio-VO/BGM/SFX, start/trim/duration, mix/volume/mute, simple captions, local export | Tidak mendukung transition, speed ramp, layered visual track atau color grading |
| Render | AVFoundation H.264 still writer dan composition export MP4; aspect-fit | 720p/1080p, maksimum 10 menit, 100 clips; uji device diperlukan |
| 3D | SceneKit basic stage dan reference snapshot | Tidak menyertakan engine Rust Sculta atau editor 3D kompleks |
| Templates | 4 graph JSON dari repo; remote catalog melalui API | Tidak membundel ratusan aset media/CDN; jumlah katalog bergantung engine |
| Skills | 19 SKILL.md preview dan prompt context | Tidak menginstal atau menjalankan shell |
| AI text | Native OpenAI-compatible chat request | Key pengguna, endpoint trusted |
| Image/video/audio/lip-sync | Remote OpenTV run/cancel/status/import-export | Provider di server; model/fitur tergantung upstream |
| Agent | Native text provider + remote mode plan/on-request | Tool approval, local CLI, streaming agent tool UI belum dipindahkan |
| MCP | Catalog asli /api/mcp/config; agents pada upstream | Belum MCP host generik atau tools/call lokal |
| Archive | OpenTV project.json, canvases, assets; path checks dan copy import | Tidak lossless: unknown node fields sebagian dipertahankan, custom editor timelines/interactive modes/take metadata kompleks perlu implementasi lanjutan |
| Cost | Explicit user confirmation for remote submission | Tidak ada estimate/pricing live |
| OTA / unsigned | GitHub Actions tests dan unsigned IPA packaging | Tidak ada signing otomatis |

## Kriteria release

Alpha source: file lengkap, struktur/parse dan fixture lulus. Build beta: simulator tests dan iOS device compile lulus. Device beta: import 2 video dan audio, trim, render 10 detik, playback MP4, reimport project, gesture canvas; uji 3D dan memory di iPhone. Integration beta: pasang private engine, upload project copy, run satu node text/image dengan biaya yang telah disetujui, polling job, download hasil dan render final lokal. Tidak menandai fitur sebagai verified sebelum tes terkait selesai.
