# NN Mod Loader

## 2.0

- Keep UE4SS 4.0.0 and the verified viewport UMG integration. Add persistent menu controls and Lua callback gating for opted-in packages, with restart pending for older packages. Include Stive as a standalone-only package.
- Snapshots under %USERPROFILE%\.universal-modder\backups: nn-2-saves/20261128-200020.zip, nn-2-config/20261128-200020.zip, nn-2-engine-mods/20261128-200021.zip and nn-2-root-mods/20261128-200021.zip.
- Release source is the GitHub repository respekt8182-hash/nn-mod-loader. The updater checks its public release manifest in a separate PowerShell process and applies a verified release only after player consent and a closed game.
- The game uses the stock UMG font, which lacks the gear glyph. The panel ships an original raster gear for the details button and imports cover textures with KismetRenderingLibrary.ImportFileAsTexture2D. Mouse input uses hovered UMG buttons and UE4SS's left mouse key binding.
- Stive cover: `package/NNLoaderFiles/BundledMods/stive/icon.png`. The built-in OpenAI ImageGen prompt requested an original square survival-horror thumbnail of a slightly open corrugated steel Antarctic shelter door, amber light on a frost-covered threshold, windblown snow, dark teal and charcoal shadows, a strong silhouette, and no text or game assets.
- The local archive of the earlier example and Mod Bench is `ue4ss/NNModLoader-backups/curated-2.0.0`. The installer moved the earlier Door Draft to its own backup directory after carrying over its settings.
- Steam build 26967657 opened the new panel and loaded the actual cover. Left-click details and disable worked. A restart preserved the disabled marker. The game saw `2.0.0 current -` from the public GitHub manifest after release publication.
- A separate clean Windows directory installed the release ZIP. Supplying an older version to the updater returned `1.9.9 available 2.0.0`, verified the hosted ZIP, installed 2.0.0 and preserved Stive's config and disabled marker.
- Original saves and settings matched their pre-test snapshots. Local publish lint passed for all 24 package files. No gameplay video was made for 2.0.

- Nuclear Nightmare for Steam, app 2909110, build 26967657, Unreal Engine 5.6.1, Windows x64. Universal Modder detected UE4SS and found no local anti-cheat indicators.
- Reuse the installed RE-UE4SS 4.0.0 (30afe5ff) and its documented Lua API. One independently installed UE4SS bridge scans the root Mods directory. The UI uses the in-game UMG viewport and co-op verification uses a session file compared locally.
- The official UE4SS ZIP for clean installations has SHA-256 251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45.
- Backups are under %USERPROFILE%\.universal-modder\backups. SaveGames is nn-mod-loader-saves/20261128-194121.zip. Config is nn-mod-loader-config/20261128-194122.zip. UE4SS Mods is nn-mod-loader-ue4ss-mods/20261128-194122.zip.
- Used an isolated Unreal -UserDir at 1280 × 720. Original saves and config matched their snapshots after testing.
- The installed F9 binding launches Low Island through Door Draft. NN Mod Loader uses F6. The F7 example loaded its bundled Data/message.txt and logged the message from both the primary menu and Low Island.
- Verified the SHA-256 values using Python hashlib. A copy of the host manifest returned match and a different digest returned mismatch in the live panel. No second player joined the test.
- Verified the final distribution by comparing all ZIP entries with source and installing it into a clean fixture whose path contains spaces. The installer also ran over the existing official UE4SS installation without replacing its binaries or configuration.
- The upload lint against the modded game folder flagged the live copies of our own code. The same lint passed against the stock content and engine paths. No game data is distributed.
