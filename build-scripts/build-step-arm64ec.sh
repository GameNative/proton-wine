#!/bin/bash

export ARCH="aarch64"
export WIN_ARCH="arm64ec,aarch64,i386"
export OUTPUT_DIR="$HOME/compiled-files-aarch64"

export deps="$HOME/termuxfs/aarch64/data/data/com.termux/files/usr"
export RUNTIME_PATH="/data/data/com.termux/files/usr"
export install_dir=$deps/../opt/wine

#export TOOLCHAIN="$HOME/Android/android-ndk-r27d/toolchains/llvm/prebuilt/linux-x86_64/bin"
export TOOLCHAIN="$HOME/Android/Sdk/ndk/27.3.13750724/toolchains/llvm/prebuilt/linux-x86_64/bin"
export LLVM_MINGW_TOOLCHAIN="$HOME/toolchains/llvm-mingw-20250920-ucrt-ubuntu-22.04-x86_64/bin"
export TARGET=aarch64-linux-android28
export PATH=$LLVM_MINGW_TOOLCHAIN:$PATH

# ccache — wrap clang so both the host-side and cross compiler calls are cached.
# ccache symlinks are placed first on PATH, so Wine's cross-compiler calls go through ccache too.
if command -v ccache >/dev/null 2>&1; then
  export CCACHE_DIR="${CCACHE_DIR:-$HOME/.ccache}"
  ccache -M 3G >/dev/null 2>&1 || true
  mkdir -p "$HOME/ccache-bin"
  ln -sf "$(command -v ccache)" "$HOME/ccache-bin/clang"
  ln -sf "$(command -v ccache)" "$HOME/ccache-bin/clang++"
  export PATH="$HOME/ccache-bin:$PATH"
  export CC="ccache $TOOLCHAIN/$TARGET-clang"
  export CXX="ccache $TOOLCHAIN/$TARGET-clang++"
else
  export CC=$TOOLCHAIN/$TARGET-clang
  export CXX=$TOOLCHAIN/$TARGET-clang++
fi
export AS=$TOOLCHAIN/$TARGET-clang
export AR=$TOOLCHAIN/llvm-ar
export LD=$TOOLCHAIN/ld
export RANLIB=$TOOLCHAIN/llvm-ranlib
export STRIP=$TOOLCHAIN/llvm-strip
export DLLTOOL=$LLVM_MINGW_TOOLCHAIN/llvm-dlltool

# Cross-compiling: wine's WINE_CHECK_HOST_TOOL deliberately skips the non-prefixed
# pkg-config fallback, so point PKG_CONFIG at the host tool explicitly.
export PKG_CONFIG="${PKG_CONFIG:-$(command -v pkg-config)}"
export PKG_CONFIG_LIBDIR=$deps/lib/pkgconfig:$deps/share/pkgconfig
export ACLOCAL_PATH=$deps/lib/aclocal:$deps/share/aclocal
export CPPFLAGS="--sysroot=$TOOLCHAIN/../sysroot -idirafter $deps/include"

# -g0 + post-install llvm-strip keep the packaged tree small; ANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES
# + max-page-size=16384 give 16KB page support on a single SDK 28 target.
export C_OPTS="-g0 -O2 -DANDROID_SUPPORT_FLEXIBLE_PAGE_SIZES -Wno-declaration-after-statement -Wno-implicit-function-declaration -Wno-int-conversion"
export CFLAGS=$C_OPTS
export CXXFLAGS=$C_OPTS
export CROSSCFLAGS="-g0 -O2"
export LDFLAGS="-L$deps/lib -Wl,-rpath=$RUNTIME_PATH/lib -Wl,-z,max-page-size=16384"

