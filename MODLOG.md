# NN Mod Loader

- Nuclear Nightmare for Steam, app 2909110, build 26967657, Unreal Engine 5.6.1, Windows x64. Universal Modder detected UE4SS and found no local anti-cheat indicators.
- Reuse the installed RE-UE4SS 4.0.0 (30afe5ff) and its documented Lua API. One independently installed UE4SS bridge scans the root Mods directory. The UI uses the in-game UMG viewport and co-op verification uses a session file compared locally.
- The official UE4SS ZIP for clean installations has SHA-256 251ad0d1381a241750e036f5918cbf2b5d7ec58ebc608cb2dd09d459d0c81e45.
- Backups are under %USERPROFILE%\.universal-modder\backups. SaveGames is nn-mod-loader-saves/20261128-194121.zip. Config is nn-mod-loader-config/20261128-194122.zip. UE4SS Mods is nn-mod-loader-ue4ss-mods/20261128-194122.zip.
- Used an isolated Unreal -UserDir at 1280 × 720. Original saves and config matched their snapshots after testing.
- The installed F9 binding launches Low Island through Door Draft. NN Mod Loader uses F6. The F7 example loaded its bundled Data/message.txt and logged the message from both the primary menu and Low Island.
- Verified the SHA-256 values using Python hashlib. A copy of the host manifest returned match and a different digest returned mismatch in the live panel. No second player joined the test.
- Verified the final distribution by comparing all ZIP entries with source and installing it into a clean fixture whose path contains spaces. The installer also ran over the existing official UE4SS installation without replacing its binaries or configuration.
- The upload lint against the modded game folder flagged the live copies of our own code. The same lint passed against the stock content and engine paths. No game data is distributed.
