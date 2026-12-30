#!/usr/bin/env bash
set -e
git pull --rebase
mkdir -p cpp src/main/java/app/qemulator
cat > cpp/CMakeLists.txt <<'E'
cmake_minimum_required(VERSION 3.22.1)
project(qemulator C)
set(SDL_STATIC OFF CACHE BOOL "" FORCE)
set(SDL_TEST OFF CACHE BOOL "" FORCE)
add_subdirectory(SDL2 sdl)
add_library(main SHARED main.c)
target_link_libraries(main SDL2)
E
cat > cpp/main.c <<'E'
#include "SDL.h"
int main(int argc, char *argv[]) {
    SDL_Init(SDL_INIT_VIDEO);
    SDL_Window *w = SDL_CreateWindow("tes", 0, 0, 640, 480, SDL_WINDOW_FULLSCREEN);
    SDL_Renderer *r = SDL_CreateRenderer(w, -1, 0);
    SDL_Rect box = {100, 100, 200, 200};
    int running = 1;
    while (running) {
        SDL_Event e;
        int width, height;
        SDL_GetRendererOutputSize(r, &width, &height);
        while (SDL_PollEvent(&e)) {
            if (e.type == SDL_QUIT) running = 0;
            if (e.type == SDL_FINGERDOWN || e.type == SDL_FINGERMOTION) {
                box.x = (int)(e.tfinger.x * width) - 100;
                box.y = (int)(e.tfinger.y * height) - 100;
            }
        }
        SDL_SetRenderDrawColor(r, 20, 20, 30, 255);
        SDL_RenderClear(r);
        SDL_SetRenderDrawColor(r, 120, 160, 255, 255);
        SDL_RenderFillRect(r, &box);
        SDL_RenderPresent(r);
        SDL_Delay(16);
    }
    SDL_Quit();
    return 0;
}
E
cat > src/main/java/app/qemulator/SdlTestActivity.java <<'E'
package app.qemulator;

public class SdlTestActivity extends org.libsdl.app.SDLActivity {
}
E
python3 - <<'PY'
def patch(path, old, new):
    s = open(path).read()
    if new in s: return
    assert old in s, f"gagal patch {path}: {old}"
    open(path, "w").write(s.replace(old, new, 1))
patch("build.gradle.kts", "    buildFeatures { compose = true }", """    defaultConfig { ndk { abiFilters += "arm64-v8a" } }
    externalNativeBuild { cmake { path = file("cpp/CMakeLists.txt") } }
    buildFeatures { compose = true }""")
patch("src/main/AndroidManifest.xml", "    </application>", """        <activity android:name=".SdlTestActivity" android:process=":sdl"
            android:configChanges="orientation|screenSize|screenLayout|keyboardHidden|keyboard|uiMode" />
    </application>""")
patch(".github/workflows/build.yml", "      - run: gradle assembleDebug", """      - name: Ambil SDL2
        run: |
          curl -fsSL https://github.com/libsdl-org/SDL/releases/download/release-2.30.11/SDL2-2.30.11.tar.gz | tar xz
          mv SDL2-2.30.11 cpp/SDL2
          cp -r cpp/SDL2/android-project/app/src/main/java/org src/main/java/
      - run: gradle assembleDebug""")
patch("src/main/java/MainActivity.kt", "status = ctx.getString(R.string.no_sdl); return", "ctx.startActivity(Intent(ctx, SdlTestActivity::class.java)); return")
PY
git add cpp src build.gradle.kts .github/workflows/build.yml
git commit -m "tes SDL2"
git push
