Act as an expert iOS developer specializing in SwiftUI, AVFoundation, media processing, and strict Apple Human Interface Guidelines (HIG). 

I am building a free (as in price), ad-free, **proprietary** iOS app named "Minamise". The app minimizes the file size of video, audio, and images. App source is closed; bundled FFmpegKit remains LGPL and must keep a minimal third-party notice + library source link. 

**Living project status (read first):** `STATUS.md` — releases, TestFlight, App Review, and roadmap (1.1 Library Cleaner).  
**Engineering snapshot:** `PROGRESS.md`. **1.1 spec:** `docs/SPEC_1.1_LIBRARY_CLEANER.md`.

Because the original `ffmpeg-kit` is discontinued, and because software-encoding H.265 via FFmpeg melts iPhones, we are using a HYBRID ARCHITECTURE. 

Please generate the foundational architecture, core logic, and initial UI based on the following strict requirements:

### 1. STRICT UI/UX & DESIGN SYSTEM (CRITICAL)
You must design the UI to look like a premium, native Apple utility app. 
- **NO "VIBECODED" AESTHETICS:** Absolutely NO neon colors, NO gradients, NO glassmorphism, NO glowing effects, NO custom cyberpunk themes, and NO excessive drop shadows. 
- **Native Components Only:** Use only standard SwiftUI components (`NavigationStack`, `Form`, `List`, standard `Button`s). Do not build custom buttons or custom tab bars.
- **System Colors:** Use semantic system colors exclusively (`.primary`, `.secondary`, `Color(.systemBackground)`, `Color(.systemGroupedBackground)`). The app must seamlessly and perfectly support both Light and Dark mode without any hardcoded hex colors.
- **Typography:** Use the default system font. No custom fonts.
- **Button Styles:** Use native button styles like `.buttonStyle(.borderedProminent)` for primary actions and `.buttonStyle(.bordered)` for secondary actions.

### 2. Project Context & Tech Stack
- **App Name:** Minamise
- **Language:** Swift 5.9+ / iOS 18+ target.
- **UI Framework:** SwiftUI.
- **Architecture:** MVVM. Strictly separate the encoding engines from the UI.
- **Dependencies:** 
  - Native `AVFoundation` / `VideoToolbox` for hardware encoding.
  - `maitrungduc1410/ffmpeg-kit` via CocoaPods. This is the actively maintained community fork. We will use the `full` (LGPL) package.

### 3. The Hybrid Encoding Engine (Core Logic)
Create a `MediaEncoderProtocol` that abstracts the encoding process using modern Swift concurrency (`async/await` and `AsyncStream` for progress). Implement two concrete engines:

1. **`HardwareEncoder` (For H.264 / H.265):**
   - Uses `AVAssetWriter` and `AVAssetReader`.
   - Configures `AVVideoCodecType.hevc` or `.h264`.
   - *Crucial:* Because the `ffmpeg-mobile` pod is LGPL and DOES NOT include x264/x265, and because hardware encoding is 100x faster, we MUST use Apple's VideoToolbox for these formats.

2. **`FFmpegEngine` (For AV1, Audio, Images):**
   - A Swift wrapper class that executes FFmpeg commands using the `maitrungduc1410/ffmpeg-kit` CocoaPod.
   - Must handle iOS security-scoped URLs correctly.
   - Must parse FFmpeg's stats output to provide real-time progress updates via an `AsyncStream`.
   - *Note:* Since this pod is LGPL, we can safely use `libaom-av1` or `libsvtav1` for AV1 encoding, as well as audio codecs like `aac` and `libmp3lame`.

3. **`EncodingProfile` Model:**
   - Define presets that route to the correct engine:
     - "High Efficiency" (H.265 -> HardwareEncoder)
     - "Max Compatibility" (H.264 -> HardwareEncoder)
     - "Next-Gen Web" (AV1 -> FFmpegEngine)
     - "Extract Audio" (AAC/MP3 -> FFmpegEngine)

### 4. UI Layout Requirements (SwiftUI)
- **Main View:** A clean, native, utilitarian interface using a `Form`.
  - Section 1: "Source Media" (Shows selected file name/size, button to pick via `.fileImporter`).
  - Section 2: "Minamise Profile" (A native `Picker` to select the preset).
  - Section 3: "Action" (A native `.borderedProminent` "Start Minamising" button, and a native `ProgressView` that updates in real-time).
- **Settings/About View:** A native `Form` with version, proprietary copyright, and a short third-party section for FFmpegKit (LGPL) with a link to that library’s source.

### 5. Deliverables for this Prompt
Please provide the following code files:
1. `MediaEncoderProtocol.swift`: The abstraction layer.
2. `HardwareEncoder.swift`: The AVAssetWriter implementation for H.264/H.265.
3. `FFmpegEngine.swift`: The Swift wrapper for the FFmpeg CocoaPod (mock the C-API/CLI calls if necessary, but structure it correctly for async/await and progress tracking).
4. `MediaImporter.swift`: A safe wrapper for SwiftUI's file importer handling `startAccessingSecurityScopedResource()`.
5. `ContentView.swift`: The main SwiftUI view tying the UI, file picking, and the selected encoder together, strictly adhering to the native design system.
6. `Podfile` instructions: Brief instructions on how to add the specific LGPL package from `maitrungduc1410/ffmpeg-kit`.

Keep the code clean, well-commented, and strictly adhering to modern Swift concurrency and SwiftUI paradigms.