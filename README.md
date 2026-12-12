# Gorilla Tag (Godot) - VR build from your phone

IMPORTANT: building the APK in the phone Godot editor makes a FLAT 2D app on Quest
(controllers act like a mouse). A VR app needs the Godot OpenXR Vendors plugin + Gradle build.
The GitHub workflow in this project does that for you in the cloud. No PC needed.

## Do this on your phone (browser)
1. Make a free account at github.com, tap + > New repository, name it gorilla-tag, Public, Create.
2. Unzip this zip with your Files app.
3. In the repo tap "uploading an existing file" (or Add file > Upload files).
   Select these 4 files together: main.gd, main.tscn, project.godot, export_presets.cfg. Commit.
4. Add file > Create new file. Type this exact name (the slashes make folders):
   .github/workflows/build-quest.yml
   Paste the full contents of build-quest.yml. Commit.
5. Open the Actions tab. If it asks, tap "I understand my workflows, enable them".
   Pick "Build Quest APK" > Run workflow. Wait about 10 minutes.
6. Open the finished run (green check) > Artifacts > gorilla_tag_quest_apk. Download, unzip the zip, you get gorilla_tag.apk.
7. Send gorilla_tag.apk to your Quest (SideQuest app, or Quest Browser downloads, or USB), install it.
   It shows in Library > Unknown Sources and opens in full immersive VR.

If the run turns red, open it, tap the red step and send me the last ~30 lines of the log.

## Controls
Push hands against ground, trees, rocks, walls to move. Let go to launch.
Touch a monkey with a hand to tag when you are IT. Y or B = respawn.

If the screen says "VR DID NOT START" the APK was not built with VR support (use the GitHub build).
Optional: put monke.glb in the repo root and bots use it (MODEL_YAW/MODEL_SCALE in main.gd).