export FREETYPE_CFLAGS="-I$deps/include/freetype2"
export PULSE_CFLAGS="-I$deps/include/pulse"
export PULSE_LIBS="-L$deps/lib/pulseaudio -lpulse"
export SDL2_CFLAGS="-I$deps/include/SDL2"
export SDL2_LIBS="-L$deps/lib -lSDL2"
export X_CFLAGS="-I$deps/include/X11"
export X_LIBS="-landroid-sysvshm"
export GSTREAMER_CFLAGS="-I$deps/include/gstreamer-1.0 -I$deps/include/glib-2.0 -I$deps/lib/glib-2.0/include -I$deps/glib-2.0/include -I$deps/lib/gstreamer-1.0/include"
export GSTREAMER_LIBS="-L$deps/lib -lgstgl-1.0 -lgstapp-1.0 -lgstvideo-1.0 -lgstaudio-1.0 -lglib-2.0 -lgobject-2.0 -lgio-2.0 -lgsttag-1.0 -lgstbase-1.0 -lgstreamer-1.0"
# winedmo links the FFmpeg 7.1 the app runtime ships (libavcodec.so.61); the build tree has FFmpeg 8.
# --build-ffmpeg builds 7.1 headers and libraries for linking only; nothing from it is packaged.
export FFMPEG_VERSION="7.1.1"
export FFMPEG_DIR="$HOME/ffmpeg-$FFMPEG_VERSION-$ARCH"
export FFMPEG_CFLAGS="-I$FFMPEG_DIR/include"
export FFMPEG_LIBS="-L$FFMPEG_DIR/lib -lavutil -lavcodec -lavformat"
export LDFLAGS="-L$FFMPEG_DIR/lib $LDFLAGS"

