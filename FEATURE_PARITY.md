> **Update 0.1.3:** lihat CHANGELOG_0.1.3.md untuk audit delta terbaru. Baseline 0.1.2 telah berhasil di CI; cakupan fitur versi 0.1.3 bergantung pada build, integrasi engine, dan pengujian perangkat. Tabel versi lama di bawah dipertahankan sebagai riwayat perbandingan keseluruhan.

> **Update 0.1.2:** lihat CHANGELOG_0.1.2.md untuk implementasi visual remake/interaktif, typed ports, masking/inpainting, A/B, agent history dan ComfyUI. Tabel 0.1.1 dipertahankan sebagai baseline terverifikasi; build 0.1.2 belum diverifikasi.

# OpenTV Mobile 0.1.1 — upstream feature coverage audit

Upstream pinned commit: aa209aa7c926d2a082fdfd1649bf6b8ea78b8da8. Audited source contracts: shared/types.ts, server/index.ts, server/mcp/http.ts, server/mcp/tools.ts, server/interactive/routes.ts, server/remake/routes.ts, server/media/ffmpeg.ts, shared/skill-catalog.ts. See upstream LICENSE and NOTICE.

**Build #1 result:** GitHub Actions failed during Swift compilation with "Missing argument label 'otherRange:' in call" in LocalRender.swift. Replaced the C-imported function with the documented Swift `CMTimeRange.intersection(_:)` instance method. Compile and device verification of this revision are pending.

Legend: NATIVE = implemented in the SwiftUI source, ENGINE = actual upstream endpoint available when privately configured (requires integration test), CONSOLE = advanced user-driven interface for upstream schemas (not a full polished native workflow), PARTIAL = still needs feature work. This is an implementation inventory, not a compatibility certification.

| Original subsystem | Mobile 0.1.1 implementation | Status |
|---|---|---|
| Project home, persistence, create/open/rename/delete, archives | Files sandbox, atomic JSON, import/export archive; project ID remap and unknown node/take metadata preservation | NATIVE, partial archive roundtrip |
| Project/workflow template gallery | 4 pinned offline templates plus engine catalog and instantiate endpoint | NATIVE + ENGINE |
| Canvas workspace | Eight node kinds, DAG connections, drag, pan/zoom, duplicate/rename canvas, undo/redo, duplicate node | NATIVE; advanced port/edge rules still partial |
| Text/script/director generation | Configurable compatible chat endpoint, linked prompts, production skills, output saved to node/takes, storyboard authoring, build shot workflow | NATIVE + ENGINE |
| Character, location, prop and visual consistency | Entity library, lock metadata, style/prompt context; upstream extraction and graph tools through MCP | NATIVE + ENGINE |
| Image nodes and keyframes | Direct compatible images/generations for text-to-image, asset collection, selected take; engine for image editing, references, masks, upscaling | NATIVE + ENGINE; mask drawing UI incomplete |
| Video generation and video model selection | Remote engine nodes/workflows and MCP tool execution; user-managed model catalog and providers | ENGINE; providers required |
| Voiceover/TTS and other audio | Direct compatible speech endpoint, local track mixing, remote generation for music, SFX, native audio and lip-sync | NATIVE + ENGINE |
| Media asset library | Native Files import, preview, add tracks, share, generated output | NATIVE; remote asset operations via MCP |
| Multi-take histories, metadata and A/B | Node take history and output selection, upstream compare template, preserve unknown take fields | NATIVE + ENGINE; detailed compare panel incomplete |
| Timeline editing | Multi-track video/VO/BGM/SFX, trims, constant speed, volume/mute, subtitles, original audio toggle, advanced filter/transition settings | NATIVE + ENGINE |
| Master rendering | AVFoundation local H.264/MP4; engine stitch route for advanced transitions and grading, avoiding silent effect loss | NATIVE + ENGINE |
| 3D director stage | SceneKit simple blockout and reference image; Sculta build/render/stage updates via upstream MCP | NATIVE + ENGINE; full local GLB/Sculta editor incomplete |
| Remote Agents | Native remote chat in plan/canvas-only/auto with on-request permission; approval/deny once, polling and request status | ENGINE; full agent streaming, chooser, tool timeline, queues and history UI partial |
| MCP protocol | Streamable HTTP JSON-RPC initialize, notifications, tools/list, tools/call, resources/list/read, session and protocol headers, explicit confirmation on every invocation | ENGINE, schema-driven native workbench |
| Model provider settings | List, add/edit, catalog-only test, model modality search, Keychain for app-side gateway credentials | ENGINE; some provider-specific custom fields partial |
| Skill marketplace | Nineteen local SKILL.md playbooks; browse live skills, read skill text and enable/disable | NATIVE + ENGINE; install to external host remains server feature |
| Remake/Adapt reference production | 15 exact upstream JSON operations for analysis, casting, drafts, revision, workflow creation, project sequencing | CONSOLE; forms require upstream schemas, media upload UX and per-shot designer incomplete |
| Interactive film/game | 19 exact upstream JSON operations: templates, stories, import, validation, simulation, node generation, batch, render, canvas link/sync and export | CONSOLE; graphical branching story/playback designer incomplete |
| Materials, costs and analytics | Remote preset list/create, model estimate, usage analytics and account status native advanced console | CONSOLE |
| OpenDesign Cloud login, billing/account features | Account tools can be surfaced only if the configured engine exposes authorized MCP account operations; provider BYOK and status independent of cloud account | PARTIAL; no proprietary sign-in executable/native checkout |
| Desktop-only runtime | Electron/Node process management, local CLI discovery/setup, desktop installer, OS integration, ComfyUI/H3 CUDA desktop runtime | NOT PORTABLE AS-IS; run on user's paired engine rather than pretend iPhone runs them |
| UI fidelity & offline | Native SwiftUI with dark theme, adaptive layouts and AVFoundation | PARTIAL; desktop web/desktop full feature parity not verified |

## Important distinction
Remote generation is **not** free/offline by default. All model endpoints are user-configured; actual model availability and charges are determined by provider. Local editing, project management and simple final rendering work without a server in design. The full set of upstream tools uses the privately hosted OpenTV backend and same source contracts.

## Gate
1. Xcode compile and XCTest (includes synthetic render, ZIP round-trip, DAG and MCP JSON tests).
2. Physical iPhone test (touch/UI, memory, file import, media render).
3. Engine integration test with configured authenticated gateway, real MCP handshake, model catalog, one approved generation, one remote timeline render, import outputs.
4. Remaining full-feature work: dedicated native interfaces for interactive stories, remake multi-step production, complete multi-take comparison, advanced image editor, streaming agents and model-specific parameters. No assertion of 100% native parity until all applicable gates pass.
