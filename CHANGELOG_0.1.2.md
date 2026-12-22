# OpenTV Studio Mobile 0.1.2

This revision starts from verified 0.1.1 build #2, commit 8852dc627ba9137442ef83e7759b490acfdba35c. The original unsigned IPA remains available independently. The source below must pass CI before it is considered a build.

## New implementations
- **ComfyUI remote workspace:** private HTTPS gateway, Keychain token, import API workflow JSON, schema check, submit prompt, poll history, list and download outputs, save project assets, queue removal scoped to the submitted ID. Separate optional Streamable HTTP MCP endpoint and token. No local GPU is claimed. ComfyUI workflows with partner/API nodes may run on CPU orchestration hosts; models executed locally still require appropriate compute. Actual server integration not tested.
- **Remake Studio:** native reference analysis input for story or authorized HTTPS video, session history, analysis beats/suggestions, script drafting, editable shots/cast/location, draft save, selected model settings, and workflow creation through exact upstream endpoints. Does not have full reference file upload, automatic QC UI, or all advanced replan controls (console remains available).
- **Interactive films:** project/template selection, blank/script/template creation, native branch graph, scene title/dialogue/visual prompts, next scene, choices and simple conditions/variables, safe scene add/remove, revision check on save, server validation and all-path simulation, media preview, generate node and export playable ZIP. Advanced hotspot/QTE motion UI and embedded interactive player remain incomplete; export/player uses upstream engine.
- **Native masks/image edits:** draw, undo/clear, save transparent PNG mask, explicit provider-compatible multipart images/edits request and import resulting image into Assets. Actual provider execution not tested.
- **Canvas connection rules:** typed ports, mode-aware first/last frame, lip-sync, reference-video/audio and output-type aware link validation. Single-slot occupancy respected for new connections. Existing legacy graphs preserved. A/B native comparison of locally available image/video/audio/text takes and selection.
- **Remote agent sessions:** history picker, resume previous conversation, status polling, one-time permissions, targeted stop. True SSE streaming, advanced queue UI and provider-specific choice cards remain incomplete.
- **Tests:** Comfy workflow parser, output filename safety, local graph validation, typed ports and mask image checks. Existing synthetic video rendering and archive tests retained.

## Still partial
Advanced local timeline transitions/grading continue to use upstream engine; full SceneKit/Sculta native editor, all desktop-specific model/provider settings, OpenDesign account billing, complete interactive event designer and true streaming agent UI require further work. Desktop Python/ComfyUI/GPU runtimes are not embedded in iOS. The complete template catalog comes from the linked engine, while 4 offline upstream templates remain bundled.

## References
- Original pinned OpenTV: https://github.com/nexu-io/opentv
- ComfyUI official server API: https://docs.comfy.org/development/comfyui-server/comms_routes
- ComfyUI official developer overview: https://docs.comfy.org/development/overview
- ComfyUI partner nodes: https://docs.comfy.org/tutorials/partner-nodes/overview

No production API key, GPU server or external model job was used in development. Test on hardware and authenticated engine/ComfyUI before relying on real generation.