for arg in "$@"
do
  if [ "$arg" == "--build-ffmpeg" ]
  then
    if [ ! -f "$FFMPEG_DIR/lib/libavformat.so" ]; then
      src="$HOME/ffmpeg-$FFMPEG_VERSION"
      if [ ! -d "$src" ]; then
        wget -q -O "$src.tar.xz" "https://ffmpeg.org/releases/ffmpeg-$FFMPEG_VERSION.tar.xz" || exit 1
        tar -C "$HOME" -xf "$src.tar.xz" || exit 1
      fi
      (cd "$src" && ./configure --prefix="$FFMPEG_DIR" --enable-cross-compile --target-os=linux --arch=aarch64 --disable-symver \
          --cc="$TOOLCHAIN/$TARGET-clang" --cxx="$TOOLCHAIN/$TARGET-clang++" --ar="$AR" --ranlib="$RANLIB" \
          --nm="$TOOLCHAIN/llvm-nm" --strip="$STRIP" --sysroot="$TOOLCHAIN/../sysroot" \
          --enable-shared --disable-static --enable-pic --disable-everything --disable-autodetect \
          --disable-programs --disable-doc --disable-avdevice --disable-avfilter --disable-swscale \
          --disable-network --disable-asm \
        && make -j$(nproc) && make install) || exit 1
    fi
    ls -la "$FFMPEG_DIR/lib"
  fi

  if [ "$arg" == "--build-sysvshm" ];
  then
    # Build android_sysvshm library
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"

    if [ -d "$PROJECT_ROOT/android/android_sysvshm" ]; then
        echo "Building android_sysvshm library..."
        cd "$PROJECT_ROOT/android/android_sysvshm"
        ./build-aarch64.sh
        if [ $? -eq 0 ]; then
            echo "android_sysvshm built successfully"
            # Copy the library to deps/lib for linking
            mkdir -p "$deps/lib"
            cp build-aarch64/libandroid-sysvshm.so "$deps/lib/"
            echo "Copied libandroid-sysvshm.so to $deps/lib/"
        else
            echo "Warning: android_sysvshm build failed"
        fi
        cd "$PROJECT_ROOT"
    fi
  fi

  if [ "$arg" == "--build-ntsync-android" ];
  then
    # Build libntsync_android.a (userspace ntsync) from the sibling project
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
    NTSYNC_DIR="${NTSYNC_ANDROID_DIR:-$PROJECT_ROOT/../ntsync-android}"

    if [ -d "$NTSYNC_DIR" ]; then
        echo "Building ntsync-android library..."
        "$NTSYNC_DIR/build-scripts/build-android.sh" --build
        if [ $? -eq 0 ]; then
            echo "ntsync-android built successfully"
            mkdir -p "$deps/lib"
            # Static archive: ntdll/wineserver link it in, no runtime .so needed.
            cp "$NTSYNC_DIR/target/aarch64-linux-android/release/libntsync_android.a" "$deps/lib/"
            rm -f "$deps/lib/libntsync_android.so"
            echo "Copied libntsync_android.a (arm64-v8a) to $deps/lib/"
            # The archive is statically linked into ntdll/wineserver, but make
            # does not track it as a dependency; force a relink.
            rm -f "$PROJECT_ROOT/dlls/ntdll/ntdll.so" "$PROJECT_ROOT/server/wineserver" "$PROJECT_ROOT/server/wineserver64" 2>/dev/null
        else
            echo "Warning: ntsync-android build failed"
        fi
    else
        echo "Warning: ntsync-android project not found at $NTSYNC_DIR"
    fi
  fi

  if [ "$arg" == "--configure" ];
  then
    ./configure \
      --enable-archs=$WIN_ARCH \
      --host=$TARGET \
      --prefix $install_dir \
      --bindir $install_dir/bin \
      --libdir $install_dir/lib \
      --exec-prefix $install_dir \
      --with-mingw=clang \
      --with-wine-tools=./wine-tools \
      --enable-win64 \
      --disable-win16 \
      --enable-nls \
      --disable-amd_ags_x64 \
      --enable-wineandroid_drv=no \
      --disable-tests \
      --with-alsa \
      --without-capi \
      --without-coreaudio \
      --without-cups \
      --without-dbus \
      --with-ffmpeg \
      --with-fontconfig \
      --with-freetype \
      --without-gcrypt \
      --without-gettext \
      --with-gettextpo=no \
      --without-gphoto \
      --with-gnutls \
      --without-gssapi \
      --with-gstreamer \
      --without-inotify \
      --without-krb5 \
      --without-netapi \
      --without-opencl \
      --with-opengl \
      --without-oss \
      --without-pcap \
      --without-pcsclite \
      --without-piper \
      --with-pthread \
      --with-pulse \
      --without-sane \
      --with-sdl \
      --without-udev \
      --without-unwind \
      --without-usb \
      --without-v4l2 \
      --without-vosk \
      --with-vulkan \
      --without-wayland \
      --with-xcomposite \
      --with-xfixes \
      --without-xinerama \
      --with-xrandr \
      --with-xrender \
      --without-xshape \
      --with-xshm \
      --without-xxf86vm

    echo "Applying patches..."

    PATCHES=(
      # android network patch
      "common/dlls_dnsapi_libresolv_c.patch"
      "common/dlls_dnsapi_record_c.patch"
      "common/dlls_nsiproxy_sys_ip_c.patch"
      "common/dlls_nsiproxy_sys_ip_c_android_default_route.patch"
      "common/dlls_nsiproxy_sys_ndis_c.patch"
      "common/dlls_nsiproxy_sys_ndis_c_android_mac.patch"
      "common/dlls_nsiproxy_sys_nsi_common_h.patch"
      "common/dlls_user32_makefile_in.patch"
      "common/dlls_ws2_32_socket_c.patch"
      "common/dlls_crypt32_cert_c.patch"
      "common/dlls_win32u_sysparams_c.patch"

      # win32u: the virtual desktop monitor gets a generated EDID; without one UE 4.16 lists no monitors
      "common/dlls_win32u_sysparams_c_virtual_desktop_edid.patch"

      # win32u: skip the OpenGL GPU enumeration when EGL is off; it ran the GLX/zink init inside the
      # winex11 attach, which crashes on old Mali drivers and leaves every process without a display driver
      "common/dlls_win32u_opengl_c_gl_gpus_egl.patch"
      "common/server_token_c.patch"
      "common/server_unicode_c.patch"

      # midi support
      "common/midi_support.patch"

      # sdl patch
      "common/dlls_winebus_sys_bus_sdl_c.patch"

      # shm_utils
      "common/dlls_ntdll_unix_fsync_c.patch"
      "common/server_fsync_c.patch"

      # ntsync (userspace ntsync via libntsync_android)
      "common/dlls_ntdll_makefile_in.patch"
      "common/dlls_ntdll_unix_sync_c.patch"
      "common/dlls_ntdll_unix_thread_c_ntsync_alert.patch"
      "common/server_makefile_in.patch"
      "common/server_inproc_sync_c.patch"
      "common/server_thread_c.patch"
      "common/server_process_c.patch"

      # winex11
      "common/dlls_winex11_drv_bitblt_c.patch"
      "common/dlls_winex11_drv_desktop_c.patch"
      "common/dlls_winex11_drv_keyboard_c.patch"
      "common/dlls_winex11_drv_opengl_c.patch"
      "common/dlls_winex11_drv_window_c.patch"
      "common/dlls_winex11_drv_x11drv_h.patch"
      "common/dlls_winex11_drv_x11drv_main_c.patch"

      # Android window and pointer fixes (Battle.net windows, clipped-cursor clicks,
      # emulated fullscreen letterbox and mode switches)
      "common/dlls_winex11_drv_window_c_net_wm_hwnd.patch"
      "common/dlls_winex11_drv_init_c.patch"
      "common/dlls_winex11_drv_mouse_c_clip_regrab.patch"
      "common/dlls_winex11_drv_mouse_c_clip_grab_foreground.patch"

      # address space patches
      "common/loader_preloader_c.patch"
      "arm64ec/dlls_ntdll_unix_virtual_c.patch"
      "common/server_mapping_c_image_pool.patch"
      "common/dlls_ntdll_unix_virtual_c_relocate_high_allocs.patch"
      "common/dlls_ntdll_unix_virtual_c_reserve_within_host_limit.patch"
      "common/dlls_ntdll_unix_virtual_c_arena_layout_39bit.patch"

      # syscall Patches (use test-bylaws below)
      # "arm64ec/dlls_wow64_syscall_c.patch"

      # pulse Patches
      "common/dlls_winepulse_drv_pulse_c.patch"

      # opengl32 patches
      "common/dlls_opengl32_unix_wgl_c.patch"

      # desktop patches
      "common/programs_explorer_desktop_c.patch"

      # path patches
      "common/dlls_ntdll_unix_server_c.patch"

      # winlator patches
      "common/dlls_amd_ags_x64_unixlib_c.patch"

      # shortcut patch
      "common/programs_winemenubuilder_winemenubuilder_c.patch"

      # xuser patches
      "common/dlls_advapi32_advapi_c.patch"

      # browser patches
      "common/programs_winebrowser_makefile_in.patch"
      "common/programs_winebrowser_main_c.patch"

      # clipboard patches
      "common/dlls_user32_clipboard_c.patch"
      "common/dlls_win32u_clipboard_c.patch"

      # fexcore patch
      "arm64ec/dlls_ntdll_unix_loader_c.patch"

      # FEX unixlib loader (MemoryWineLoadUnixLibByName) support patches
      "common/include_winternl_h.patch"
      "common/dlls_ntdll_unix_unix_private_h.patch"

      # bionic bug-fixes
      "common/dlls_ntdll_unix_env_c.patch"
      "common/dlls_ntdll_unix_env_c_android_language.patch"
      "common/dlls_shell32_shlfileop_c.patch"

      # untagged heap pointers in every Wine process, as on desktop Linux: GPU drivers return heap
      # pointers as Vulkan handles, and a tagged one reads as negative to the Windows program (RimWorld 1.7)
      "common/loader_main_c_heap_tagging.patch"
      "common/server_main_c_heap_tagging.patch"

      # rsaenh
      "common/dlls_rsaenh_rsaenh_c.patch"

      # hide the wine_get_* ntdll exports (wine-staging HideWineExports, or WINE_HIDE_EXPORTS=1)
      "common/dlls_ntdll_loader_c_hide_wine_exports.patch"

      # cache the ProcessorInformation power query for 500 ms (Wine bug 60462)
      "common/dlls_ntdll_unix_system_c_power_cache.patch"

      # throttle Sleep(0) / SwitchToThread storms (DOOM 2016 idle worker, Cult of the Lamb dispatch thread);
      # WINE_SLEEP0_THROTTLE=0 disables it
      "common/dlls_ntdll_unix_sync_c_sleep0_yield_throttle.patch"

      # fail would-block receives on nonblocking sockets without a server round trip (DOOM 2016 DTLS poll thread);
      # WINE_SOCKET_POLL_FASTPATH=0 disables it
      "common/dlls_ntdll_unix_socket_c_recv_fastpath.patch"

      # winedmo builds against FFmpeg 6 and later: big-endian PCM is byte-swapped after the
      # null filter, as those versions have no public API for a custom bitstream filter
      "common/dlls_winedmo_unix_private_h.patch"
      "common/dlls_winedmo_libavcodec_pcm_byte_order_reverse_bsf_c.patch"
      "common/dlls_winedmo_unix_demuxer_c.patch"

      # GetNativeSystemInfo() reports AMD64 to x64 processes (upstream c5a96a0b6c); MonoMod/MelonLoader/SMAPI
      # otherwise see ARM64 and write ARM64 detours into x64 CoreCLR code
      "arm64ec/dlls_kernelbase_memory_c_native_system_info.patch"

      # fix build
      "arm64ec/programs_wineboot_wineboot_c.patch"

      # emulator notifications for protected launchers (Battle.net); the non-image view
      # notification only fires for a FEX that exports BTCpu64NotifyNonImageViews
      "arm64ec/dlls_ntdll_ntdll_spec.patch"
      "arm64ec/dlls_ntdll_signal_arm64ec_c.patch"
      "arm64ec/dlls_ntdll_unwind_h.patch"
      "arm64ec/dlls_sechost_makefile_in.patch"

      # follow the fast-forward prolog of ARM64EC -import exports (Wine bug 60463)
      "arm64ec/dlls_ntdll_signal_arm64ec_c_ffwd_import.patch"

      # resume x64 code from NtContinue without a syscall
      "arm64ec/dlls_ntdll_signal_arm64ec_c_fast_continue.patch"

      # ignore attempts to set reserved CPSR bits, so a host-only bit (SSBS)
      # never reaches user context (Wine MR !12262, Wine bug 60405)
      "arm64ec/dlls_ntdll_cpsr_reserved_bits.patch"

      # x64 processes search for ucrtbase.dll by the common rules, as in Proton on x86-64, so a
      # ucrtbase.dll shipped beside the exe is used again (FINAL FANTASY XII THE ZODIAC AGE save folder)
      "arm64ec/dlls_ntdll_loader_c_app_local_ucrtbase.patch"

      # 1. Thread Suspension Patches
      "test-bylaws/dlls_ntdll_unix_debug_c.patch"
      "test-bylaws/dlls_ntdll_unix_signal_arm64_c.patch"
      "test-bylaws/dlls_ntdll_unix_signal_arm_c.patch"
      "test-bylaws/dlls_ntdll_unix_signal_i386_c.patch"
      "test-bylaws/dlls_ntdll_ntdll_misc_h.patch"
      "test-bylaws/dlls_wow64_syscall_c.patch"

      # 2. Process and Virtual Memory Management
      "test-bylaws/dlls_ntdll_unix_process_c.patch"
      "common/dlls_win32u_vulkan_c_other_process_readback.patch"
      "arm64ec/dlls_ntdll_arm64_copyable_syscall_thunks.patch"
      "arm64ec/dlls_ntdll_unix_signal_arm64_c_zero_debug_registers.patch"
      "common/dlls_ntdll_unix_env_c_nls_fallback.patch"
      "arm64ec/dlls_ntdll_signal_arm64_c_no_unwind_progress.patch"

      # a system call writing into an RWX page the emulator write-protected for
      # self-modifying-code tracking succeeds, as on Windows
      "arm64ec/dlls_ntdll_unix_virtual_c_emulated_code_write.patch"

      # report those system call writes to the emulator as memory-write work, and apply
      # cross-process work inside a syscall callback so the emulator's own allocations
      # while it invalidates code are not reported back to it
      "arm64ec/dlls_ntdll_unix_virtual_c_report_emulated_code_write.patch"
      "arm64ec/dlls_ntdll_signal_arm64ec_c_cross_process_work_callback.patch"

      # recycle private unnamed semaphores on close/create without a server round trip
      # (Unity RenderNodeQueue); WINE_SEMAPHORE_RECYCLE=0 disables it
      "common/dlls_ntdll_unix_sync_c_semaphore_recycle.patch"
      "common/dlls_ntdll_unix_server_c_semaphore_recycle.patch"
      "common/dlls_ntdll_unix_file_c_semaphore_recycle.patch"
      "common/dlls_ntdll_unix_security_c_semaphore_recycle.patch"
      "common/dlls_ntdll_unix_process_c_semaphore_recycle.patch"
      "common/server_handle_c_semaphore_recycle.patch"
      "common/server_process_c_semaphore_recycle.patch"

      # x86-64 Wine processes running under a Linux emulator can join this prefix as clients
      # of this wineserver, and selected executables start in that Wine; nothing changes
      # unless the WINE_HYBRID_X64_* variables are set
      "arm64ec/server_hybrid_x64_clients.patch"
      "arm64ec/dlls_ntdll_unix_process_c_hybrid_spawn.patch"

      # a name that misses the exact-case lookup on a case-folding volume (MediaProvider over
      # exFAT/FAT) is absent; no case walk; active when the launcher sets WINE_FS_CASE_INSENSITIVE to a directory on the volume and wine confirms that it folds case
      "common/dlls_ntdll_unix_file_c_case_insensitive.patch"
    )

    for patch in "${PATCHES[@]}"; do
