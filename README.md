# OpenTV Studio Mobile

**An unofficial, native iOS creative production studio inspired by OpenTV.** Design AI-assisted film workflows, develop scripts and storyboards, manage visual references, compose media on a timeline, and render a final MP4 locally on your iPhone or iPad. Connect a trusted OpenTV engine or ComfyUI server when you need remote AI generation.

![iOS 17+](https://img.shields.io/badge/iOS-17%2B-000000?logo=apple&logoColor=white)
![SwiftUI](https://img.shields.io/badge/Swift-SwiftUI-F05138?logo=swift&logoColor=white)
[![License: Apache 2.0](https://img.shields.io/badge/License-Apache%202.0-blue.svg)](LICENSE)
![Version 0.1.3](https://img.shields.io/badge/version-0.1.3-16A34A)

> **Development status: alpha.** The 0.1.3 source baseline passed GitHub Actions XCTest and the ARM64 unsigned IPA build, and the native application launched in an iOS simulator. The clean copy includes the workflows needed to reproduce those checks. Physical-device compatibility and authenticated, live AI engine integration still need independent testing. This is a community port, not an official release or a full desktop replacement.

[Download and build](#installation) · [Features](#features) · [Screenshots](#screenshots) · [User guide](#in-app-setup-and-user-guide) · [Configuration](#connect-an-opentv-engine) · [Documentation](#documentation) · [License](#license-and-attribution)

## Screenshots

The repository includes a read-only **Capture native simulator screenshots** workflow. Run it from **Actions** to generate actual native-app screenshots with synthetic demo data. A successful run provides a downloadable screenshots artifact. No old private screenshot gallery, account data, or AI-generated mockups are included in this clean source snapshot.

## Features

| Workspace | Capabilities in 0.1.3 | Processing |
| --- | --- | --- |
| Project library | Create, edit, duplicate canvases, import/export ZIP archives, and reopen local projects | Local |
| Canvas | Eight node types, typed ports, explicit input selection, connection inventory, cycle prevention, drag, pan/zoom, undo/redo, node inspection and take history | Local / optional engine |
| Storyboard & World Bible | Shot durations, visual and motion prompts, dialogue, characters, locations, props, style-lock metadata and reference assets | Local / optional AI |
| Assets | Import images, video, audio and text from Files; preview, save outputs and add media to timeline | Local |
| Image editor | Brush, eraser/restore, rectangle selection, opacity, undo/redo, transparent PNG mask and compatible inpainting requests | Local mask; remote generation |
| Timeline | Video and stills, voice, BGM, SFX, trim, constant speed, mute, volume and subtitles | Local |
| Color & transitions | Color presets, brightness/contrast/saturation, fade, dissolve, wipe and slide transitions | Local |
| 3D Stage | Multi-object blockout, static untextured GLB import, transforms, materials, camera controls, lighting, PNG reference export | Local |
| Remake Studio | Authorized reference video/photo uploads, analysis, trim, versions, editable drafts, model replan, structural QC and engine QC proposals | Engine |
| Interactive Studio | Branching scenes, choices, variables, condition rules, timed events, hotspots, QTE, native preview and simplified touch interaction modes | Native editor/player plus engine |
| AI Director | Select production skills, write briefs, use a configured compatible text endpoint, save responses as nodes | Remote AI |
| Agent sessions | Select available agents/models, SSE live status, polling fallback, session history, queued responses, permission and choice cards | Engine |
| Workflow Gallery | 4 bundled upstream templates, searchable engine catalog, custom template management and import | Local + optional engine |
| Skills & models | 19 bundled production playbooks, remote catalog, model filters and parameter-spec inspection | Local + optional engine |
| ComfyUI | API workflow JSON import, submit, history polling, output downloads, scoped queue removal and optional MCP connection | External ComfyUI |
| OpenDesign account | Engine-provided authorization handoff, status, workspace, balance and read-only membership offers | Engine |

### What runs on the device?

The editor is written in SwiftUI with UIKit, AVKit, AVFoundation, Core Image and SceneKit. It does not embed the desktop Electron/Node.js UI or a WebView. Local project editing, asset management, simple color grading, transitions, 3D reference rendering and final MP4 export do not require an AI account.

AI inference, advanced production operations, the upstream agent runtime, and GPU-intensive image/video generation require a compatible external service. Connecting MCP does not move a GPU model onto an iPhone. Provider access, hardware requirements and usage charges depend on the service you configure.

## Installation

### Option A — Download an unsigned IPA

**Build status:** the 0.1.3 source baseline previously passed the simulator and unsigned IPA build. Run the included workflow in this repository for a fresh, independently verifiable artifact.

1. Open **Actions**, select the latest successful **Build native unsigned IPA** run, and download **OpenTVStudio-unsigned** under Artifacts. GitHub sign-in may be required, and artifacts can expire.
2. Extract the artifact ZIP to obtain OpenTVStudio-unsigned.ipa and its SHA-256 checksum.
3. Verify the checksum on macOS with the command below, from the extracted directory.

~~~bash
shasum -a 256 -c OpenTVStudio-unsigned.ipa.sha256
~~~

4. Sign the IPA using a legitimate iOS development or distribution workflow compatible with your device. An unsigned IPA is **not** directly installable using ordinary iOS installation, and this project does not provide a certificate, provisioning profile, or signing service. For a physical device, use your own Apple development account and applicable provisioning requirements.

If the artifact has expired, use Option B to build a fresh copy. No App Store availability is claimed.

### Option B — Build with GitHub Actions (no Mac required locally)

1. Fork or clone this repository. The native Swift source, tests and XcodeGen project specification are tracked directly in Git.
2. Open **Actions → Build native unsigned IPA → Run workflow**, select main, and start the run. A push to main can also trigger the build.
3. The workflow validates the checked-out source tree, resolves ZIPFoundation, generates an Xcode project, runs XCTest on an iPhone simulator, builds the ARM64 iOS application, and packages the unsigned IPA with a SHA-256 checksum.
4. Once the run is green, download **OpenTVStudio-unsigned** under Artifacts. Do not use the artifact from a failed or unrelated run.

Build directly from the tracked `App/`, `Tests/`, and `project.yml` files. No historical archive or migration step is required.

### Option C — Build from source in Xcode

**Requirements:** macOS, compatible Xcode with the iOS SDK and simulator, XcodeGen, Git, and an internet connection to resolve Swift package dependencies. Minimum target is iOS 17.0; the project targets iPhone and iPad. Replace `OWNER/REPOSITORY` with the current repository path shown on GitHub.

~~~bash
git clone https://github.com/OWNER/REPOSITORY.git OpenTVStudio-Mobile
cd OpenTVStudio-Mobile
python3 scripts/check_source.py
brew install xcodegen
xcodegen generate
open OpenTVStudio.xcodeproj
~~~

Choose the OpenTVStudio scheme and an available iPhone simulator, then Run in Xcode. For a physical iPhone, configure your development team, bundle identifier and signing for the app target. The source is intentionally configured for unsigned CI; do not put signing credentials in GitHub or project archives.

To run tests, replace the destination with an available simulator shown by Xcode or xcrun simctl list devices available:

~~~bash
xcodebuild test \
  -scheme OpenTVStudio \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' \
  CODE_SIGNING_ALLOWED=NO
~~~

## In-app setup and user guide

This guide follows the visible controls in **OpenTV Studio Mobile 0.1.3**. The app does not require an account to create local projects or render existing media. It supports three optional, independent ways to connect AI: a compatible direct API provider, your own OpenTV engine, and your own ComfyUI/MCP service. Start with local editing to verify the app before connecting paid services.

### 1. First launch and choose your setup

On first launch, the **Studio** home page contains New project, an import button, Your projects, Workflows → Browse all, OpenDesign account & billing, and the gear icon for Settings.

| Use case | What you need to configure |
| --- | --- |
| Local storyboard, file import, 3D stills and MP4 export | Nothing. Leave network settings blank. |
| AI text, image generation, speech or masked image editing | Your compatible direct AI API base, model identifiers and API key. |
| Remote video generation, templates, Remake, interactive stories, agents | Your authenticated OpenTV engine with relevant models installed/configured. |
| Run a ComfyUI image or video workflow | An authenticated remote ComfyUI server and valid API-format workflow. |
| OpenDesign account balance and membership information | A paired engine exposing the supported official account connector. |

- Open Settings using the gear icon at the top-right of Studio, or **project ⋯ → Settings & engine**, or the gear icon in Director.
- Configure only the services you intend to use. Choose **Save credentials** after entering secret values; the status should read **Saved in Keychain**. Choose **Done** to return.
- API addresses and model IDs are configuration values, not interchangeable credentials. The provider API key, OpenTV token, gateway token and MCP token are different fields; use the values specified by your server administrator. Do not copy a bearer token or account password into a prompt.
- To disconnect a service, return to its settings, clear the applicable URL/token, and save credentials. Clearing a local token does not revoke it on the provider; revoke it at the issuing service if necessary.

### 2. Start with a local project (no API key)

1. Tap **New project**, enter a name, choose the aspect ratio (9:16 for Shorts/Reels/TikTok, 16:9 for landscape, 1:1 square or 4:3), then tap **Create**. Alternatively, tap one of the bundled workflows under Workflows to create an editable project from a template.
2. The project workspace has five tabs: **Canvas**, **Storyboard**, **Assets**, **Timeline** and **Director**. Tap the back arrow to return to Your projects. Long-press a project card to rename or delete it; deletion removes its local files, so export important projects first.
3. For a first successful test, open **Assets**, tap **+**, and choose two photographs or short videos already on your own device through Files. No network is required. Wait until thumbnails appear.
4. Tap each asset and choose **Add to timeline**, or add media directly using the plus button on the Timeline's Video track.
5. Tap each clip in **Timeline** to edit its duration. For two photos, set each duration to 3 seconds, then tap **Save** on each. Tap **Reflow video** to make the clips contiguous from time zero.
6. Open **Export settings** using the sliders icon, choose 9:16, 720p, 24 fps for an initial test, then **Done**. Tap **Render MP4 locally**, wait for progress to finish, and check that **MP4 ready** appears. Preview the output and tap **Share** → save to Files. The rendered master is also stored in the project's Assets.
7. If the test succeeds, increase resolution to 1080p and start using multiple clips, transitions, audio and subtitles. Do not start with a large high-resolution project on an untested device.

| Example local-render checklist | Test value |
| --- | --- |
| Project | My First Film |
| Input files | Two personal photographs |
| Visual duration | 3 s + 3 s, contiguous |
| Output | 9:16, 720p, 24 fps MP4 |
| Credentials | None |
| Expected result | A playable local master with two still images, around 6 seconds without an overlap transition |

### 3. Canvas: create and connect nodes

1. In **Canvas**, tap the green **+** to add a node: Text, Script, Image, Video, Director, Editor, Audio or 3D Stage.
2. Tap a node to open its inspector. Set a descriptive name, Prompt, generation mode, model, aspect ratio and duration where applicable. Optional provider/model values depend on the configured engine. Choose **Save** to persist changes.
3. Drag node cards to organize the workflow. Pinch-free zoom controls are available at the bottom: use minus/plus magnifier or reset zoom. Undo/Redo revert graph changes. The canvas name menu lets you create, duplicate or rename canvases.
4. Long-press a source node → **Connect to node** → tap the target. If multiple compatible input ports are available, select the intended one (for example First frame or Last frame). An incompatible or occupied port is rejected; do not force a link. The graph must remain acyclic.
5. Long-press a node to duplicate, edit, remove an outgoing connection or delete it. Use the Connections icon to inspect the graph and remove individual links.
6. Select generated takes from a node's take history. Choose **Compare A/B** when multiple locally available takes exist, compare the results and select the preferred take. Node creation and connections describe a workflow; they do not automatically run AI requests or guarantee rendered media.

Example graph:

~~~text
Script ── Prompt ──► Image (keyframe) ── First frame ──► Video (motion)
   │                                                       │
   └── Dialogue ──► Audio (voice) ──────────────────► Editor timeline ◄──┘
~~~

### 4. Storyboard and World Bible

1. Open **Storyboard**, tap +, and enter Shot title, Scene / location and Duration. Add Visual prompt, Motion / camera, Camera, Lighting and Dialogue; then tap **Save**. Repeat for each shot. Long-press a shot to move earlier/later or delete it.
2. Tap the character/people icon at the top of Storyboard to open **World bible**. Tap **Add entity**, select Character, Location or Prop, and enter the name, Description and Visual DNA. Add distinct details for recurring characters and locations.
3. Fill **Style bible** with your visual style, for example color palette, lighting and camera language. Enable **Lock cast and style** when you want to preserve this planning context across shots. This records consistency instructions; it is not an identity-lock guarantee from an AI model.
4. Tap **Build shot workflow**, review the confirmation, and choose **Create workflow**. The app creates connected image, motion, audio (where dialogue is present), and editor nodes for shots that do not already have a workflow.
5. Return to **Canvas** to inspect the generated graph, edit prompts or choose reference assets. Use direct generation for supported nodes or upload a copy to the remote engine for full video workflows. The Storyboard stores planning metadata; media must be generated, imported or attached separately.

### 5. Assets, masking and editing images

- In Assets, tap + to import images, movies, audio or plain text from Files. Use **Search assets** to locate items. Tap an asset to preview or share it. Long-press an image/video to add to Video, or audio to Voice/Music/SFX.
- Select an image → **Mask & edit**. Use Paint to mark the area to replace, Erase to restore part of the original mask, or Rectangle for a bounded selection. Adjust brush size and overlay opacity; Undo/Redo or Clear correct mistakes.
- Tap **Save mask to assets** to save the transparent PNG mask locally. To use inpainting, enter a description and tap **Generate masked edit** only when a compatible HTTPS image-edit provider and image model are configured. Review the disclosure confirming that the image, mask and prompt will be uploaded. The returned image is saved as a new asset; the original remains available.

### 6. Timeline, color, audio, subtitles and final export

1. Open **Timeline**. Use the plus next to Video, Voice, Music or SFX to select a compatible asset. A clip's track decides the type of content it can accept.
2. Tap a clip to open **Clip inspector** and set Name, Start, Duration, Trim start (video/audio), Speed for video (0.5–2×), and Sound volume or Muted. Tap Save. Set voice or music start times to align with the scene and keep all audio within the visual duration.
3. For a video/still clip, expand **Local transitions & color grading**. Choose a Filter, Transition type and duration, and adjust Brightness, Contrast and Saturation. A transition applies at the beginning of the selected clip and overlaps the preceding clip. The first clip has no preceding transition, and overlap may shorten the final output.
4. Use **Reflow video** before export: visual clips must be contiguous and non-overlapping in their authored timeline positions. The renderer applies the selected supported transitions during export. Tap **Reset effects for local render** if an imported effect is unsupported.
5. Under **Subtitles**, tap **Add**, enter Caption, Start and End, then Add. Start/End are seconds, and must fall inside the visual duration. In Export settings, enable Burn subtitles when you want text embedded in the video; disable Keep original clip sound when using a replacement audio track.
6. Choose Export settings: 720p or 1080p, 24/25/30/60 fps, appropriate ratio. Tap **Render MP4 locally**; use **Cancel render** to stop. When complete, play the result and use Share to save the MP4. Export does not require an OpenTV engine. For larger or unsupported advanced effects use a compatible remote engine instead.

### 7. 3D Stage and visual references

1. Create a **3D Stage** node from the Canvas + menu. Open its inspector → **Open native 3D stage**.
2. Add one or more primitive objects, select them to adjust position, rotation, scale and material, and use the preview Orbit switch to inspect the scene.
3. To use a model, select **Import static GLB** from Files, or the existing model asset chooser. Only supported, embedded, untextured static triangle meshes are accepted; do not import animated or compressed models expecting them to render.
4. Configure the shot camera, projection, frame ratio, distance/height, camera angle and lighting. Choose the desired camera reference output. Render PNG stills from one or multiple angles, then **Save** to update the stage and attach the resulting references to its canvas outputs. Use the output as a reference for compatible image/video nodes; it is not a local AI video generation engine.

## Connect an OpenTV engine

An engine is optional for the local steps above. To use video generation, Remake, Interactive Story generation, remote agents or the complete live catalog, you need a running trusted OpenTV engine.

### 8. Prepare and pair the engine

1. On a trusted computer or server, install and run the [upstream OpenTV repository](https://github.com/nexu-io/opentv) at the revision pinned in [UPSTREAM.txt](UPSTREAM.txt), following its instructions for Node.js, FFmpeg/FFprobe, build and startup.
2. Configure relevant AI providers and models there. Do not expose its unauthenticated loopback HTTP listener directly to the internet. Use a private VPN or authenticated HTTPS reverse proxy enforcing access controls on all API and MCP routes. Verify server accessibility from your iPhone over the intended network.
3. On iPhone, open **Settings → OpenTV engine · HTTPS** and fill only the required fields:

| In-app field | What to enter |
| --- | --- |
| Engine base URL | https://your-opentv.example (replace with your own HTTPS gateway; do not include /api or /mcp) |
| OpenTV API token (X-OpenTV-Token) | Token from your running engine, not your AI-provider password |
| Gateway bearer token | Bearer token issued by your private authenticated gateway, if required |
| MCP bearer token (if required) | Separate MCP credential for the linked workbench; leave blank when no separate credential is required |

4. Tap **Save credentials** and confirm **Saved in Keychain**. Tap Done.
5. Open/create a project, go to **Director → Engine**. Tap **Refresh projects**. A successful response shows **Connected · N projects**. Zero projects can still mean the engine connection works; use **Upload a copy of current project** if you want to create a remote copy, and confirm the project/media upload.
6. Wait for the import job to complete, refresh projects, select the correct project and its active canvas. Choose **Run** on one node, **Run entire workflow** for all executable nodes, or **Stitch** on a remote Editor timeline. Review the confirmation and possible provider charges before submitting.
7. Under Job, watch progress and status, review reported cost if provided, and tap **Refresh job** if necessary. **Cancel remote job** requests cancellation of active jobs. After a successful job, choose **Download project and outputs**, wait for import and check Your projects and Assets. Do not resubmit paid work merely because a network request timed out; check the engine job first.

Downloading remote projects/outputs makes a separate local copy. This version has no automatic bidirectional sync or conflict merging. The mobile port does not include a hosted engine or model subscription, and live server integration has not been validated end to end in the 0.1.3 release.

### 9. Direct AI provider and Director (optional)

If you only need supported text, still-image or speech generation from a compatible provider, you may use a direct API without configuring the full engine.

Open **Settings → Text AI · OpenAI-compatible**:

| In-app field | Example / instructions |
| --- | --- |
| API base | https://provider.example/v1 — replace with your actual provider's compatible base URL; do not append /chat/completions or /images/generations |
| Model | Your provider's exact text/chat model ID |
| API key | Your own provider key; never paste it into a prompt, issue, or shared project |
| Image model (images/generations) | Image model ID supported by that same API; leave blank if unused |
| Speech model (audio/speech) | Speech model ID; leave blank if unused |
| Default speech voice | A voice supported by that model (default alloy where supported) |

Tap Save credentials → Done. Open a local project → **Director**, enter a concise Production brief, tap **Select production skill** to choose a bundled skill, and review its text using **Review skill instructions**. Tap **Send to AI** and approve the request. A successful text response appears in **Director response**. Tap **Save as text node** to use it in Canvas. The selected brief, project context and skill text are sent to your chosen provider only after confirmation. Skills are advisory instructions, not executable downloads or automatically authorized tools.

For supported Text/Image/Audio nodes, open a node's inspector, specify the appropriate model/prompt and tap **Run node with configured API**. Check the returned output in node take history and Assets. Video and advanced reference workflows use the configured upstream engine or ComfyUI; direct endpoint compatibility and charges vary by provider.

### 10. Remote workflow catalog, agents and OpenDesign account

- **Templates:** From Studio, open Workflows → **Browse all**, or **Director → Engine → Providers, models & skills → Workflow gallery**. Browse/filter the engine catalog, inspect the available metadata or previews, and confirm project creation. Wait for the job and download/import the created project. Bundled templates remain usable offline.
- **Provider and model settings:** Open **Director → Engine → Providers, models & skills** and choose **Load providers, models and skills**. Add/edit providers on the linked engine only as required; confirm credential/configuration changes. Filter models by modality, provider and availability, and open Model details to inspect supported parameter specifications. Model power and costs depend on the real provider; reading a catalog does not run a paid model.
- **Remote agent:** In Engine, refresh projects and select a remote project and canvas → **Remote agent session**. Use **New session** or Load sessions / Conversation history. Choose an installed agent, supported model and reasoning level where available. Start in Plan mode, write a task, and confirm submission. Live messages, plans and tool progress use SSE with polling fallback. Review approval/choice requests individually and approve once or reject. Queued messages can be edited, removed or sent now within supported permissions. Stop agent requests cancellation; inspect the engine if connection status changes.
- **OpenDesign account:** Studio → **OpenDesign account & billing**. Tap **Refresh account and balance**. If an official engine connector is available, select **Start official authorization**, confirm, use **Open official sign-in page**, finish the official browser flow, return and tap **Check authorization status**. Choose the correct engine workspace, refresh balance, and optionally load read-only membership offers. Do not enter an OpenDesign password into the mobile app's API key fields. This client cannot generate proprietary credentials or purchase memberships itself; if the engine does not expose the official connector, use your BYOK provider instead.

### 11. Remake Studio and interactive films (engine required)

**Remake:** Open **Director → Engine → Remake studio**. Under Source choose Story text, Authorized video URL, Video file or Engine sample; select only authorized media. Set the title/ratio and applicable trim options, tap **Analyze reference**, and confirm. Inspect the returned analysis and beats. Choose a direction/style, ratio and model settings, then **Generate draft**. Edit cast, locations, prompts, timing, dialogue and individual shots. Save changes and address blocking structural QC findings. Use Duplicate this version before experimenting. Choose **Build workflow** after the draft is clean; this creates a remote project workflow rather than a finished rendered film. In Engine, execute the generated workflow, download results, then use **Refresh engine review** and Propose shot revision when available. Missing engine QC findings are not evidence of a pass.

**Interactive film:** Open **Director → Engine → Interactive film studio**. Choose a remote project and **Refresh stories and templates**. Set a title, mode (Blank canvas, From script or Template) and ratio, then **Create story** and approve. Open your story, add/edit scenes, choose the entry scene, next scene, branches and ending roles. Use Variables for state, Add choice for routes, Decision timing for choice/timeout, and **Add hotspot / QTE** for timed interactions. Save the story, run **Validate** and **Simulate**, fix errors and missing targets, and use **Preview native player**. For scenes requiring media, save edits first, request generation from the scene editor and confirm the provider request. Once saved and validated, choose **Export playable ZIP**. Exports use the engine's supported format; native preview is a subset of its full desktop behavior.

### 12. ComfyUI setup and running a workflow (optional)

1. Prepare a trusted ComfyUI server with the models and compute needed for your workflow. Read the [ComfyUI server API documentation](https://docs.comfy.org/development/comfyui-server/comms_routes). Secure it behind private HTTPS; do not publicly expose an unauthenticated ComfyUI endpoint.
2. Open/create a local project → **Director → ComfyUI**. Enter **Private HTTPS server URL**, fill Gateway bearer token if required, then tap **Save credential**. Tap **Test connection**; if successful, the response may list available devices or show Connected.
3. In ComfyUI, export the workflow in **API format** (a JSON object containing class_type and inputs). Do not use graphical editor save format. Send the JSON file to your iPhone's Files and tap **Import** in Workflow API JSON. Check for the **API workflow loaded** message. Limit is 1.5 MB; all required custom nodes and models must already exist on your server.
4. Tap **Queue workflow**, review the permission/cost warning and confirm Queue. Copy the displayed Job ID for troubleshooting. Wait for job history, or tap **Refresh job**. Remove queued job only removes the submitted job if still queued; it does not interrupt jobs already running.
5. Under Outputs, tap Download, preview the media and tap **Add to project** to save the result into Assets. Or tap Share to save a copy outside the app. Add the imported clip/image to Timeline for local finishing.

### 13. MCP Workbench configuration

Open **Director → Engine → MCP Workbench** for the OpenTV engine, or **Director → ComfyUI → Optional Comfy MCP** for a separately hosted Comfy connector. For the latter, fill **HTTPS MCP base (without /mcp)** and a separate MCP bearer token if required, then **Save MCP credential → Open workbench**. Connect/list available tools or resources, inspect a tool's schema and arguments, and execute only the operation you actually want. Every tool action is subject to the app's confirmation flow; discovered instructions are not automatically trusted.

MCP is a tool/communication protocol. It does not install model weights on your iPhone, turn a CPU server into a GPU server, or give unrestricted permissions to the connected AI. Review tools and externally hosted resources before providing private content. A documentation-only MCP does not provide GPU generation.

### 14. Save, share and restore projects

- In the project header, tap ⋯ → **Export project**, wait for the archive, and Save to Files through the iOS share sheet. The project ZIP is distinct from your final MP4.
- On Studio home, tap the import (square-and-arrow-down) button and select a compatible project ZIP. The application imports it as a separate local project, avoiding accidental overwrite. Confirm expected canvas, assets and timeline after import.
- Keep periodic backups of your own projects, especially before app reinstallation, remote synchronization or large asset changes. Do not publish a ZIP containing private references or user data.

## Architecture

~~~text
                        OpenTV Studio Mobile
                    (Native SwiftUI iOS client)
           ┌─────────────────────┴─────────────────────┐
           │                                           │
       Local workspace                            Remote connectors
  projects / canvas / assets                    HTTPS / authenticated
  timeline / 3D / mask / player                         │
           │                                  ┌────────┼────────┐
  AVFoundation / Core Image /                 │        │        │
        SceneKit / Files                  OpenTV    ComfyUI  Direct AI
           │                              Engine     / MCP    provider
       MP4 / PNG / ZIP                        └────────┴────────┘
                                                     ↓
                                           External model compute
~~~

### Repository layout

The repository root now contains the native source, tests, workflows and documentation. No manual archive extraction is required:

~~~text
OpenTVStudio-Mobile/
├── App/
│   ├── Core/           # Project model, graph and story runtime
│   ├── Media/          # Local renderer, timeline FX, GLB and SceneKit
│   ├── Networking/     # OpenTV engine, direct AI, ComfyUI and MCP
│   ├── UI/             # Native SwiftUI workspaces and editors
│   ├── Assets.xcassets/
│   └── Resources/      # Bundled templates and skill documents
├── Tests/              # XCTest coverage, incl. synthetic rendering
├── scripts/            # Source structure and fixture checks
├── project.yml         # XcodeGen specification
├── README.md
├── LICENSE
└── NOTICE
~~~

## Known limitations and compatibility

- iOS 17.0 is the declared minimum, not a guarantee of equal performance across all devices. The CI simulator used iOS 26.4.1; a physical-device test remains necessary, particularly on older devices.
- Local render currently supports bounded projects (up to 10 minutes and 100 clips), 720p/1080p, 24/25/30/60 fps, and contiguous visual tracks. Audio and subtitles must fit within the visual timeline. Some effects, model-specific settings and advanced rendering remain engine-dependent.
- Static GLB support is deliberately bounded: up to 48 MB per imported binary and eight models in a stage. Textured, animated, skinned and compressed GLBs, GLB export and full Sculta CAD/boolean features are not implemented locally.
- Interactive playback covers core branching, hotspot, QTE and simplified touch modes. It is not feature-identical to the desktop player.
- Four original templates and nineteen production skill documents are bundled; the complete currently available catalog is loaded from the linked engine. Some skill instructions require upstream tools and are not automatically executed.
- Import/export supports a subset of the OpenTV project schema. Complex desktop projects may not round-trip losslessly. Keep backups of original projects.
- Live account authentication, remote generation, production QC and ComfyUI GPU jobs require a properly configured server and have not been validated end-to-end against a real account in this release.
- No local CUDA/Python generative model engine, bundled API keys, free AI quota, offline video generation model or official App Store release is included.

## Privacy and security

Project data lives in the application's sandbox. User-entered provider/gateway credentials are stored in iOS Keychain rather than project files. Network operations must target your configured HTTPS services. Remote generation and uploads transmit only the content requested for those actions, including prompts or selected assets; connected providers have their own data-handling terms. Do not submit credentials, private projects, third-party media without authorization, or proprietary data to an untrusted endpoint.

Keep token scopes minimal and keep server API routes authenticated. Never commit API keys, signed IPA provisioning assets, SSH keys, .env files, or personal project archives to this repository. The project archive importer applies path and size validation (512 MB compressed and 1 GB extracted limits). Security is a continuing effort, not an assurance of production-grade certification.

## Testing and verification

| Check | Status |
| --- | --- |
| 0.1.3 Swift syntax and project fixture checks | Passed |
| Xcode simulator XCTest and ARM64 unsigned build | Passed on the 0.1.3 baseline; rerun in this repository |
| Installed debug app screenshot capture | Passed on the 0.1.3 baseline; regenerate from Actions |
| Physical iPhone/iPad, real AI provider, authenticated OpenTV and ComfyUI | Not yet verified end to end |

The test suite includes graph and path validation, ZIP round trips, synthetic video render and transition checks, mask transparency, QTE branching, static mesh validation, SSE parsing, multipart upload and catalog decoding fixtures. Tests do not imply that all real generation models or every feature are supported.

## Troubleshooting

| Problem | What to check |
| --- | --- |
| Unable to install IPA | The package is unsigned. Confirm your legitimate signing/provisioning setup. |
| Build artifact missing | Check workflow status, correct branch and artifact retention. Rebuild with Actions. |
| Canvas cannot connect nodes | Check compatible media port, occupied single-input slot and graph cycles. |
| Local render rejected | Reflow the visual track, verify supported formats and durations, then try a shorter project. |
| Engine connection fails | Verify HTTPS/TLS, gateway authentication/headers, correct upstream revision and server availability. |
| AI or ComfyUI job fails | Verify provider model, required hardware, API credentials, input type and server logs. Check job history before resubmitting to avoid duplicate execution. |
| Account authorization unavailable | Verify the configured engine supports that upstream account capability; this client cannot supply proprietary authentication itself. |

## Contributing

**Everyone is welcome:** Swift developers, UI/UX designers, filmmakers, testers, translators and documentation contributors. Read [CONTRIBUTING.md](CONTRIBUTING.md) for the development workflow and testing instructions, [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md) for community expectations, and [SECURITY.md](SECURITY.md) for private vulnerability reporting. Browse the repository’s Issues tab or open a new issue. Fork the repository, create your own branch and open a focused pull request. CI runs simulator tests and an unsigned build on pull requests; maintainers review and merge changes. No direct write access to main is needed.

Bug reports and focused pull requests are welcome. Include the iOS version, device or simulator, app version/commit, minimal steps to reproduce, expected vs actual behavior, and relevant redacted logs or screenshots. For remote-engine issues, include the engine revision and endpoint type **without secrets**. For code changes, include relevant XCTest coverage, a reproducible source update and a passing build. Do not publish user assets or private credentials in an issue.

## Documentation

- [CHANGELOG_0.1.3.md](CHANGELOG_0.1.3.md) — latest feature changes and limits.
- [FEATURE_PARITY.md](FEATURE_PARITY.md) — original subsystem coverage and baseline audit.
- [PORTING.md](PORTING.md) — architecture and migration notes.
- [UPSTREAM.txt](UPSTREAM.txt) — pinned upstream source revision.
- [Upstream OpenTV](https://github.com/nexu-io/opentv) — original project and engine instructions.

## License and attribution

OpenTV Studio Mobile is an unofficial independent iOS port based on the Apache-2.0 licensed [nexu-io/opentv](https://github.com/nexu-io/opentv) source. The upstream revision is recorded in UPSTREAM.txt. The [LICENSE](LICENSE) and [NOTICE](NOTICE) files preserve applicable Apache-2.0 notices and original contributor attribution. ZIPFoundation is distributed under its own [MIT license](https://github.com/weichsel/ZIPFoundation). Other third-party services, models and brands retain their respective terms.

OpenTV and OpenDesign names are used for attribution and interoperability, not to imply endorsement or affiliation. Proprietary desktop binaries and account authentication implementations are not bundled in this port.

---

**Ringkasan Bahasa Indonesia:** OpenTV Studio Mobile adalah port native iPhone/iPad tidak resmi yang dapat mengedit proyek, storyboard, aset, timeline, dan merender MP4 secara lokal. Generasi AI video/gambar, remote agent, ComfyUI, serta fitur engine lanjutan memerlukan server/API sendiri. Aplikasi dalam tahap alpha; IPA unsigned versi 0.1.3 sudah lulus build CI tetapi tetap perlu signing dan pengujian perangkat fisik. Buka tab **Actions** pada repositori ini untuk hasil build terbaru.
