# OpenTV Studio Mobile 0.1.3

Baseline: OpenTV Studio Mobile 0.1.2, build #4 succeeded; eight simulator screens captured in run 51011908790. This update extends the native source without changing the upstream Apache-2.0 base or exposing credentials.

## Native additions

- Canvas: explicit typed input-port chooser, connection inventory and removal, legacy input handling, graph validation.
- Masking: brush, erase/restore, rectangular mask, undo/redo, adjustable overlay; transparent PNG and optional authorized external inpainting request.
- Timeline: native AVFoundation/Core Image color presets and controls, overlapping fade/dissolve/slide/wipe transitions, audio fades and retimed subtitles. Rendering remains limited to contiguous visual track and bounded 720p/1080p projects.
- Interactive film: embedded AVPlayer/still preview, branching and conditions, variables, timed choice and timeout controls, editable hotspot and QTE events, event-linked scene validation. Native touch branch modes include tappable zones, simplified character positioning with dwell confirmation, and drag-prop choice selection. Full desktop character animation and advanced event/player semantics remain partial.
- **Remake Studio:** Files video/portrait upload with bounded multipart staging, real upstream sample catalog and trim, version creation, replan/model options, editable draft structure, local structural QC, server frame/film QC and shot revision proposals.
- **3D Stage:** multiple primitives and static, untextured embedded-triangle GLB imports (bounded to 48 MB, eight models), object transforms/materials, camera/lighting, render reference PNGs at 1080 resolutions, attach to canvas outputs. No CAD/boolean sculpting, animation/skinning, texture maps, compressed GLB or GLB export.
- **Remote Agent:** actual upstream SSE snapshots and polling fallback; selector for available agents/models/reasoning, session history and live tool/plan/message progress, queue edit/remove/dispatch, confirmed choice responses and permission requests.

- **Template & provider catalog:** searchable engine-published gallery with metadata and preview; confirmed creation, polling, cancellation, output import and custom graph save/delete. Four upstream templates operate offline. Provider defaults/notes, modality/provider/availability filters, and read-only model parameter schemas.
- **OpenDesign account:** engine account status, OAuth browser handoff only through upstream response, poll/cancel/logout/workspace selector, workspace-scoped balance and read-only membership offers. Proprietary auth execution remains on engine; no native subscription purchases.

## Validation

- Original source is pinned in UPSTREAM.txt. Local JSON/template/DAG and structural tests run on Linux; Swift syntax parsing is not Xcode type checking.
- CI includes new tests for mask transparency/restore, typed ports, QTE branching, color-graded transition output and additional connector fixtures.
- No real account, paid model job, production server or physical iPhone was used. Remote operations require the user's configured authenticated HTTPS engine, and costs/permissions depend on that provider.
- Local ComfyUI/Python/CUDA/H3 and desktop Electron runtime are not bundled; remote ComfyUI/MCP is supported separately.