#      if git apply --check ./android/patches/$patch 2>/dev/null; then
        git apply ./android/patches/$patch
#      fi
    done
  fi

  if [ "$arg" == "--package-wcp" ]
  then
    # Package $OUTPUT_DIR as a GameNative/Winlator .wcp (xz-compressed tar).
    # Layout: profile.json, bin/, lib/, share/, prefixPack.txz.
    # Overrides: WCP_NAME, WCP_TYPE (Wine|Proton), WCP_VERSION_CODE, WCP_PREFIX_PACK
    # (path to a prebuilt prefixPack.txz; falls back to an empty one).
    WCP_NAME="${WCP_NAME:-proton-11.0-3-arm64ec.wcp}"
    WCP_TYPE="${WCP_TYPE:-Proton}"
    ARCH_NAME="arm64ec"
    WCP_VERSION_CODE="${WCP_VERSION_CODE:-1}"
    WCP_PREFIX_PACK="${WCP_PREFIX_PACK:-}"
    SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
    PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
    STAGING="$(mktemp -d)"
    trap 'rm -rf "$STAGING"' EXIT

    if [ ! -d "$OUTPUT_DIR/bin" ] || [ ! -d "$OUTPUT_DIR/lib/wine" ]; then
      echo "ERROR: $OUTPUT_DIR is not populated; run --install first."
      exit 1
    fi

    cp -a "$OUTPUT_DIR/bin" "$OUTPUT_DIR/lib" "$OUTPUT_DIR/share" "$STAGING/"

    if [ -z "$WCP_PREFIX_PACK" ] && [ -f "$PROJECT_ROOT/android/prefixPack-$ARCH_NAME.txz" ]; then
      WCP_PREFIX_PACK="$PROJECT_ROOT/android/prefixPack-$ARCH_NAME.txz"
    fi
    if [ -z "$WCP_PREFIX_PACK" ]; then
      PREFIX_PACK_URL="https://github.com/GameNative/bionic-prefix-files/raw/main/prefixPack-$ARCH_NAME-11.txz"
      echo "Downloading prefixPack from $PREFIX_PACK_URL ..."
      if wget -q -O "$PROJECT_ROOT/android/prefixPack-$ARCH_NAME.txz" "$PREFIX_PACK_URL"; then
        WCP_PREFIX_PACK="$PROJECT_ROOT/android/prefixPack-$ARCH_NAME.txz"
      else
        rm -f "$PROJECT_ROOT/android/prefixPack-$ARCH_NAME.txz"
        echo "Warning: prefixPack download failed."
      fi
    fi
    if [ -n "$WCP_PREFIX_PACK" ] && [ -f "$WCP_PREFIX_PACK" ]; then
      cp "$WCP_PREFIX_PACK" "$STAGING/prefixPack.txz"
    else
      echo "Note: no prefixPack.txz found; packaging an empty one (GameNative will create the prefix on first launch)."
      mkdir -p "$STAGING/empty-prefix"
      tar -C "$STAGING/empty-prefix" -cJf "$STAGING/prefixPack.txz" --files-from /dev/null
      rm -rf "$STAGING/empty-prefix"
    fi

    cat > "$STAGING/profile.json" <<EOF
{
  "type": "$WCP_TYPE",
  "versionName": "11.0-3-$ARCH_NAME",
  "versionCode": $WCP_VERSION_CODE,
  "description": "Proton 11.0-3 $ARCH_NAME (bionic) — stock Valve + userspace ntsync + fsync + Android fixes. SDK 28 + 16KB pages. Needs a fresh $ARCH_NAME container.",
  "files": [],
  "wine": {
    "binPath": "bin",
    "libPath": "lib",
    "prefixPack": "prefixPack.txz"
  }
}
EOF

    out="$(dirname "$OUTPUT_DIR")/$WCP_NAME"
    rm -f "$out"
    tar -C "$STAGING" -cJf "$out" profile.json prefixPack.txz bin lib share
    rm -rf "$STAGING"
    trap - EXIT
    echo "WCP package: $out ($(du -m "$out" | cut -f1)MB)"
  fi

  if [ "$arg" == "--build" ]
  then
    echo "Building..."
    rm -rf $OUTPUT_DIR/bin
    rm -rf $OUTPUT_DIR/lib
    rm -rf $OUTPUT_DIR/share
    rm -rf $install_dir
    make -j$(nproc) || exit 1
  fi

  if [ "$arg" == "--install" ]
  then
    echo "Installing..."
    mkdir -p $OUTPUT_DIR/bin
    mkdir -p $OUTPUT_DIR/lib
    mkdir -p $OUTPUT_DIR/share
    mkdir -p $install_dir
    make install -j$(nproc) || exit 1
    cp -r $install_dir/bin/wine* $OUTPUT_DIR/bin
    cp -r $install_dir/bin/reg* $OUTPUT_DIR/bin
    cp -r $install_dir/bin/msi* $OUTPUT_DIR/bin
    cp -r $install_dir/bin/notepad $OUTPUT_DIR/bin
    cp -r $install_dir/lib/wine  $OUTPUT_DIR/lib
    cp -r $install_dir/share/wine  $OUTPUT_DIR/share

    # Strip the packaged binaries to shrink the tree. llvm-strip ($STRIP) is arm64ec/COFF-aware AND
    # handles ELF, so it strips both the PE DLLs/EXEs and the unix .so loaders. --strip-all keeps the
    # PE export directory + ELF .dynsym (so DLLs still resolve and .so still loads); falls back to
    # --strip-debug. Non-fatal per file so an unexpected format can never fail the build.
    echo "Stripping binaries with llvm-strip to shrink the tree..."
    before_mb=$(du -sm "$OUTPUT_DIR" 2>/dev/null | cut -f1)
    find "$OUTPUT_DIR/lib" "$OUTPUT_DIR/bin" -type f \
      \( -name '*.dll' -o -name '*.exe' -o -name '*.drv' -o -name '*.so' -o -name 'wine' -o -name 'wine-preloader' \) \
      -print0 2>/dev/null | while IFS= read -r -d '' f; do
        "$STRIP" --strip-all "$f" 2>/dev/null || "$STRIP" --strip-debug "$f" 2>/dev/null || true
      done
    after_mb=$(du -sm "$OUTPUT_DIR" 2>/dev/null | cut -f1)
    echo "OUTPUT tree: ${before_mb}MB -> ${after_mb}MB after strip."

    # ICU 68 from Valve's Proton, unstripped: Wine's icu.dll forwards every export to icuuc68/icuin68.
    # They are not builtins, so they only load from system32/syswow64, where the app copies this tree.
    ICU_URL="https://raw.githubusercontent.com/ValveSoftware/Proton/4e21446d57c7db2c092aa6198720b6e6e264eeee/icu"
    ICU_TMP="$(mktemp -d)"
    for icu in "x86_64 aarch64-windows 5fc3a5cf3af42d96f11c59db3033401ebd9488a2807175dd1931c873ca9a3387" \
               "x86 i386-windows baca946cfcd542ef6db86193660dfd65040673ce293ee46ad9442fdd3286b640"; do
      read -r icu_arch icu_dir icu_sha256 <<< "$icu"
      wget -q -O "$ICU_TMP/icu-6.8.2-$icu_arch.tar.xz" "$ICU_URL/icu-6.8.2-$icu_arch.tar.xz" || exit 1
      echo "$icu_sha256  $ICU_TMP/icu-6.8.2-$icu_arch.tar.xz" | sha256sum -c - || exit 1
      tar --no-same-owner -xf "$ICU_TMP/icu-6.8.2-$icu_arch.tar.xz" -C "$OUTPUT_DIR/lib/wine/$icu_dir" || exit 1
    done
    rm -rf "$ICU_TMP"

    # symlinking wine binaries to $install_dir/bin
    ln -sf ../lib/wine/aarch64-unix/wine "$install_dir/bin/wine"
    ln -sf ../lib/wine/aarch64-unix/wine "$OUTPUT_DIR/bin/wine"
    ln -sf ../lib/wine/aarch64-unix/wine-preloader "$OUTPUT_DIR/bin/wine-preloader"
    ln -sf ../lib/wine/aarch64-unix/wine-preloader "$install_dir/bin/wine-preloader"
    echo "Wine loader symlinks:"
    ls -la "$OUTPUT_DIR/bin/wine" "$OUTPUT_DIR/bin/wine-preloader"
    [ -f "$OUTPUT_DIR/bin/wineserver" ] && [ -f "$OUTPUT_DIR/lib/wine/aarch64-unix/ntdll.so" ] || { echo "ERROR: no wineserver or ntdll.so in $OUTPUT_DIR"; exit 1; }
  fi
done
