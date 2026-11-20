function update --description 'System & AUR update with 16GB anti-OOM swap and full CPU threads (-j nproc)'
    echo "=== [1/4] Creating & activating 16GB temporary swap (swappiness=100, -j"(nproc)") ==="
    if swapon --show=NAME --noheadings | grep -qx "/swapfile_temp"
        sudo swapoff /swapfile_temp
    end
    sudo rm -f /swapfile_temp
    sudo fallocate -l 16G /swapfile_temp
    sudo chmod 600 /swapfile_temp
    sudo mkswap /swapfile_temp
    sudo swapon /swapfile_temp
    sudo sysctl -q -w vm.swappiness=100 vm.watermark_scale_factor=125

    set -lx MAKEFLAGS "-j"(nproc)
    set -lx CARGO_BUILD_JOBS (nproc)

    echo -e "\n=== [2/4] Starting system update ==="
    sudo pacman -Syu --noconfirm; and paru -Sua --noconfirm $argv
    if ldd /usr/lib/libcava.so.1 2>/dev/null | grep -q 'not found'
        paru -S --rebuild --noconfirm libcava
    end
    if ldd (command -v qs) 2>/dev/null | grep -q 'not found'
        paru -S --rebuild --noconfirm quickshell-git
    end
    if ldd /usr/lib/qt6/qml/Caelestia/*/*.so /usr/lib/qt6/qml/Caelestia/*.so 2>/dev/null | grep -q 'not found'
        if test -d "$HOME/Projects/caelestia-fork"
            cmake -S "$HOME/Projects/caelestia-fork" -B "$HOME/Projects/caelestia-fork/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX=/
            and cmake --build "$HOME/Projects/caelestia-fork/build" -j4
            and sudo cmake --install "$HOME/Projects/caelestia-fork/build"
            and sudo /usr/local/bin/patch-caelestia-customizations.sh
            rm -rf "$HOME/Projects/caelestia-fork/build"
        end
    end

    echo -e "\n=== [3/4] Deactivating temporary swap ==="
    sudo swapoff /swapfile_temp 2>/dev/null

    echo -e "\n=== [4/4] Removing temporary swap file ==="
    sudo rm -f /swapfile_temp

    echo "=== Done! ==="
end
